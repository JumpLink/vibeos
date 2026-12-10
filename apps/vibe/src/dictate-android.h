/* dictate-android: using the phone's Android apps for the user (the "Android apps" area of What Agent can use).
 *
 * Android's screen is read as text: uiautomator's dump of it, made into a numbered list of what can be read and
 * tapped, which a model without eyes can work with. Taps, swipes and typing go back the same way. Both through
 * vibeos-android-helper (the vibeos-android-apps package), which does for the phone's user what needs root.
 *
 * What a tap does cannot be known, only guessed from its label. A button that looks like it sends, orders, pays or
 * deletes is not tapped by the model: it is proposed on a card, and tapped when the user taps the card. */
#pragma once

#include "dictate-tools-private.h"

G_BEGIN_DECLS

typedef enum {
  DICTATE_ANDROID_TEXT,
  DICTATE_ANDROID_BUTTON,       /* anything that takes a tap */
  DICTATE_ANDROID_FIELD,        /* takes typing */
  DICTATE_ANDROID_SWITCH,       /* on or off */
} DictateAndroidKind;

typedef struct {
  DictateAndroidKind kind;
  char *label;                  /* what it says; for a field, what it is for ("" when nothing tells) */
  char *value;                  /* a field's text; NULL otherwise */
  char *id;                     /* its resource id's name: "send", "search_box" */
  gboolean checked, password;
  int x, y;                     /* its middle, on Android's screen */
} DictateAndroidElement;

typedef struct {
  char *package;                /* the app in front */
  GPtrArray *elements;          /* DictateAndroidElement, top to bottom as Android lists them */
  int width, height;
} DictateAndroidScreen;

/* uiautomator's XML as a screen; NULL with `error` when it is not that */
DictateAndroidScreen *dictate_android_parse (const char *xml, GError **error);
void                  dictate_android_screen_free (DictateAndroidScreen *screen);
G_DEFINE_AUTOPTR_CLEANUP_FUNC (DictateAndroidScreen, dictate_android_screen_free)
/* the screen as the model reads it: a line for each element, numbered from 1 */
char                 *dictate_android_describe (const DictateAndroidScreen *screen);
/* tapping it may send, order, pay, delete or call: the user's tap, not the model's. `typed`: something has been
 * typed into this app, after which a button that says nothing may well be "send" */
gboolean              dictate_android_needs_tap (const DictateAndroidElement *element, gboolean typed);

/* vibeos-android-apps is installed */
gboolean              dictate_android_installed (void);

/* the tools (dictate-tools-phone.c's table) */
JsonNode *tool_android_open   (JsonObject *args, ToolRun *run, GError **error);
JsonNode *tool_android_screen (JsonObject *args, ToolRun *run, GError **error);
JsonNode *tool_android_tap    (JsonObject *args, ToolRun *run, GError **error);
JsonNode *tool_android_type   (JsonObject *args, ToolRun *run, GError **error);
JsonNode *tool_android_scroll (JsonObject *args, ToolRun *run, GError **error);
JsonNode *tool_android_back   (JsonObject *args, ToolRun *run, GError **error);

G_END_DECLS
