# Mopsy 0.14.0

You can now ask Mopsy why your Mac is slow, using your own model.

- **Built-in assistant, off by default.**
  - It works with any OpenAI-format API (OpenAI, OpenRouter, DeepSeek, company gateways, local Ollama or LM Studio) or any Anthropic-format API.
  - Set it up in Settings → Assistant. Your API key is stored in the Keychain.
- **Ask it in two places:** the "Ask Mopsy" box in the panel, or `mopsy ask "…"` in a terminal.
  - It checks the system before it answers.
  - It can pause, unload or clean only within the limits you set for AI agents. Anything beyond that comes to you for approval.
- **Optional low-memory handling.** If you turn this on, the assistant steps in when memory runs critically low, then sends you a notification saying what it did.
- **Your data stays private.** Each day has a token budget. You can see and delete everything the assistant remembers. Home folder paths, user names, tokens, keys and e-mail addresses are removed before anything is sent.
