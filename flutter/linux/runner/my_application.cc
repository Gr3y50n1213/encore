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
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// The smallest size the window can be made: the compact layout still fits.
static const int kMinimumWidth = 420;
static const int kMinimumHeight = 600;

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
  g_key_file_save_to_file(file, path, nullptr);
}

static gboolean window_configured_cb(GtkWidget* window, GdkEvent* event,
                                     gpointer data) {
  MyApplication* self = MY_APPLICATION(data);
  if (!self->maximized && !self->full_screen) {
    gtk_window_get_size(GTK_WINDOW(window), &self->width, &self->height);
  }
  return FALSE;
}

static gboolean window_state_cb(GtkWidget* window, GdkEventWindowState* event,
                                gpointer data) {
  MyApplication* self = MY_APPLICATION(data);
  self->full_screen =
      (event->new_window_state & GDK_WINDOW_STATE_FULLSCREEN) != 0;
  if (!self->full_screen) {
    self->maximized =
        (event->new_window_state & GDK_WINDOW_STATE_MAXIMIZED) != 0;
  }
  return FALSE;
}

// "setFullScreen" and "setAwake", each with true or false.
static void window_method_cb(FlMethodChannel* channel, FlMethodCall* call,
                             gpointer data) {
  MyApplication* self = MY_APPLICATION(data);
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  const gboolean on = args != nullptr &&
                      fl_value_get_type(args) == FL_VALUE_TYPE_BOOL &&
                      fl_value_get_bool(args);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(method, "setFullScreen") == 0) {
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
  save_window(MY_APPLICATION(data));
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

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
