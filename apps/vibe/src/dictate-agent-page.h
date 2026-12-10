/* dictate-agent-page: "Coding agent", from Vibe's Settings while Vibe Dev mode is on: which agent writes the apps
 * Vibe is asked to make.
 *
 * The agents are devd's. A tap on one that is still to be installed or signed in to puts the same cards on the
 * conversation as asking Vibe would (dictate-tools.h); a tap on any makes it the one Vibe uses when none is named.
 *
 * (Whose model Vibe chats with is not chosen here, or anywhere in the settings: dictate-provider.h.) */
#pragma once

#include "dictate-tools.h"

#include <gtk/gtk.h>
#include <vibeos.h>

G_BEGIN_DECLS

/* `action`, a card to show on the conversation, over which these pages are */
typedef void (*DictateAgentShowCard) (DictateAction *action, gpointer data);

GtkWidget *dictate_agent_page_new (GtkWidget *window, VibeosPageStack *pages, GSettings *settings,
                                   DictateAgentShowCard show_card, gpointer data);

G_END_DECLS
