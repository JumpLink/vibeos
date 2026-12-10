# Using another chat model in Vibe

Vibe chats with VibeOS's own model server. That needs no account and there is nothing to set up.

If you would rather use your own account with another company, write the file
`~/.config/vibeos/vibe.conf`. There is no setting for this in the app.

```ini
[chat]
provider=claude
key=sk-ant-your-key
model=claude-opus-5-5
```

| `provider` | Company | Make a key at | `model` |
|---|---|---|---|
| `claude` | Anthropic | platform.claude.com | optional, `claude-opus-5-5` if left out |
| `openai` | OpenAI | platform.openai.com | required |
| `deepseek` | DeepSeek | platform.deepseek.com | required |
| `zai` | Z.ai (GLM) | z.ai | required |

The file holds your key, so keep it to yourself: `chmod 600 ~/.config/vibeos/vibe.conf`.

A change is used from your next question. To go back to VibeOS, delete the file, or set `provider=vibeos`.

With your own account, what you ask Vibe, and what it reads on the phone to answer, goes to that company, which
bills you for it. The company is never sent the phone's VibeOS device ID. Web searches still go through VibeOS's
server.

The coding agent that writes your apps is separate: choose it in Vibe's settings, under **Development**, once Vibe
Dev mode is on.
