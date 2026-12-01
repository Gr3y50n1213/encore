// Encore for Pebble (stage W2, docs/adr/android-0009-pebble.md; mock-up 50, screen 6).
//
// One window: the artist, the title in bold, a rule, the lyric line being sung in italics,
// and an action bar: up = previous, select = play or pause, down = next, and a long press
// of select = Like. A liked song has a heart on the rule. The music plays on the phone; this
// is its remote. The phone's Encore sends Now Playing through the Pebble app as AppMessages
// (title, artist, lyric, playing, liked, private) and gets the buttons back as one "cmd" each.
//
// With "private" set (the phone's "Hide listening history while locked", while nothing
// plays), the phone sends no titles and this shows only Encore's mark and name.
// The Pebble's fonts have no italic, so the lyric is slanted here: drawn upright, then
// each pixel row of each line is shifted right a little more the higher it is.
// A text size above the watch's usual one (its settings) takes one step bigger fonts.

#include <pebble.h>

// The phone cuts each text to fit (pebble/PebbleProtocol.kt, MAX_*_BYTES), so these hold
// the longest it sends with the terminating zero.
#define TITLE_SIZE 101
#define ARTIST_SIZE 101
#define LYRIC_SIZE 161

// Three texts at their longest and four small numbers fit well inside 512 bytes.
#define INBOX_SIZE 512
#define OUTBOX_SIZE 64

#define HELLO_RETRY_MS 15000
#define LONG_PRESS_MS 700

// One pixel of slant for every SLANT rows up a line.
#define SLANT 4
// How far left of the lyric's box the slant reaches.
#define SLANT_MARGIN 2

// The gaps between the artist and the title, and between the title and what follows.
#define ARTIST_GAP 2
#define TITLE_GAP 6
// From the top of the rule to the top of the lyric.
#define RULE_SPACE 4
#define RULE_HEIGHT 2
// What a font draws below the height it reports for a text.
#define DESCENDER_ROOM 6
// The room a heart takes on the rule.
#define HEART_ROOM 18
// How far text stays inside a round screen's edge.
#define ROUND_MARGIN 4

// The "cmd" values, as the phone reads them (PebbleCommand in PebbleProtocol.kt).
enum {
  CMD_HELLO = 1,
  CMD_PREVIOUS = 2,
  CMD_PLAY_PAUSE = 3,
  CMD_NEXT = 4,
  CMD_LIKE = 5,
};

static Window *s_window;
static Layer *s_content;
static ActionBarLayer *s_action_bar;
static GBitmap *s_icon_prev;
static GBitmap *s_icon_play;
static GBitmap *s_icon_pause;
static GBitmap *s_icon_next;
static AppTimer *s_hello_timer;

static char s_title[TITLE_SIZE];
static char s_artist[ARTIST_SIZE];
static char s_lyric[LYRIC_SIZE];
static bool s_playing;
static bool s_liked;
static bool s_private;
// Whether the phone has answered since the app opened.
static bool s_heard;

// --- Sizes ---

static bool prv_big_screen(void) {
  return PBL_DISPLAY_WIDTH >= 200;
}

// Whether the wearer asked for bigger text than this watch usually has (the screens 200 rows
// and taller start at "large", the others at "medium").
static bool prv_large_text(void) {
#if defined(PBL_PLATFORM_APLITE)
  return false;
#else
  const PreferredContentSize usual =
      PBL_DISPLAY_HEIGHT >= 200 ? PreferredContentSizeLarge : PreferredContentSizeMedium;
  return preferred_content_size() > usual;
#endif
}

static GFont prv_font(const char *key) {
  return fonts_get_system_font(key);
}

// A small round screen with bigger text: its room goes to the title and the lyric.
static bool prv_tight_round(void) {
  return PBL_IF_ROUND_ELSE(!prv_big_screen() && prv_large_text(), false);
}

// The lyric's font, and the artist's on all but a tight screen.
static GFont prv_text_font(void) {
  if (prv_big_screen()) {
    return prv_font(prv_large_text() ? FONT_KEY_GOTHIC_28 : FONT_KEY_GOTHIC_24);
  }
  return prv_font(prv_large_text() ? FONT_KEY_GOTHIC_24 : FONT_KEY_GOTHIC_18);
}

// The artist's: on a tight screen it keeps the usual size, so that the name isn't cut short.
static GFont prv_artist_font(void) {
  return prv_tight_round() ? prv_font(FONT_KEY_GOTHIC_18) : prv_text_font();
}

// The title's.
static GFont prv_title_font(void) {
  if (prv_big_screen() || prv_large_text()) {
    return prv_font(FONT_KEY_GOTHIC_28_BOLD);
  }
  return prv_font(FONT_KEY_GOTHIC_24_BOLD);
}

static GColor prv_accent(void) {
  return COLOR_FALLBACK(GColorImperialPurple, GColorBlack);
}

// --- Where things go ---

// Where the text goes: clear of the action bar, and inside the circle on a round screen.
static GRect prv_text_area(GRect bounds) {
#if defined(PBL_ROUND)
  const int16_t side = bounds.size.w / 8;
  const int16_t top = bounds.size.h / 8;
  return GRect(side, top, bounds.size.w - side - ACTION_BAR_WIDTH - 6, bounds.size.h - 2 * top);
#else
  return GRect(5, 2, bounds.size.w - ACTION_BAR_WIDTH - 9, bounds.size.h - 6);
#endif
}

#if defined(PBL_ROUND)
static int16_t prv_square_root(int32_t value) {
  int32_t root = 0;
  while ((root + 1) * (root + 1) <= value) {
    root++;
  }
  return (int16_t)root;
}
#endif

// The room for something h rows high at y: the text area's whole width on a rectangular
// screen; on a round one, as wide as the circle allows at that height, about the same middle.
static GRect prv_row(GRect area, int16_t y, int16_t h) {
#if defined(PBL_ROUND)
  const int32_t radius = PBL_DISPLAY_WIDTH / 2 - ROUND_MARGIN;
  const int16_t middle = PBL_DISPLAY_HEIGHT / 2;
  const int16_t above = middle - y;
  const int16_t below = y + h - middle;
  const int32_t far = above > below ? above : below;
  const int16_t centre = area.origin.x + area.size.w / 2;
  const int16_t half = far < radius ? prv_square_root(radius * radius - far * far) : 0;
  int16_t reach = centre - (PBL_DISPLAY_WIDTH / 2 - half);
  if (reach > area.size.w / 2) {
    reach = area.size.w / 2;
  }
  if (reach < 24) {
    reach = 24;
  }
  return GRect(centre - reach, y, 2 * reach, h);
#else
  return GRect(area.origin.x, y, area.size.w, h);
#endif
}

static GTextAlignment prv_alignment(void) {
  return PBL_IF_ROUND_ELSE(GTextAlignmentCenter, GTextAlignmentLeft);
}

// The height text takes in box, cut short with "..." where it doesn't fit.
static int16_t prv_height(const char *text, GFont font, GRect box) {
  return graphics_text_layout_get_content_size(text, font, box, GTextOverflowModeTrailingEllipsis,
                                               prv_alignment())
      .h;
}

// Draws text in box and returns the height it took.
static int16_t prv_draw(GContext *ctx, const char *text, GFont font, GRect box) {
  const int16_t height = prv_height(text, font, box);
  graphics_draw_text(ctx, text, font, box, GTextOverflowModeTrailingEllipsis, prv_alignment(),
                     NULL);
  return height;
}

// --- Drawing ---

// The Encore mark, a repeat sign (two dots beside a thin and a thick bar), h rows high about
// centre. The app icon draws it 34 by 38; the numbers here are those times ten.
static void prv_draw_mark(GContext *ctx, GPoint centre, int16_t h) {
  const int16_t x = centre.x - h * 17 / 38;
  const int16_t y = centre.y - h / 2;
  const int16_t radius = (h * 47 + 190) / 380;
  graphics_context_set_fill_color(ctx, prv_accent());
  graphics_fill_circle(ctx, GPoint(x + h * 47 / 380, y + h * 112 / 380), radius);
  graphics_fill_circle(ctx, GPoint(x + h * 47 / 380, y + h * 268 / 380), radius);
  graphics_fill_rect(ctx, GRect(x + h * 140 / 380, y, h * 48 / 380 + 1, h), 1, GCornersAll);
  graphics_fill_rect(ctx, GRect(x + h * 234 / 380, y, h * 104 / 380, h), h * 52 / 380,
                     GCornersAll);
}

// The mark with a few words under it, in the middle of the text area.
static void prv_draw_notice(GContext *ctx, GRect area, const char *words, GFont font) {
  const int16_t mark = prv_big_screen() ? 48 : 32;
  const GSize size = graphics_text_layout_get_content_size(
      words, font, area, GTextOverflowModeWordWrap, GTextAlignmentCenter);
  const int16_t top = area.origin.y + (area.size.h - (mark + 6 + size.h)) / 2;
  prv_draw_mark(ctx, GPoint(area.origin.x + area.size.w / 2, top + mark / 2), mark);
  const GRect box = GRect(area.origin.x, top + mark + 6, area.size.w, size.h + 8);
  graphics_draw_text(ctx, words, font, box, GTextOverflowModeWordWrap, GTextAlignmentCenter, NULL);
}

// A small filled heart centred on (cx, cy): the song is liked.
static void prv_draw_heart(GContext *ctx, int16_t cx, int16_t cy) {
  graphics_context_set_fill_color(ctx, COLOR_FALLBACK(GColorFolly, GColorBlack));
  graphics_context_set_stroke_color(ctx, COLOR_FALLBACK(GColorFolly, GColorBlack));
  graphics_fill_circle(ctx, GPoint(cx - 3, cy - 2), 3);
  graphics_fill_circle(ctx, GPoint(cx + 3, cy - 2), 3);
  for (int16_t i = 0; i <= 6; i++) {
    graphics_draw_line(ctx, GPoint(cx - 6 + i, cy - 1 + i), GPoint(cx + 6 - i, cy - 1 + i));
  }
}

// The rule across row, with the heart on it when the song is liked: in its middle on a round
// screen, at its end on a rectangular one.
static void prv_draw_rule(GContext *ctx, GRect row, int16_t y) {
  graphics_context_set_fill_color(ctx, prv_accent());
  if (!s_liked) {
    graphics_fill_rect(ctx, GRect(row.origin.x, y, row.size.w, RULE_HEIGHT), 0, GCornerNone);
    return;
  }
#if defined(PBL_ROUND)
  const int16_t half = (row.size.w - HEART_ROOM) / 2;
  graphics_fill_rect(ctx, GRect(row.origin.x, y, half, RULE_HEIGHT), 0, GCornerNone);
  graphics_fill_rect(ctx, GRect(row.origin.x + row.size.w - half, y, half, RULE_HEIGHT), 0,
                     GCornerNone);
  prv_draw_heart(ctx, row.origin.x + row.size.w / 2, y + 1);
#else
  graphics_fill_rect(ctx, GRect(row.origin.x, y, row.size.w - HEART_ROOM, RULE_HEIGHT), 0,
                     GCornerNone);
  prv_draw_heart(ctx, row.origin.x + row.size.w - 7, y + 1);
#endif
}

static uint8_t prv_get_pixel(const GBitmapDataRowInfo *row, bool one_bit, int16_t x) {
  if (one_bit) {
    return (row->data[x >> 3] >> (x & 7)) & 1;
  }
  return row->data[x];
}

static void prv_set_pixel(const GBitmapDataRowInfo *row, bool one_bit, int16_t x, uint8_t v) {
  if (one_bit) {
    const uint8_t mask = (uint8_t)(1 << (x & 7));
    if (v) {
      row->data[x >> 3] |= mask;
    } else {
      row->data[x >> 3] &= (uint8_t)~mask;
    }
  } else {
    row->data[x] = v;
  }
}

// Slants what was drawn in box (screen coordinates): each row of each line_h-high line moves
// right by its height above the line's foot over SLANT. The text was drawn narrower than box
// by the largest shift, so nothing is pushed out. Descenders reach below a line's pitch, so
// each line's rows start and end a quarter of a line lower; otherwise the tail of a "p"
// moves with the next line's top and reads as a "q".
static void prv_slant(GContext *ctx, GRect box, int16_t line_h) {
  if (line_h <= SLANT) {
    return;
  }
  GBitmap *fb = graphics_capture_frame_buffer(ctx);
  if (!fb) {
    return;
  }
  const GBitmapFormat format = gbitmap_get_format(fb);
  if (format == GBitmapFormat1Bit || format == GBitmapFormat8Bit ||
      format == GBitmapFormat8BitCircular) {
    const bool one_bit = format == GBitmapFormat1Bit;
    // The window's white: 1 in a 1-bit frame buffer, GColorWhite's byte in an 8-bit one.
    const uint8_t white = one_bit ? 1 : GColorWhite.argb;
    const GRect fb_bounds = gbitmap_get_bounds(fb);
    const int16_t top = box.origin.y < fb_bounds.origin.y ? fb_bounds.origin.y : box.origin.y;
    int16_t bottom = box.origin.y + box.size.h;
    if (bottom > fb_bounds.origin.y + fb_bounds.size.h) {
      bottom = fb_bounds.origin.y + fb_bounds.size.h;
    }
    const int16_t drop = (line_h + 3) / 4;
    for (int16_t y = top; y < bottom; y++) {
      const int16_t below = y - box.origin.y - drop;
      const int16_t in_line = below < 0 ? 0 : below % line_h;
      const int16_t shift = (line_h - 1 - in_line) / SLANT;
      if (shift <= 0) {
        continue;
      }
      const GBitmapDataRowInfo row = gbitmap_get_data_row_info(fb, y);
      const int16_t x0 = box.origin.x > row.min_x ? box.origin.x : row.min_x;
      int16_t x1 = box.origin.x + box.size.w - 1;
      if (x1 > row.max_x) {
        x1 = row.max_x;
      }
      if (x1 - x0 <= shift) {
        continue;
      }
      for (int16_t x = x1; x >= x0 + shift; x--) {
        prv_set_pixel(&row, one_bit, x, prv_get_pixel(&row, one_bit, x - shift));
      }
      for (int16_t x = x0; x < x0 + shift; x++) {
        prv_set_pixel(&row, one_bit, x, white);
      }
    }
  }
  graphics_release_frame_buffer(ctx, fb);
}

// The distance between two wrapped lines of font, measured, so the slant follows the lines.
static int16_t prv_line_height(GFont font, int16_t width) {
  const GRect box = GRect(0, 0, width, 200);
  const int16_t one = graphics_text_layout_get_content_size(
      "Ag", font, box, GTextOverflowModeWordWrap, GTextAlignmentLeft).h;
  const int16_t two = graphics_text_layout_get_content_size(
      "Ag\nAg", font, box, GTextOverflowModeWordWrap, GTextAlignmentLeft).h;
  return two > one ? two - one : one;
}

static void prv_content_update(Layer *layer, GContext *ctx) {
  const GRect bounds = layer_get_bounds(layer);
  graphics_context_set_fill_color(ctx, GColorWhite);
  graphics_fill_rect(ctx, bounds, 0, GCornerNone);
  graphics_context_set_text_color(ctx, GColorBlack);

  const GFont text = prv_text_font();
  const GFont name = prv_artist_font();
  const GFont bold = prv_title_font();
  const GRect area = prv_text_area(bounds);

  if (s_private) {
    prv_draw_notice(ctx, area, "Encore", bold);
    return;
  }
  if (!s_heard || s_title[0] == '\0') {
    prv_draw_notice(ctx, area, "Open Encore on your phone", text);
    return;
  }

  const int16_t line_h = prv_line_height(text, area.size.w);
  const int16_t max_shift = line_h / SLANT;
  // One line for the artist, two at most for the title (one on a tight screen).
  const int16_t artist_box = prv_line_height(name, area.size.w) + 4;
  const int16_t title_box = (prv_tight_round() ? 1 : 2) * prv_line_height(bold, area.size.w) + 8;
  const bool lyric = s_lyric[0] != '\0';
  int16_t y = area.origin.y;

#if defined(PBL_ROUND)
  // On a round screen the whole of it sits in the middle, where the circle is widest.
  {
    const int16_t artist_h = prv_height(s_artist, name, GRect(0, 0, area.size.w, artist_box));
    const int16_t title_h = prv_height(s_title, bold, GRect(0, 0, area.size.w * 9 / 10, title_box));
    int16_t whole = artist_h + ARTIST_GAP + title_h;
    if (lyric) {
      const int16_t lyric_h = prv_height(
          s_lyric, text, GRect(0, 0, area.size.w * 4 / 5, 2 * line_h + DESCENDER_ROOM));
      whole += TITLE_GAP + RULE_SPACE + lyric_h;
    } else if (s_liked) {
      whole += TITLE_GAP + RULE_SPACE + HEART_ROOM / 2;
    }
    const int16_t centred = (bounds.size.h - whole) / 2 - 2;
    if (centred > y) {
      y = centred;
    }
  }
#endif

  y += prv_draw(ctx, s_artist, name, prv_row(area, y, artist_box));
  y += ARTIST_GAP;
  y += prv_draw(ctx, s_title, bold, prv_row(area, y, title_box));
  y += TITLE_GAP;

  if (!lyric) {
    if (s_liked) {
      prv_draw_heart(ctx,
                     PBL_IF_ROUND_ELSE(area.origin.x + area.size.w / 2, area.origin.x + 7),
                     y + HEART_ROOM / 2);
    }
    return;
  }

  const int16_t bottom = area.origin.y + area.size.h;
#if !defined(PBL_ROUND)
  // As in the mock-up, the rule and the line sit at the foot of a rectangular screen. A
  // long title or line leaves no room to spare, and they follow the title.
  const int16_t room = bottom - y - RULE_SPACE;
  if (room >= artist_box) {
    const int16_t lyric_h =
        prv_height(s_lyric, text, GRect(0, 0, area.size.w - max_shift, room)) + DESCENDER_ROOM;
    if (lyric_h < room) {
      y = bottom - lyric_h - RULE_SPACE;
    }
  }
#endif

  // The rule, then the line being sung: as many whole lines as there is room for, two at
  // most on a round screen.
  int16_t lyric_room = bottom - y - RULE_SPACE;
#if defined(PBL_ROUND)
  if (lyric_room > 2 * line_h + DESCENDER_ROOM) {
    lyric_room = 2 * line_h + DESCENDER_ROOM;
  }
#endif
  if (lyric_room >= line_h) {
    const GRect row = prv_row(area, y + RULE_SPACE, lyric_room);
    graphics_context_set_text_color(ctx, prv_accent());
    graphics_draw_text(ctx, s_lyric, text,
                       GRect(row.origin.x, row.origin.y, row.size.w - max_shift, row.size.h),
                       GTextOverflowModeTrailingEllipsis, prv_alignment(), NULL);
    // The content layer sits at the window's top left, so its coordinates are the screen's.
    // A letter can start a pixel left of its box: the slant takes that in.
    const GRect frame = layer_get_frame(layer);
    prv_slant(ctx, GRect(frame.origin.x + row.origin.x - SLANT_MARGIN,
                         frame.origin.y + row.origin.y, row.size.w + SLANT_MARGIN, row.size.h),
              line_h);
  }
  // Last, so that the slant leaves the heart alone.
  prv_draw_rule(ctx, prv_row(area, y, RULE_SPACE), y);
}

static void prv_update_icons(void) {
  action_bar_layer_set_icon_animated(s_action_bar, BUTTON_ID_SELECT,
                                     s_playing ? s_icon_pause : s_icon_play, true);
}

// --- Messages ---

static void prv_send(uint8_t cmd) {
  DictionaryIterator *iter;
  if (app_message_outbox_begin(&iter) != APP_MSG_OK || !iter) {
    return;
  }
  dict_write_uint8(iter, MESSAGE_KEY_cmd, cmd);
  app_message_outbox_send();
}

static void prv_hello(void *data) {
  s_hello_timer = NULL;
  if (s_heard) {
    return;
  }
  prv_send(CMD_HELLO);
  // Until the phone answers: Encore may not be running yet.
  s_hello_timer = app_timer_register(HELLO_RETRY_MS, prv_hello, NULL);
}

static void prv_copy_text(char *out, size_t size, const Tuple *t) {
  if (!t || t->type != TUPLE_CSTRING) {
    out[0] = '\0';
    return;
  }
  size_t length = t->length;
  if (length >= size) {
    length = size - 1;
  }
  memcpy(out, t->value->cstring, length);
  out[length] = '\0';
}

static bool prv_read_flag(const Tuple *t) {
  if (!t) {
    return false;
  }
  if (t->type == TUPLE_UINT || t->type == TUPLE_INT) {
    switch (t->length) {
      case 1:
        return t->value->uint8 != 0;
      case 2:
        return t->value->uint16 != 0;
      case 4:
        return t->value->uint32 != 0;
      default:
        return false;
    }
  }
  return false;
}

static void prv_inbox_received(DictionaryIterator *iter, void *context) {
  // The phone always sends the whole state, so a missing key is an empty one.
  prv_copy_text(s_title, sizeof(s_title), dict_find(iter, MESSAGE_KEY_title));
  prv_copy_text(s_artist, sizeof(s_artist), dict_find(iter, MESSAGE_KEY_artist));
  prv_copy_text(s_lyric, sizeof(s_lyric), dict_find(iter, MESSAGE_KEY_lyric));
  s_playing = prv_read_flag(dict_find(iter, MESSAGE_KEY_playing));
  s_liked = prv_read_flag(dict_find(iter, MESSAGE_KEY_liked));
  // Missing means private: the stricter reading, as on the Wear OS watch.
  const Tuple *private_flag = dict_find(iter, MESSAGE_KEY_private);
  s_private = private_flag ? prv_read_flag(private_flag) : true;
  if (s_private) {
    s_title[0] = '\0';
    s_artist[0] = '\0';
    s_lyric[0] = '\0';
  }
  s_heard = true;
  if (s_hello_timer) {
    app_timer_cancel(s_hello_timer);
    s_hello_timer = NULL;
  }
  prv_update_icons();
  layer_mark_dirty(s_content);
}

static void prv_inbox_dropped(AppMessageResult reason, void *context) {
  APP_LOG(APP_LOG_LEVEL_WARNING, "Dropped a message: %d", (int)reason);
}

static void prv_outbox_failed(DictionaryIterator *iter, AppMessageResult reason, void *context) {
  APP_LOG(APP_LOG_LEVEL_INFO, "The phone didn't take a message: %d", (int)reason);
}

// --- Buttons ---

static void prv_up_click(ClickRecognizerRef recognizer, void *context) {
  prv_send(CMD_PREVIOUS);
}

static void prv_select_click(ClickRecognizerRef recognizer, void *context) {
  prv_send(CMD_PLAY_PAUSE);
  // Shown at once; the phone's answer puts it right if the press didn't take.
  s_playing = !s_playing;
  prv_update_icons();
}

static void prv_down_click(ClickRecognizerRef recognizer, void *context) {
  prv_send(CMD_NEXT);
}

// Like or unlike the song playing (the phone decides which, from what it knows).
static void prv_like_click(ClickRecognizerRef recognizer, void *context) {
  prv_send(CMD_LIKE);
  vibes_short_pulse();
  if (!s_private && s_title[0] != '\0') {
    s_liked = !s_liked;
    layer_mark_dirty(s_content);
  }
}

static void prv_click_config(void *context) {
  window_single_click_subscribe(BUTTON_ID_UP, prv_up_click);
  window_single_click_subscribe(BUTTON_ID_SELECT, prv_select_click);
  window_single_click_subscribe(BUTTON_ID_DOWN, prv_down_click);
  window_long_click_subscribe(BUTTON_ID_SELECT, LONG_PRESS_MS, prv_like_click, NULL);
}

// --- The window ---

static void prv_window_load(Window *window) {
  Layer *root = window_get_root_layer(window);
  const GRect bounds = layer_get_bounds(root);

  s_content = layer_create(bounds);
  layer_set_update_proc(s_content, prv_content_update);
  layer_add_child(root, s_content);

  s_icon_prev = gbitmap_create_with_resource(RESOURCE_ID_ICON_PREV);
  s_icon_play = gbitmap_create_with_resource(RESOURCE_ID_ICON_PLAY);
  s_icon_pause = gbitmap_create_with_resource(RESOURCE_ID_ICON_PAUSE);
  s_icon_next = gbitmap_create_with_resource(RESOURCE_ID_ICON_NEXT);

  s_action_bar = action_bar_layer_create();
  action_bar_layer_set_background_color(s_action_bar, GColorBlack);
  action_bar_layer_set_click_config_provider(s_action_bar, prv_click_config);
  action_bar_layer_set_icon(s_action_bar, BUTTON_ID_UP, s_icon_prev);
  action_bar_layer_set_icon(s_action_bar, BUTTON_ID_SELECT, s_icon_play);
  action_bar_layer_set_icon(s_action_bar, BUTTON_ID_DOWN, s_icon_next);
  action_bar_layer_add_to_window(s_action_bar, window);
}

static void prv_window_unload(Window *window) {
  action_bar_layer_destroy(s_action_bar);
  layer_destroy(s_content);
  gbitmap_destroy(s_icon_prev);
  gbitmap_destroy(s_icon_play);
  gbitmap_destroy(s_icon_pause);
  gbitmap_destroy(s_icon_next);
}

static void prv_init(void) {
  s_window = window_create();
  window_set_background_color(s_window, GColorWhite);
  window_set_window_handlers(s_window, (WindowHandlers){
                                           .load = prv_window_load,
                                           .unload = prv_window_unload,
                                       });
  window_stack_push(s_window, true);

  app_message_register_inbox_received(prv_inbox_received);
  app_message_register_inbox_dropped(prv_inbox_dropped);
  app_message_register_outbox_failed(prv_outbox_failed);
  app_message_open(INBOX_SIZE, OUTBOX_SIZE);

  // Tell the phone the app is open: it sends Now Playing only while it is.
  prv_hello(NULL);
}

static void prv_deinit(void) {
  if (s_hello_timer) {
    app_timer_cancel(s_hello_timer);
  }
  window_destroy(s_window);
}

int main(void) {
  prv_init();
  app_event_loop();
  prv_deinit();
}
