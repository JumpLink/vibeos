/* dictate-provider: the model providers Vibe can chat through with the user's own account, besides VibeOS's server
 * (the default, which is the talk-brain setting). The user picks one in Settings, Models (vibeos.Dictate
 * chat-provider) and gives it an API key; what Vibe reads on the phone to answer then goes to that company.
 *
 * Keys and the chosen model of each are files of the user's own, 0600, in vibeos-dictate/providers under the user's
 * data directory. They are never logged, and never sent anywhere but to their own provider. A provider is never sent
 * the phone's id or secret: those are for VibeOS's server alone (dictate-device.h). */
#pragma once

#include <glib.h>

G_BEGIN_DECLS

typedef enum {
  DICTATE_API_OPENAI,           /* POST <url>/chat/completions, Authorization: Bearer <key> */
  DICTATE_API_CLAUDE,           /* POST <url>/messages, x-api-key: <key> (dictate-claude.h) */
} DictateApi;

typedef struct {
  const char *id;               /* "claude": the chat-provider setting */
  const char *name;             /* "Claude" */
  const char *company;          /* "Anthropic": who gets what Vibe reads */
  const char *url;              /* the API's base */
  const char *keys_at;          /* where the user makes a key */
  const char *model;            /* the model before one is chosen, or NULL: the user must choose one */
  DictateApi api;
} DictateProvider;

const DictateProvider *dictate_providers          (guint *n);
/* NULL for "vibeos", "" and anything unknown */
const DictateProvider *dictate_provider_by_id     (const char *id);
/* the provider whose API is at `url`, or NULL (VibeOS's server, or a model on the phone) */
const DictateProvider *dictate_provider_for_url   (const char *url);
/* its API's base: the provider's, or VIBE_<ID>_URL in the environment (the tests) */
const char            *dictate_provider_url       (const DictateProvider *provider);

/* the user's key, or NULL when there is none */
char                  *dictate_provider_key       (const DictateProvider *provider);
/* kept, or removed with NULL or "" */
gboolean               dictate_provider_set_key   (const DictateProvider *provider, const char *key, GError **error);
/* the chosen model, else the provider's default, else NULL */
char                  *dictate_provider_model     (const DictateProvider *provider);
gboolean               dictate_provider_set_model (const DictateProvider *provider, const char *model,
                                                   GError **error);
/* has a key and a model: Vibe can chat through it */
gboolean               dictate_provider_ready     (const DictateProvider *provider);

G_END_DECLS
