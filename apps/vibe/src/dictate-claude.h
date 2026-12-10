/* dictate-claude: Claude's Messages API (POST /v1/messages), for dictate-remote.c when the provider is Claude
 * (dictate-provider.h). The conversation is kept in the form dictate-remote.c keeps it for every server (system,
 * user, assistant with "tool_calls", "tool" results); this turns it into a request, and the streamed reply back.
 *
 * Claude's reasoning comes as "thinking" blocks, which must go back unchanged with the tool results of the turn that
 * made them: dictate_claude_content () is the reply's blocks, which dictate-remote.c keeps on the assistant message
 * (member DICTATE_CLAUDE_CONTENT). Only the turn being answered sends them back; older turns go as their text and
 * tool calls, since they are bound to the exact history that came before them, which gets shorter as old turns are
 * dropped. */
#pragma once

#include <gio/gio.h>
#include <json-glib/json-glib.h>

#include "dictate-brain.h"

G_BEGIN_DECLS

#define DICTATE_CLAUDE_VERSION "2026-10-21"
/* on a tool's message, kept here and never sent as it is: a picture (a JPEG in base64) that goes with its result */
#define DICTATE_PICTURE "vibeos_picture"

#define DICTATE_CLAUDE_CONTENT "claude_content"

/* whether `model` takes the server's fallback when a safety check declines it, and the effort setting */
gboolean       dictate_claude_has_fallbacks (const char *model);
/* the request body: `messages` (JsonNode *, as dictate-remote.c keeps them), `tools` as an OpenAI "tools" array or
 * NULL */
GBytes        *dictate_claude_body          (const char *model, GPtrArray *messages, JsonNode *tools);

/* one reply, from its stream */
typedef struct _DictateClaude DictateClaude;

DictateClaude *dictate_claude_new           (void);
void           dictate_claude_free          (DictateClaude *self);
G_DEFINE_AUTOPTR_CLEANUP_FUNC (DictateClaude, dictate_claude_free)
/* one event's JSON (a "data:" line): its piece of the reply's text ("" when it has none), or NULL at the reply's
 * end. An error event sets `error` and returns NULL. */
char          *dictate_claude_event         (DictateClaude *self, const char *json, GError **error);
/* the tool calls the reply made, appended to `calls` (DictateBrainCall *); none when it was cut off or declined,
 * since their input may not be whole */
void           dictate_claude_calls         (DictateClaude *self, GPtrArray *calls);
/* the reply's content blocks, to be sent back with the tool results: a new array node */
JsonNode      *dictate_claude_content       (DictateClaude *self);
/* "end_turn", "tool_use", "max_tokens", "refusal"…, or "" */
const char    *dictate_claude_stop          (DictateClaude *self);
void           dictate_claude_tokens        (DictateClaude *self, int *read, int *written);

G_END_DECLS
