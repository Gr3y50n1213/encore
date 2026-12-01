#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include <cstring>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // The window's size and state, kept between starts.
  int width;
  int height;
  gboolean maximized;
  gboolean full_screen;
  // What the app asks of its window ("encore/window"): full screen, and keeping
  // the screen on (the inhibit's cookie, 0 when there is none).
  GtkWindow* window;
  FlMethodChannel* window_channel;
  guint awake_cookie;
  // The mini player has the window; where the window was before, and where the
  // mini player was left (-1 until it has been).
  gboolean mini;
  int before_x;
  int before_y;
  int mini_x;
  int mini_y;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// The smallest size the window can be made: the compact layout still fits.
static const int kMinimumWidth = 360;
static const int kMinimumHeight = 480;

// The mini player (lib/ui/mini_window.dart).
static const int kMiniWidth = 360;
static const int kMiniHeight = 136;

static gchar* window_file() {
  return g_build_filename(g_get_user_config_dir(), "encore", "window.ini",
                          nullptr);
}

static void load_window(MyApplication* self) {
  self->width = 1280;
  self->height = 720;
  self->maximized = FALSE;
  g_autofree gchar* path = window_file();
  g_autoptr(GKeyFile) file = g_key_file_new();
  if (!g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, nullptr)) {
    return;
  }
  const int width = g_key_file_get_integer(file, "window", "width", nullptr);
  const int height = g_key_file_get_integer(file, "window", "height", nullptr);
  if (width >= kMinimumWidth && height >= kMinimumHeight) {
    self->width = width;
    self->height = height;
  }
  self->maximized =
      g_key_file_get_boolean(file, "window", "maximized", nullptr);
  if (g_key_file_has_key(file, "mini", "x", nullptr) &&
      g_key_file_has_key(file, "mini", "y", nullptr)) {
    self->mini_x = g_key_file_get_integer(file, "mini", "x", nullptr);
    self->mini_y = g_key_file_get_integer(file, "mini", "y", nullptr);
  }
}

static void save_window(MyApplication* self) {
  if (self->width <= 0) {
    return;
  }
  g_autofree gchar* path = window_file();
  g_autofree gchar* folder = g_path_get_dirname(path);
  g_mkdir_with_parents(folder, 0700);
  g_autoptr(GKeyFile) file = g_key_file_new();
  g_key_file_set_integer(file, "window", "width", self->width);
  g_key_file_set_integer(file, "window", "height", self->height);
  g_key_file_set_boolean(file, "window", "maximized", self->maximized);
  if (self->mini_x >= 0 && self->mini_y >= 0) {
    g_key_file_set_integer(file, "mini", "x", self->mini_x);
    g_key_file_set_integer(file, "mini", "y", self->mini_y);
  }
  g_key_file_save_to_file(file, path, nullptr);
}

// The window small and above others for the mini player, or as it was.
static void set_mini(MyApplication* self, gboolean on, gboolean on_top) {
  if (on == self->mini) {
    return;
  }
  if (on) {
    // Set first, so the small size is never remembered as the window's.
    self->mini = TRUE;
    gtk_window_get_position(self->window, &self->before_x, &self->before_y);
    if (self->maximized) {
      gtk_window_unmaximize(self->window);
    }
    gtk_window_set_decorated(self->window, FALSE);
    gtk_widget_set_size_request(GTK_WIDGET(self->window), kMiniWidth,
                                kMiniHeight);
    gtk_window_resize(self->window, kMiniWidth, kMiniHeight);
    if (self->mini_x >= 0 && self->mini_y >= 0) {
      gtk_window_move(self->window, self->mini_x, self->mini_y);
    }
    gtk_window_set_keep_above(self->window, on_top);
  } else {
    gtk_window_get_position(self->window, &self->mini_x, &self->mini_y);
    gtk_window_set_keep_above(self->window, FALSE);
    gtk_window_set_decorated(self->window, TRUE);
    gtk_widget_set_size_request(GTK_WIDGET(self->window), kMinimumWidth,
                                kMinimumHeight);
    gtk_window_resize(self->window, self->width, self->height);
    gtk_window_move(self->window, self->before_x, self->before_y);
    if (self->maximized) {
      gtk_window_maximize(self->window);
    }
    self->mini = FALSE;
    save_window(self);
  }
}

static gboolean map_flag(FlValue* args, const char* name) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    return FALSE;
  }
  FlValue* value = fl_value_lookup_string(args, name);
  return value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_BOOL &&
         fl_value_get_bool(value);
}

static const gchar* map_words(FlValue* args, const char* name) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    return "";
  }
  FlValue* value = fl_value_lookup_string(args, name);
  return value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_STRING
             ? fl_value_get_string(value)
             : "";
}

// The desktop's own Open dialog. `extensions` are "png;jpg" or "*".
static FlValue* choose_file(MyApplication* self, FlValue* args) {
  GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
      map_words(args, "title"), self->window, GTK_FILE_CHOOSER_ACTION_OPEN,
      "_Open", "_Cancel");
  GtkFileFilter* filter = gtk_file_filter_new();
  gtk_file_filter_set_name(filter, map_words(args, "kind"));
  g_auto(GStrv) endings = g_strsplit(map_words(args, "extensions"), ";", -1);
  for (int i = 0; endings[i] != nullptr; i++) {
    if (strcmp(endings[i], "*") == 0) {
      gtk_file_filter_add_pattern(filter, "*");
      continue;
    }
    g_autofree gchar* lower = g_strconcat("*.", endings[i], nullptr);
    g_autofree gchar* upper = g_ascii_strup(lower, -1);
    gtk_file_filter_add_pattern(filter, lower);
    gtk_file_filter_add_pattern(filter, upper);
  }
  gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(dialog), filter);
  g_autofree gchar* path = nullptr;
  if (gtk_native_dialog_run(GTK_NATIVE_DIALOG(dialog)) ==
      GTK_RESPONSE_ACCEPT) {
    path = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dialog));
  }
  g_object_unref(dialog);
  return path == nullptr ? fl_value_new_null() : fl_value_new_string(path);
}

// The desktop's own Save dialog, offering "name" in the Pictures folder; it asks
// before a file is replaced.
static FlValue* save_file(MyApplication* self, FlValue* args) {
  GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
      map_words(args, "title"), self->window, GTK_FILE_CHOOSER_ACTION_SAVE,
      "_Save", "_Cancel");
  GtkFileChooser* chooser = GTK_FILE_CHOOSER(dialog);
  GtkFileFilter* filter = gtk_file_filter_new();
  gtk_file_filter_set_name(filter, map_words(args, "kind"));
  g_autofree gchar* pattern =
      g_strconcat("*.", map_words(args, "extensions"), nullptr);
  gtk_file_filter_add_pattern(filter, pattern);
  gtk_file_chooser_add_filter(chooser, filter);
  const gchar* pictures = g_get_user_special_dir(G_USER_DIRECTORY_PICTURES);
  if (pictures != nullptr) {
    gtk_file_chooser_set_current_folder(chooser, pictures);
  }
  gtk_file_chooser_set_current_name(chooser, map_words(args, "name"));
  gtk_file_chooser_set_do_overwrite_confirmation(chooser, TRUE);
  g_autofree gchar* path = nullptr;
  if (gtk_native_dialog_run(GTK_NATIVE_DIALOG(dialog)) ==
      GTK_RESPONSE_ACCEPT) {
    path = gtk_file_chooser_get_filename(chooser);
  }
  g_object_unref(dialog);
  return path == nullptr ? fl_value_new_null() : fl_value_new_string(path);
}

static gboolean window_configured_cb(GtkWidget* window, GdkEvent* event,
                                     gpointer data) {
  MyApplication* self = MY_APPLICATION(data);
  if (!self->maximized && !self->full_screen && !self->mini) {
    gtk_window_get_size(GTK_WINDOW(window), &self->width, &self->height);
  }
  return FALSE;
}

static gboolean window_state_cb(GtkWidget* window, GdkEventWindowState* event,
                                gpointer data) {
  MyApplication* self = MY_APPLICATION(data);
  self->full_screen =
      (event->new_window_state & GDK_WINDOW_STATE_FULLSCREEN) != 0;
  if (!self->full_screen && !self->mini) {
    self->maximized =
        (event->new_window_state & GDK_WINDOW_STATE_MAXIMIZED) != 0;
  }
  return FALSE;
}

// What the app asks of its window (lib/desktop/window_control.dart). What only
// Windows has is answered "not implemented".
// Whether the system's power saver profile is on. The monitor is kept: it learns of
// changes over the session bus.
static gboolean power_saver() {
#if GLIB_CHECK_VERSION(2, 70, 0)
  static GPowerProfileMonitor* monitor = g_power_profile_monitor_dup_default();
  return g_power_profile_monitor_get_power_saver_enabled(monitor);
#else
  return FALSE;
#endif
}

static void window_method_cb(FlMethodChannel* channel, FlMethodCall* call,
                             gpointer data) {
  MyApplication* self = MY_APPLICATION(data);
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  const gboolean on = args != nullptr &&
                      fl_value_get_type(args) == FL_VALUE_TYPE_BOOL &&
                      fl_value_get_bool(args);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(method, "start") == 0) {
    gboolean animations = TRUE;
    g_object_get(gtk_settings_get_default(), "gtk-enable-animations",
                 &animations, nullptr);
    g_autoptr(FlValue) features = fl_value_new_map();
    fl_value_set_string_take(features, "mini", fl_value_new_bool(TRUE));
    fl_value_set_string_take(features, "chooser", fl_value_new_bool(TRUE));
    fl_value_set_string_take(features, "animations",
                             fl_value_new_bool(animations));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(features));
  } else if (strcmp(method, "setMini") == 0) {
    set_mini(self, map_flag(args, "on"), map_flag(args, "onTop"));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "power") == 0) {
    // Only the power saver profile: the app reads the mains itself.
    g_autoptr(FlValue) power = fl_value_new_map();
    fl_value_set_string_take(power, "saver", fl_value_new_bool(power_saver()));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(power));
  } else if (strcmp(method, "setOnTop") == 0) {
    if (self->mini) {
      gtk_window_set_keep_above(self->window, on);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "startDrag") == 0) {
    GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(self->window));
    GdkDevice* pointer =
        gdk_seat_get_pointer(gdk_display_get_default_seat(display));
    gint x = 0;
    gint y = 0;
    gdk_device_get_position(pointer, nullptr, &x, &y);
    gtk_window_begin_move_drag(self->window, 1, x, y, GDK_CURRENT_TIME);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "chooseFile") == 0) {
    g_autoptr(FlValue) path = choose_file(self, args);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(path));
  } else if (strcmp(method, "saveFile") == 0) {
    g_autoptr(FlValue) path = save_file(self, args);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(path));
  } else if (strcmp(method, "setFullScreen") == 0) {
    if (on) {
      // Before the first resize, so the full size is never remembered.
      self->full_screen = TRUE;
      gtk_window_fullscreen(self->window);
    } else {
      gtk_window_unfullscreen(self->window);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "setAwake") == 0) {
    if (on && self->awake_cookie == 0) {
      self->awake_cookie = gtk_application_inhibit(
          GTK_APPLICATION(self), self->window, GTK_APPLICATION_INHIBIT_IDLE,
          "Music is playing in Sleep mode");
    } else if (!on && self->awake_cookie != 0) {
      gtk_application_uninhibit(GTK_APPLICATION(self), self->awake_cookie);
      self->awake_cookie = 0;
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

static gboolean window_closing_cb(GtkWidget* window, GdkEvent* event,
                                  gpointer data) {
  MyApplication* self = MY_APPLICATION(data);
  if (self->mini) {
    gtk_window_get_position(self->window, &self->mini_x, &self->mini_y);
  }
  save_window(self);
  return FALSE;
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// The icon in the bundle, for a window no desktop entry gives one (the app run
// from its folder, before install.sh).
static void set_window_icon(GtkWindow* window) {
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  if (exe == nullptr) {
    return;
  }
  g_autofree gchar* folder = g_path_get_dirname(exe);
  g_autofree gchar* icon =
      g_build_filename(folder, "data", "encore.png", nullptr);
  gtk_window_set_icon_from_file(window, icon, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // Started a second time: the window that is open comes forward.
  if (self->window != nullptr) {
    gtk_window_present(self->window);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  load_window(self);
  gtk_window_set_default_size(window, self->width, self->height);
  gtk_widget_set_size_request(GTK_WIDGET(window), kMinimumWidth,
                              kMinimumHeight);
  if (self->maximized) {
    gtk_window_maximize(window);
  }
  // Connected before the view's own handlers, so a close is saved first.
  g_signal_connect(window, "configure-event",
                   G_CALLBACK(window_configured_cb), self);
  g_signal_connect(window, "window-state-event", G_CALLBACK(window_state_cb),
                   self);
  g_signal_connect(window, "delete-event", G_CALLBACK(window_closing_cb),
                   self);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "Encore");
  set_window_icon(window);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  self->window = window;
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "encore/window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->window_channel,
                                            window_method_cb, self, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // A quit that didn't come through the close button.
  save_window(MY_APPLICATION(application));

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->window_channel);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->mini_x = -1;
  self->mini_y = -1;
}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID,
                                     nullptr));
}
