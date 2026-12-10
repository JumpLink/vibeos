#include "dictate-claude.h"

#include <string.h>

#define MAX_TOKENS 8000          /* the reasoning and the reply together; a spoken answer is far shorter */
#define MAX_BLOCKS 64

gboolean
dictate_claude_has_fallbacks (const char *model)
{
  static const char *const with[] = { "claude-opus-5", "claude-sonnet-5-5", "claude-fable-5", NULL };

  for (int i = 0; with[i]; i++)
    if (model && g_str_has_prefix (model, with[i]))
      return TRUE;
  return FALSE;
}

/* ---- the request ----------------------------------------------------------------------------------------------- */

static const char *
str (JsonObject *o, const char *name)
{
  JsonNode *n = o ? json_object_get_member (o, name) : NULL;

  return n && JSON_NODE_HOLDS_VALUE (n) && json_node_get_value_type (n) == G_TYPE_STRING ? json_node_get_string (n)
                                                                                        : NULL;
}

/* a tool call's arguments as the object Claude wants; {} when they are not one */
static JsonNode *
input_of (const char *arguments)
{
  JsonNode *n = arguments && *arguments ? json_from_string (arguments, NULL) : NULL;

  if (n && JSON_NODE_HOLDS_OBJECT (n))
    return n;
  g_clear_pointer (&n, json_node_unref);
  n = json_node_new (JSON_NODE_OBJECT);
  json_node_take_object (n, json_object_new ());
  return n;
}

static JsonObject *
text_block (const char *text)
{
  JsonObject *b = json_object_new ();

  json_object_set_string_member (b, "type", "text");
  json_object_set_string_member (b, "text", text);
  return b;
}

/* an assistant turn without the thinking blocks: its words and its tool calls */
static JsonArray *
assistant_plain (JsonObject *m)
{
  JsonArray *content = json_array_new ();
  const char *text = str (m, "content");
  JsonNode *calls = json_object_get_member (m, "tool_calls");

  if (text && *text)
    json_array_add_object_element (content, text_block (text));
  if (calls && JSON_NODE_HOLDS_ARRAY (calls))
    {
      JsonArray *list = json_node_get_array (calls);

      for (guint i = 0; i < json_array_get_length (list); i++)
        {
          JsonObject *call = json_array_get_object_element (list, i);
          JsonObject *f = json_object_get_object_member (call, "function");
          JsonObject *use = json_object_new ();

          json_object_set_string_member (use, "type", "tool_use");
          json_object_set_string_member (use, "id", str (call, "id") ? str (call, "id") : "");
          json_object_set_string_member (use, "name", f && str (f, "name") ? str (f, "name") : "");
          json_object_set_member (use, "input", input_of (f ? str (f, "arguments") : NULL));
          json_array_add_object_element (content, use);
        }
    }
  return content;
}

static void
add_turn (JsonBuilder *b, const char *role, JsonArray *content)
{
  JsonNode *n = json_node_new (JSON_NODE_ARRAY);

  json_node_take_array (n, content);
  json_builder_begin_object (b);
  json_builder_set_member_name (b, "role");
  json_builder_add_string_value (b, role);
  json_builder_set_member_name (b, "content");
  json_builder_add_value (b, n);
  json_builder_end_object (b);
}

GBytes *
dictate_claude_body (const char *model, GPtrArray *messages, JsonNode *tools)
{
  g_autoptr (JsonBuilder) b = json_builder_new ();
  g_autoptr (JsonGenerator) gen = json_generator_new ();
  g_autoptr (JsonNode) root = NULL;
  const char *system = NULL;
  guint last_question = 0;
  gsize length;
  char *data;

  for (guint i = 0; i < messages->len; i++)
    {
      JsonObject *m = json_node_get_object (messages->pdata[i]);
      const char *role = str (m, "role");

      if (!g_strcmp0 (role, "system"))
        system = str (m, "content");
      else if (!g_strcmp0 (role, "user"))
        last_question = i;
    }

  json_builder_begin_object (b);
  json_builder_set_member_name (b, "model");
  json_builder_add_string_value (b, model);
  json_builder_set_member_name (b, "max_tokens");
  json_builder_add_int_value (b, MAX_TOKENS);
  json_builder_set_member_name (b, "stream");
  json_builder_add_boolean_value (b, TRUE);
  if (dictate_claude_has_fallbacks (model))
    {
      /* a reply a safety check declines is answered by another model instead */
      json_builder_set_member_name (b, "fallbacks");
      json_builder_add_string_value (b, "default");
      /* a spoken answer should come quickly */
      json_builder_set_member_name (b, "output_config");
      json_builder_begin_object (b);
      json_builder_set_member_name (b, "effort");
      json_builder_add_string_value (b, "low");
      json_builder_end_object (b);
    }
  if (system && *system)
    {
      json_builder_set_member_name (b, "system");
      json_builder_add_string_value (b, system);
    }
  if (tools && JSON_NODE_HOLDS_ARRAY (tools))
    {
      JsonArray *list = json_node_get_array (tools);

      json_builder_set_member_name (b, "tools");
      json_builder_begin_array (b);
      for (guint i = 0; i < json_array_get_length (list); i++)
        {
          JsonObject *f = json_object_get_object_member (json_array_get_object_element (list, i), "function");
          JsonNode *schema = f ? json_object_get_member (f, "parameters") : NULL;

          if (!f || !str (f, "name"))
            continue;
          json_builder_begin_object (b);
          json_builder_set_member_name (b, "name");
          json_builder_add_string_value (b, str (f, "name"));
          if (str (f, "description"))
            {
              json_builder_set_member_name (b, "description");
              json_builder_add_string_value (b, str (f, "description"));
            }
          json_builder_set_member_name (b, "input_schema");
          if (schema)
            json_builder_add_value (b, json_node_copy (schema));
          else
            {
              json_builder_begin_object (b);
              json_builder_set_member_name (b, "type");
              json_builder_add_string_value (b, "object");
              json_builder_end_object (b);
            }
          json_builder_end_object (b);
        }
      json_builder_end_array (b);
    }

  json_builder_set_member_name (b, "messages");
  json_builder_begin_array (b);
  for (guint i = 0; i < messages->len; i++)
    {
      JsonObject *m = json_node_get_object (messages->pdata[i]);
      const char *role = str (m, "role");

      if (!g_strcmp0 (role, "user"))
        {
          JsonArray *content = json_array_new ();

          json_array_add_object_element (content, text_block (str (m, "content") ? str (m, "content") : ""));
          add_turn (b, "user", content);
        }
      else if (!g_strcmp0 (role, "assistant"))
        {
          JsonNode *kept = json_object_get_member (m, DICTATE_CLAUDE_CONTENT);
          JsonArray *content = i > last_question && kept && JSON_NODE_HOLDS_ARRAY (kept)
                               ? json_array_ref (json_node_get_array (kept)) : assistant_plain (m);

          /* a turn with nothing in it is not one the API takes */
          if (json_array_get_length (content) == 0)
            json_array_add_object_element (content, text_block ("…"));
          add_turn (b, "assistant", content);
        }
      else if (!g_strcmp0 (role, "tool"))
        {
          /* every result of one turn's calls goes in one user message */
          JsonArray *content = json_array_new ();

          for (; i < messages->len; i++)
            {
              JsonObject *r = json_node_get_object (messages->pdata[i]);
              JsonObject *result;

              if (g_strcmp0 (str (r, "role"), "tool"))
                break;
              result = json_object_new ();
              json_object_set_string_member (result, "type", "tool_result");
              json_object_set_string_member (result, "tool_use_id",
                                             str (r, "tool_call_id") ? str (r, "tool_call_id") : "");
              if (str (r, DICTATE_PICTURE))
                {
                  /* the words and the picture of them, in the result */
                  JsonArray *both = json_array_new ();
                  JsonObject *image = json_object_new (), *source = json_object_new ();

                  json_array_add_object_element (both, text_block (str (r, "content") ? str (r, "content") : ""));
                  json_object_set_string_member (source, "type", "base64");
                  json_object_set_string_member (source, "media_type", "image/jpeg");
                  json_object_set_string_member (source, "data", str (r, DICTATE_PICTURE));
                  json_object_set_string_member (image, "type", "image");
                  json_object_set_object_member (image, "source", source);
                  json_array_add_object_element (both, image);
                  json_object_set_array_member (result, "content", both);
                }
              else
                json_object_set_string_member (result, "content", str (r, "content") ? str (r, "content") : "");
              json_array_add_object_element (content, result);
            }
          i--;
          add_turn (b, "user", content);
        }
    }
  json_builder_end_array (b);
  json_builder_end_object (b);

  root = json_builder_get_root (b);
  json_generator_set_root (gen, root);
  data = json_generator_to_data (gen, &length);
  return g_bytes_new_take (data, length);
}

/* ---- the reply ------------------------------------------------------------------------------------------------- */

typedef struct {
  JsonObject *start;             /* the block as it started */
  GString    *text;              /* a text's, a thinking's, or a tool input's JSON, as it grows */
  GString    *signature;
} Block;

struct _DictateClaude {
  GPtrArray *blocks;             /* Block *, by index */
  char      *stop;
  int        read, written;
};

static void
block_free (Block *b)
{
  if (!b)
    return;
  g_clear_pointer (&b->start, json_object_unref);
  g_string_free (b->text, TRUE);
  g_string_free (b->signature, TRUE);
  g_free (b);
}

DictateClaude *
dictate_claude_new (void)
{
  DictateClaude *self = g_new0 (DictateClaude, 1);

  self->blocks = g_ptr_array_new_with_free_func ((GDestroyNotify) block_free);
  self->stop = g_strdup ("");
  return self;
}

void
dictate_claude_free (DictateClaude *self)
{
  if (!self)
    return;
  g_ptr_array_unref (self->blocks);
  g_free (self->stop);
  g_free (self);
}

static JsonObject *
object_member (JsonObject *o, const char *name)
{
  JsonNode *n = o ? json_object_get_member (o, name) : NULL;

  return n && JSON_NODE_HOLDS_OBJECT (n) ? json_node_get_object (n) : NULL;
}

char *
dictate_claude_event (DictateClaude *self, const char *json, GError **error)
{
  g_autoptr (JsonParser) parser = json_parser_new ();
  JsonObject *root;
  const char *type;
  gint64 index;

  if (!json_parser_load_from_data (parser, json, -1, NULL) || !JSON_NODE_HOLDS_OBJECT (json_parser_get_root (parser)))
    return g_strdup ("");
  root = json_node_get_object (json_parser_get_root (parser));
  type = str (root, "type");
  index = json_object_get_int_member_with_default (root, "index", -1);

  if (!g_strcmp0 (type, "message_start"))
    {
      JsonObject *usage = object_member (object_member (root, "message"), "usage");

      if (usage)
        self->read = json_object_get_int_member_with_default (usage, "input_tokens", 0);
    }
  else if (!g_strcmp0 (type, "content_block_start") && index >= 0 && index < MAX_BLOCKS)
    {
      JsonObject *start = object_member (root, "content_block");
      Block *b;

      if (!start)
        return g_strdup ("");
      while ((gint64) self->blocks->len <= index)
        g_ptr_array_add (self->blocks, NULL);
      block_free (self->blocks->pdata[index]);
      b = g_new0 (Block, 1);
      b->start = json_object_ref (start);
      b->text = g_string_new (NULL);
      b->signature = g_string_new (NULL);
      self->blocks->pdata[index] = b;
    }
  else if (!g_strcmp0 (type, "content_block_delta") && index >= 0 && index < (gint64) self->blocks->len
           && self->blocks->pdata[index])
    {
      Block *b = self->blocks->pdata[index];
      JsonObject *delta = object_member (root, "delta");
      const char *kind = delta ? str (delta, "type") : NULL;

      if (!g_strcmp0 (kind, "text_delta") && str (delta, "text"))
        {
          g_string_append (b->text, str (delta, "text"));
          return g_strdup (str (delta, "text"));
        }
      if (!g_strcmp0 (kind, "thinking_delta") && str (delta, "thinking"))
        g_string_append (b->text, str (delta, "thinking"));
      else if (!g_strcmp0 (kind, "signature_delta") && str (delta, "signature"))
        g_string_append (b->signature, str (delta, "signature"));
      else if (!g_strcmp0 (kind, "input_json_delta") && str (delta, "partial_json"))
        g_string_append (b->text, str (delta, "partial_json"));
    }
  else if (!g_strcmp0 (type, "message_delta"))
    {
      JsonObject *delta = object_member (root, "delta"), *usage = object_member (root, "usage");

      if (delta && str (delta, "stop_reason"))
        {
          g_free (self->stop);
          self->stop = g_strdup (str (delta, "stop_reason"));
        }
      if (usage)
        self->written = json_object_get_int_member_with_default (usage, "output_tokens", self->written);
    }
  else if (!g_strcmp0 (type, "message_stop"))
    return NULL;
  else if (!g_strcmp0 (type, "error"))
    {
      JsonObject *e = object_member (root, "error");

      /* the kind only: a message could hold what was asked */
      g_set_error (error, G_IO_ERROR, G_IO_ERROR_FAILED, "Claude: %s", e && str (e, "type") ? str (e, "type") : "error");
      return NULL;
    }
  return g_strdup ("");
}

void
dictate_claude_calls (DictateClaude *self, GPtrArray *calls)
{
  if (g_str_equal (self->stop, "max_tokens") || g_str_equal (self->stop, "refusal"))
    return;
  for (guint i = 0; i < self->blocks->len; i++)
    {
      Block *b = self->blocks->pdata[i];
      DictateBrainCall *c;

      if (!b || g_strcmp0 (str (b->start, "type"), "tool_use") || !str (b->start, "id") || !str (b->start, "name"))
        continue;
      c = g_new0 (DictateBrainCall, 1);
      c->id = g_strdup (str (b->start, "id"));
      c->name = g_strdup (str (b->start, "name"));
      c->arguments = g_strdup (b->text->len ? b->text->str : "{}");
      g_ptr_array_add (calls, c);
    }
}

JsonNode *
dictate_claude_content (DictateClaude *self)
{
  JsonArray *content = json_array_new ();
  JsonNode *n = json_node_new (JSON_NODE_ARRAY);

  for (guint i = 0; i < self->blocks->len; i++)
    {
      Block *b = self->blocks->pdata[i];
      const char *type;
      JsonObject *o;

      if (!b || !(type = str (b->start, "type")))
        continue;
      if (g_str_equal (type, "text"))
        {
          if (!b->text->len)
            continue;
          o = text_block (b->text->str);
        }
      else if (g_str_equal (type, "thinking"))
        {
          o = json_object_new ();
          json_object_set_string_member (o, "type", "thinking");
          json_object_set_string_member (o, "thinking", b->text->str);
          json_object_set_string_member (o, "signature", b->signature->str);
        }
      else if (g_str_equal (type, "tool_use"))
        {
          o = json_object_new ();
          json_object_set_string_member (o, "type", "tool_use");
          json_object_set_string_member (o, "id", str (b->start, "id") ? str (b->start, "id") : "");
          json_object_set_string_member (o, "name", str (b->start, "name") ? str (b->start, "name") : "");
          json_object_set_member (o, "input", input_of (b->text->str));
        }
      else
        /* anything else (a redacted thinking, a fallback's marker) as it came */
        o = json_object_ref (b->start);
      json_array_add_object_element (content, o);
    }
  json_node_take_array (n, content);
  return n;
}

const char *
dictate_claude_stop (DictateClaude *self)
{
  return self->stop;
}

void
dictate_claude_tokens (DictateClaude *self, int *read, int *written)
{
  *read = self->read;
  *written = self->written;
}
