/* dictate-memory: what Vibe remembers about the user, kept on the phone, so that it still knows them tomorrow, and
 * after another model is chosen: short notes in vibeos-dictate/memory.txt in the user's data directory (readable by
 * the user alone, and theirs to edit). They are part of what the model is told with a question.
 *
 * The notes are the model's: every DICTATE_MEMORY_EVERY questions, on a thread of its own, it is given the notes and
 * what the user said since, and writes them again. Only the user's own words go into that, never Vibe's replies,
 * which can quote a message or a web page: what someone else wrote does not become something Vibe "knows".
 *
 * (The conversation itself is dictate-history.h's.) */
#pragma once

#include <glib.h>

G_BEGIN_DECLS

#define DICTATE_MEMORY_EVERY 4

/* the notes, a line each starting "- ", or NULL when there are none */
char *dictate_memory_notes       (void);
/* the user said this, to be taken into the notes; `address` is the model's server, asked when it is time */
void  dictate_memory_heard       (const char *said, const char *address);
/* what has not been taken in yet is dropped: the conversation was cleared */
void  dictate_memory_drop_pending (void);
/* all of it, the notes too */
void  dictate_memory_forget      (void);
/* until no notes are being written (the tests) */
void  dictate_memory_wait        (void);

G_END_DECLS
