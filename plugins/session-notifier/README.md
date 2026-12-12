# session-notifier

Windows popups for Claude Code. Whenever a session finishes its turn, asks you a question, has a plan ready, needs your permission to run a tool, or has been waiting a while for your reply, a notification shows up over whatever you're doing, with the project name and a one-line summary taken from Claude's message.

- Works in the Claude desktop app and in the terminal, on Windows 10 and 11.
- Needs nothing else installed: it uses Windows PowerShell and the built-in notification system.
- Stays quiet while the Claude desktop app is the window in front.
- No extra model calls and no network access. Summaries are cut from Claude's own message.

## Install

Inside a Claude Code session (version 2.1.275 or later):

```
/plugin install session-notifier --marketplace shravani1009/claude-session-notifier
```

Then start a new session.

## Commands

- `/session-notifier:mute`: no popups until you unmute.
- `/session-notifier:unmute`: popups back on.

## Settings

Optional file `%USERPROFILE%\.claude\session-notifier\config.json`:

```json
{
  "skipWhenClaudeFocused": true,
  "maxSummary": 140,
  "idleDedupeSeconds": 900,
  "notifyOn": { "done": true, "waiting": true, "question": true, "permission": true, "idle": true }
}
```

The same folder holds `last-event.txt` (the last event received) and `notify.log` (errors) for troubleshooting.
