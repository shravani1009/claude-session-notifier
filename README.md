<img src="plugins/session-notifier/.claude-plugin/icon.png" width="96" alt="">

# session-notifier

A Claude Code plugin that pops up a Windows notification, with a one-line summary, whenever a session needs you:

| When | Popup |
|---|---|
| Claude finishes its turn | **myproject - Done**: first lines of what it did |
| Claude's last message asks you something | **myproject - Waiting for your reply**: the question |
| Claude asks a multiple-choice question | **myproject - Question for you** |
| A plan is ready for approval | **myproject - Plan ready for your approval** |
| A tool needs your permission | **myproject - Needs your permission**: `Bash: git push ...` |
| Still idle about a minute later, with no popup in the last 15 minutes | **myproject - Still waiting for you** |

It works in the Claude desktop app and in the terminal. Summaries are made from Claude's own message, with no extra model calls. While the Claude desktop app is the window in front, it stays quiet because you're already looking.

**Windows 10/11 only** for now. It uses the built-in toast API through Windows PowerShell, so there is nothing else to install.

## Install

In any terminal (PowerShell or Command Prompt):

```powershell
claude plugin marketplace add shravani1009/claude-session-notifier
claude plugin install session-notifier@session-notifier
```

Then restart Claude Code (or the Claude desktop app) so new sessions load the hooks.

Or in one step, inside a session (Claude Code 2.1.275 or later):

```
/plugin install session-notifier --marketplace shravani1009/claude-session-notifier
```

To try it from a local copy instead, pass the folder path to `marketplace add`, for example `claude plugin marketplace add C:\code\claude-session-notifier`.

## Update and uninstall

```powershell
claude plugin marketplace update session-notifier
claude plugin update session-notifier@session-notifier
```

```powershell
claude plugin uninstall session-notifier@session-notifier
```

Your settings in `%USERPROFILE%\.claude\session-notifier\` are left in place. Delete that folder to remove them too.

## Mute

- `/session-notifier:mute` and `/session-notifier:unmute` in any session, or
- create or delete the file `%USERPROFILE%\.claude\session-notifier\muted`.

## Settings

Create `%USERPROFILE%\.claude\session-notifier\config.json` and include only the settings you want to change:

```json
{
  "skipWhenClaudeFocused": true,
  "maxSummary": 140,
  "idleDedupeSeconds": 900,
  "notifyOn": { "done": true, "waiting": true, "question": true, "permission": true, "idle": true }
}
```

## Troubleshooting

In `%USERPROFILE%\.claude\session-notifier\`:

- `last-event.txt` shows the last event a hook sent. If it's missing, the hooks aren't running: restart the session, and check `claude plugin list`.
- `notify.log` shows errors.
- If popups don't appear even though `last-event.txt` updates, check Windows **Settings > System > Notifications**: notifications must be on, Do Not Disturb off, and "Windows PowerShell" allowed.

## Known limits

- Popups are labelled "Windows PowerShell". A script outside the Claude app can't show notifications under the app's name.
- Clicking a popup doesn't open the session.
