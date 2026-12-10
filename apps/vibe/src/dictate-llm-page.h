/* dictate-llm-page: "Models", from Vibe's Settings: whose model Vibe chats with, and which coding agent writes the
 * apps it is asked to make.
 *
 * Vibe chats with VibeOS's own server (the default, no account), or on the user's own account with another company
 * (dictate-provider.h): its API key is asked for, checked by asking for the account's models, and kept on the phone.
 * The coding agents are devd's, where Vibe Dev mode is on: a tap on one that is still to be installed or signed in to
 * puts the same cards on the conversation as asking Vibe would (dictate-tools.h), and a tap on a ready one makes it
 * the one Vibe uses. */
#pragma once

#include "dictate-tools.h"

#include <gtk/gtk.h>
#include <vibeos.h>

G_BEGIN_DECLS

/* `action`, a card to show on the conversation, over which these pages are */
typedef void (*DictateLlmShowCard) (DictateAction *action, gpointer data);

GtkWidget *dictate_llm_page_new (GtkWidget *window, VibeosPageStack *pages, GSettings *settings,
                                 DictateLlmShowCard show_card, gpointer data);
/* the Settings row's summary: "Vibe chats with VibeOS" */
char      *dictate_llm_summary  (GSettings *settings);

G_END_DECLS
