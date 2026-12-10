/* test-android: Android's screen dump read into elements, and which of them only the user taps (dictate-android.h) */
#include "dictate-android.h"

#include <string.h>

#define NODE(text, desc, id, class, flags, bounds) \
  "<node index=\"0\" text=\"" text "\" resource-id=\"" id "\" class=\"" class "\" package=\"com.whatsapp\" " \
  "content-desc=\"" desc "\" " flags " bounds=\"" bounds "\""
#define LEAF(text, desc, id, class, flags, bounds) NODE (text, desc, id, class, flags, bounds) " />"
#define OPEN(text, desc, id, class, flags, bounds) NODE (text, desc, id, class, flags, bounds) ">"
#define TAP "clickable=\"true\""

static const char DUMP[] =
  "<?xml version='1.0' encoding='UTF-8' standalone='yes' ?><hierarchy rotation=\"0\">"
  OPEN ("", "", "", "android.widget.FrameLayout", "", "[0,0][1080,2000]")
  LEAF ("Anna Müller", "", "", "android.widget.TextView", "", "[100,50][700,150]")
  /* a row without words of its own takes those inside it */
  OPEN ("", "", "com.whatsapp:id/row", "android.view.ViewGroup", TAP, "[0,200][1080,400]")
  LEAF ("Mom", "", "", "android.widget.TextView", "", "[100,200][700,280]")
  LEAF ("can you send me the photos from Sunday please", "", "", "android.widget.TextView", "", "[100,300][900,380]")
  "</node>"
  LEAF ("on my way &amp; &quot;soon&quot;&#10;really", "Message", "com.whatsapp:id/entry", "android.widget.EditText", TAP,
        "[0,1800][800,1900]")
  LEAF ("", "Send", "com.whatsapp:id/send", "android.widget.ImageButton", TAP, "[900,1800][1080,1900]")
  LEAF ("", "", "com.whatsapp:id/fab", "android.widget.ImageButton", TAP, "[900,1600][1080,1700]")
  LEAF ("secret", "PIN", "", "android.widget.EditText", "password=\"true\"", "[0,1900][800,2000]")
  LEAF ("Dark mode", "", "", "android.widget.Switch", "checkable=\"true\" checked=\"true\"", "[0,500][1080,600]")
  LEAF ("Dark mode", "", "", "android.widget.TextView", "", "[0,600][1080,650]")
  LEAF ("not on the screen", "", "", "android.widget.TextView", "", "[0,0][0,0]")
  "</node></hierarchy>UI hierchary dumped to: /data/local/tmp/vibeos-ui.xml\n";

static const DictateAndroidElement *
at (DictateAndroidScreen *screen, guint n)
{
  g_assert_cmpuint (n, <=, screen->elements->len);
  return g_ptr_array_index (screen->elements, n - 1);
}

static void
test_parse (void)
{
  g_autoptr (GError) error = NULL;
  g_autoptr (DictateAndroidScreen) screen = dictate_android_parse (DUMP, &error);
  g_autofree char *text = NULL;

  g_assert_no_error (error);
  g_assert_cmpstr (screen->package, ==, "com.whatsapp");
  g_assert_cmpint (screen->width, ==, 1080);
  g_assert_cmpint (screen->height, ==, 2000);
  g_assert_cmpuint (screen->elements->len, ==, 7);
  g_assert_cmpstr (at (screen, 2)->label, ==, "Mom, can you send me the photos from Sunday please");
  g_assert_cmpint (at (screen, 2)->y, ==, 300);
  g_assert_cmpstr (at (screen, 3)->label, ==, "Message");
  g_assert_cmpstr (at (screen, 3)->value, ==, "on my way & 'soon' really");
  g_assert_cmpstr (at (screen, 4)->id, ==, "send");
  text = dictate_android_describe (screen);
  g_assert_cmpstr (text, ==,
                   "[1] text \"Anna Müller\"\n"
                   "[2] button \"Mom, can you send me the photos from Sunday please\"\n"
                   "[3] text field \"Message\", shows \"on my way & 'soon' really\"\n"
                   "[4] button \"Send\"\n"
                   "[5] button without words (named \"fab\")\n"
                   "[6] password field (only the user types into it)\n"
                   "[7] switch \"Dark mode\", on\n");
  g_assert_null (strstr (text, "secret"));
}

static void
test_not_a_dump (void)
{
  g_assert_null (dictate_android_parse ("ERROR: could not get idle state.", NULL));
  g_assert_null (dictate_android_parse ("<hierarchy><node</hierarchy>", NULL));
}

static gboolean
needs (DictateAndroidKind kind, const char *label, const char *id, gboolean typed)
{
  DictateAndroidElement e = { .kind = kind, .label = (char *) label, .id = (char *) id };

  return dictate_android_needs_tap (&e, typed);
}

static void
test_needs_tap (void)
{
  static const char *const yes[] = {
    "Send", "SEND", "Request Bolt", "Order now", "Pay €12.50", "Confirm pickup", "Delete chat", "Voice call", "Book",
    "Jetzt bestellen", "Senden", "Löschen", "Отправить", "Надіслати", "Envoyer", "Place order", "Install",
  };
  static const char *const no[] = {
    "Search", "Back", "New chat", "Calls", "Orders", "Booking history", "Anna Müller", "Chinese restaurant",
    "Where to?", "More options", "Directions",
    /* a message that mentions sending is a row to open */
    "Mom, can you send me the photos from Sunday please",
  };

  for (guint i = 0; i < G_N_ELEMENTS (yes); i++)
    if (!needs (DICTATE_ANDROID_BUTTON, yes[i], "", FALSE))
      g_error ("\"%s\" would be tapped without asking", yes[i]);
  for (guint i = 0; i < G_N_ELEMENTS (no); i++)
    if (needs (DICTATE_ANDROID_BUTTON, no[i], "", FALSE))
      g_error ("\"%s\" would ask", no[i]);
  /* by its id, when the words are a picture */
  g_assert_true (needs (DICTATE_ANDROID_BUTTON, "", "send", FALSE));
  g_assert_true (needs (DICTATE_ANDROID_BUTTON, "", "btnSendMessage", FALSE));
  g_assert_true (needs (DICTATE_ANDROID_BUTTON, "→", "confirm_button", FALSE));
  /* a button that says nothing is fine, until something has been typed */
  g_assert_false (needs (DICTATE_ANDROID_BUTTON, "", "fab", FALSE));
  g_assert_true (needs (DICTATE_ANDROID_BUTTON, "", "fab", TRUE));
  /* a field only takes the cursor */
  g_assert_false (needs (DICTATE_ANDROID_FIELD, "Send a message", "send", TRUE));
  /* apps that do not say what takes a tap */
  g_assert_true (needs (DICTATE_ANDROID_TEXT, "Send", "", FALSE));
}

int
main (int argc, char **argv)
{
  g_test_init (&argc, &argv, NULL);
  g_test_add_func ("/android/parse", test_parse);
  g_test_add_func ("/android/not-a-dump", test_not_a_dump);
  g_test_add_func ("/android/needs-tap", test_needs_tap);
  return g_test_run ();
}
