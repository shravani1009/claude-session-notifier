# session-notifier for Claude Code
# Shows a Windows toast when a session is done, asks a question, needs a
# permission, has a plan ready, or has been sitting idle waiting for you.
# Run by the plugin's hooks; the hook event arrives as JSON on stdin.
#
# Everything you may want to touch lives in ~/.claude/session-notifier/:
#   muted          if this file exists, no popups
#   config.json    optional overrides of the defaults below
#   notify.log     errors, if any
#   last-event.txt the last event a hook sent (proof the hooks run)

# ---- defaults (override in config.json) -------------------------------------
$Config = @{
    skipWhenClaudeFocused = $true   # no popup while the Claude desktop app is the window in front
    maxSummary            = 140     # characters of summary text in the popup
    idleDedupeSeconds     = 900     # skip the "still waiting" reminder if this session popped up recently
    notifyOn = @{ done = $true; waiting = $true; question = $true; permission = $true; idle = $true }
}
$PermissionDedupeSecs = 30          # PermissionRequest and Notification can both report one prompt
# App the toast is shown under. PowerShell's ID works from any process.
$AppId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
# -----------------------------------------------------------------------------

$ErrorActionPreference = 'Stop'
$Here     = Join-Path $HOME '.claude\session-notifier'
$StateDir = Join-Path $Here 'state'
$LogFile  = Join-Path $Here 'notify.log'
if (-not (Test-Path -LiteralPath $Here)) { New-Item -ItemType Directory -Path $Here -Force | Out-Null }

$ConfigFile = Join-Path $Here 'config.json'
if (Test-Path -LiteralPath $ConfigFile) {
    try {
        $user = Get-Content -LiteralPath $ConfigFile -Raw | ConvertFrom-Json
        foreach ($k in 'skipWhenClaudeFocused', 'maxSummary', 'idleDedupeSeconds') {
            if ($null -ne $user.$k) { $Config[$k] = $user.$k }
        }
        if ($user.notifyOn) {
            foreach ($prop in $user.notifyOn.PSObject.Properties) { $Config.notifyOn[$prop.Name] = [bool]$prop.Value }
        }
    } catch { Add-Content -LiteralPath $LogFile -Value "config.json ignored: $($_.Exception.Message)" -Encoding UTF8 }
}

function Write-Log([string]$msg) {
    try { Add-Content -LiteralPath $LogFile -Value ("{0:u}  {1}" -f (Get-Date), $msg) -Encoding UTF8 } catch {}
}

# Strip markdown and code so the popup reads as plain text.
function Get-PlainText([string]$t) {
    if (-not $t) { return '' }
    $t = [regex]::Replace($t, '(?s)```.*?```', ' ')
    $lines = foreach ($line in ($t -split "`r?`n")) {
        if ($line -match '^\s*\|') { continue }                       # table rows
        if ($line -match '^\s*#{1,6}\s') { continue }                 # headings ("## Summary")
        $line = $line -replace '^\s*(>|[-*+]|\d+[.)])\s+', ''         # quotes, bullets
        $line
    }
    $t = ($lines -join ' ')
    $t = $t -replace '\[([^\]]+)\]\([^)]+\)', '$1'                  # [text](link) -> text
    $t = $t -replace '\*\*|__|`', ''
    ($t -replace '\s+', ' ').Trim()
}

function Get-Short([string]$t, [int]$n) {
    if ($t.Length -le $n) { return $t }
    $cut = $t.Substring(0, $n)
    $sp = $cut.LastIndexOf(' ')
    if ($sp -gt $n * 0.6) { $cut = $cut.Substring(0, $sp) }
    $cut.TrimEnd(' ', ',', ';', ':', '-') + [char]0x2026
}

# The last line of a message that holds a question, for "waiting on you" popups.
function Get-QuestionLine([string]$t) {
    $lines = @($t -split "`r?`n" | Where-Object { $_.Trim() -ne '' -and $_ -notmatch '^\s*```' })
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        if ($lines[$i] -match '\?\s*\**\s*$') { return $lines[$i] }
    }
    if ($lines.Count) { return $lines[-1] }
    ''
}

# Fallback when the event has no last_assistant_message: read the transcript.
function Get-LastAssistantText([string]$path) {
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return '' }
    $lines = @(Get-Content -LiteralPath $path -Tail 400 -Encoding UTF8)
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        if ($lines[$i] -notmatch '"type"\s*:\s*"assistant"') { continue }
        try { $o = $lines[$i] | ConvertFrom-Json } catch { continue }
        if ($o.type -ne 'assistant') { continue }
        $texts = @($o.message.content | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text })
        if ($texts.Count) { return ($texts -join "`n") }
    }
    ''
}

function Test-ClaudeFocused {
    Add-Type -Namespace CcNotify -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
'@
    $procId = [uint32]0
    [void][CcNotify.Win]::GetWindowThreadProcessId([CcNotify.Win]::GetForegroundWindow(), [ref]$procId)
    try { (Get-Process -Id $procId).ProcessName -eq 'claude' } catch { $false }
}

function Get-State([string]$sid) {
    $f = Join-Path $StateDir "$sid.json"
    if (Test-Path -LiteralPath $f) { try { return Get-Content -LiteralPath $f -Raw | ConvertFrom-Json } catch {} }
    $null
}

function Set-State([string]$sid, [string]$kind) {
    if (-not (Test-Path -LiteralPath $StateDir)) { New-Item -ItemType Directory -Path $StateDir | Out-Null }
    @{ kind = $kind; at = (Get-Date).ToUniversalTime().ToString('o') } | ConvertTo-Json -Compress |
        Set-Content -LiteralPath (Join-Path $StateDir "$sid.json") -Encoding UTF8
    # Drop state of sessions untouched for 2 days.
    Get-ChildItem -LiteralPath $StateDir -Filter *.json |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-2) } | Remove-Item -ErrorAction SilentlyContinue
}

function Get-SecondsSince($state) {
    if (-not $state) { return [double]::MaxValue }
    ((Get-Date).ToUniversalTime() - [datetime]::Parse($state.at).ToUniversalTime()).TotalSeconds
}

function Show-Toast([string]$title, [string]$body, [string]$footer) {
    [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
    $e = { param($s) [Security.SecurityElement]::Escape($s) }
    $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $xml.LoadXml(@"
<toast>
  <visual><binding template="ToastGeneric">
    <text>$(& $e $title)</text>
    <text>$(& $e $body)</text>
    <text placement="attribution">$(& $e $footer)</text>
  </binding></visual>
  <audio src="ms-winsoundevent:Notification.Default"/>
</toast>
"@)
    $toast = New-Object Windows.UI.Notifications.ToastNotification $xml
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($AppId).Show($toast)
}

try {
    if (Test-Path -LiteralPath (Join-Path $Here 'muted')) { exit 0 }

    [Console]::InputEncoding = [Text.Encoding]::UTF8
    $raw = [Console]::In.ReadToEnd()
    if (-not $raw.Trim()) { exit 0 }
    $ev = $raw | ConvertFrom-Json
    # Proof of life for troubleshooting: the last event any hook sent here.
    Set-Content -LiteralPath (Join-Path $Here 'last-event.txt') -Encoding UTF8 -Value (
        "{0:u}  {1}  {2}" -f (Get-Date), $ev.hook_event_name, $(if ($ev.tool_name) { $ev.tool_name } else { $ev.notification_type }))

    $sid     = if ($ev.session_id) { [string]$ev.session_id } else { 'unknown' }
    $project = if ($ev.cwd) { Split-Path -Leaf $ev.cwd } else { 'Claude' }
    $state   = Get-State $sid
    $kind = $null; $title = $null; $body = ''

    switch ([string]$ev.hook_event_name) {
        'Stop' {
            $text = [string]$ev.last_assistant_message
            if (-not $text) { $text = Get-LastAssistantText ([string]$ev.transcript_path) }
            $plain = Get-PlainText $text
            if ($plain -match '\?\s*$') {
                $kind = 'waiting'; $title = 'Waiting for your reply'
                $body = Get-PlainText (Get-QuestionLine $text)
            } else {
                $kind = 'done'; $title = 'Done'
                $body = $plain
            }
            if (-not $body) { $body = 'Claude finished its turn.' }
        }
        'PreToolUse' {
            if ($ev.tool_name -eq 'AskUserQuestion') {
                $qs = @($ev.tool_input.questions)
                $kind = 'question'; $title = 'Question for you'
                $body = Get-PlainText ([string]$qs[0].question)
                if ($qs.Count -gt 1) { $body += " (+$($qs.Count - 1) more)" }
            } elseif ($ev.tool_name -eq 'ExitPlanMode') {
                $kind = 'question'; $title = 'Plan ready for your approval'
                $plan = Get-PlainText ([string]$ev.tool_input.plan)
                $body = if ($plan) { $plan } else { 'Review the plan and approve or change it.' }
            }
        }
        'PermissionRequest' {
            $kind = 'permission'; $title = 'Needs your permission'
            $detail = $ev.tool_input.command
            if (-not $detail) { $detail = $ev.tool_input.file_path }
            if (-not $detail) { $detail = $ev.tool_input.url }
            $body = "$($ev.tool_name)" + $(if ($detail) { ": $detail" } else { '' })
        }
        'Notification' {
            switch ([string]$ev.notification_type) {
                'permission_prompt' {
                    if ($state -and $state.kind -eq 'permission' -and (Get-SecondsSince $state) -lt $PermissionDedupeSecs) { exit 0 }
                    $kind = 'permission'; $title = 'Needs your permission'; $body = [string]$ev.message
                }
                'idle_prompt' {
                    if ((Get-SecondsSince $state) -lt $Config.idleDedupeSeconds) { exit 0 }
                    $kind = 'idle'; $title = 'Still waiting for you'; $body = [string]$ev.message
                }
                'elicitation_dialog' {
                    $kind = 'question'; $title = 'Needs your input'; $body = [string]$ev.message
                }
                default { exit 0 }
            }
        }
        default { exit 0 }
    }
    if (-not $kind -or $Config.notifyOn[$kind] -eq $false) { exit 0 }

    # Only shown popups count for de-duplication, so stepping away after a
    # skipped popup still gets you the "still waiting" reminder.
    if ($Config.skipWhenClaudeFocused -and -not $env:CC_NOTIFY_FORCE -and (Test-ClaudeFocused)) { exit 0 }
    Set-State $sid $kind

    Show-Toast "$project - $title" (Get-Short $body ([int]$Config.maxSummary)) 'Claude Code'
} catch {
    Write-Log ("{0}: {1}" -f $_.InvocationInfo.ScriptLineNumber, $_.Exception.Message)
}
exit 0
