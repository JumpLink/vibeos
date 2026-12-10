/* dictate-provider: whose model Vibe chats with. VibeOS's own server (the talk-brain setting), unless the user says
 * otherwise in a file of their own, ~/.config/vibeos/vibe.conf. There is nothing for it in the settings:
 *
 *   [chat]
 *   provider=claude
 *   key=sk-ant-...
 *   model=claude-opus-5-5
 *
 * provider is claude, openai, deepseek or zai; key is an API key of one's own account; model may be left out for
 * Claude (docs/vibe-chat-model.md). What Vibe reads on the phone to answer then goes to that company. The key is
 * never logged, and never sent anywhere but to its own provider. A provider is never sent the phone's id or secret:
 * those are for VibeOS's server alone (dictate-device.h). */
#pragma once

#include <glib.h>

G_BEGIN_DECLS

typedef enum {
  DICTATE_API_OPENAI,           /* POST <url>/chat/completions, Authorization: Bearer <key> */
  DICTATE_API_CLAUDE,           /* POST <url>/messages, x-api-key: <key> (dictate-claude.h) */
} DictateApi;

typedef struct {
  const char *id;               /* "claude": provider= in vibe.conf */
  const char *name;             /* "Claude" */
  const char *company;          /* "Anthropic": who gets what Vibe reads */
  const char *url;              /* the API's base */
  const char *model;            /* the model when vibe.conf names none, or NULL: it must name one */
  DictateApi api;
} DictateProvider;

/* NULL for "vibeos", "" and anything unknown */
const DictateProvider *dictate_provider_by_id   (const char *id);
/* the one vibe.conf names, read now, or NULL: VibeOS's server */
const DictateProvider *dictate_provider_chosen  (void);
/* the provider whose API is at `url`, or NULL (VibeOS's server, or a model on the phone) */
const DictateProvider *dictate_provider_for_url (const char *url);
/* its API's base: the provider's, or VIBE_<ID>_URL in the environment (the tests) */
const char            *dictate_provider_url     (const DictateProvider *provider);
/* vibe.conf's key when it is this provider's, else NULL */
char                  *dictate_provider_key     (const DictateProvider *provider);
/* vibe.conf's model when it is this provider's, else the provider's default, else NULL */
char                  *dictate_provider_model   (const DictateProvider *provider);

G_END_DECLS
