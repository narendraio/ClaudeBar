#!/bin/bash
# Installs ClaudeBar's Claude Code integration: copies the hook scripts into
# ~/.claude/claudebar/ and prints the settings.json / status-line snippets to
# add. It does NOT auto-edit your settings.json or status line (merging JSON
# and arbitrary shell scripts safely is your call) — it shows you exactly what
# to paste.
set -euo pipefail
cd "$(dirname "$0")"

CB="$HOME/.claude/claudebar"
mkdir -p "$CB"

echo "==> Installing hook scripts into $CB"
for h in permission-hook.py stop-hook.py compact-hook.py; do
    cp "hooks/$h" "$CB/$h"
    chmod +x "$CB/$h"
    echo "    $h"
done

cat <<EOF

==> Add this "hooks" block to ~/.claude/settings.json
    (merge it into an existing "hooks" object if you already have one):

  "hooks": {
    "PreToolUse": [
      { "matcher": "Bash", "hooks": [
        { "type": "command", "command": "$CB/permission-hook.py",
          "timeout": 120, "statusMessage": "Waiting for ClaudeBar Touch Bar…" } ] }
    ],
    "Stop": [
      { "hooks": [ { "type": "command", "command": "$CB/stop-hook.py", "timeout": 5 } ] }
    ],
    "PreCompact": [
      { "hooks": [ { "type": "command", "command": "$CB/compact-hook.py", "timeout": 5 } ] }
    ]
  }

==> Current Usage (the real /usage numbers) needs your statusLine command to
    tee its rate-limit data to a file. Add these lines right after the point
    where your status-line script reads stdin (e.g. after \`input=\$(cat)\`):

  rl=\$(printf '%s' "\$input" | jq -c '.rate_limits // empty' 2>/dev/null)
  if [ -n "\$rl" ]; then
      mkdir -p "$CB"
      printf '%s' "\$rl" > "$CB/ratelimits.json.tmp" && mv -f "$CB/ratelimits.json.tmp" "$CB/ratelimits.json"
  fi

    (If you don't use a statusLine, the rest of ClaudeBar still works; the
     Current Usage screen will just show a "send a prompt" hint.)

==> Then build and launch the app, and start a FRESH claude session
    (hooks are snapshotted at session start):

  ./build.sh && open ClaudeBar.app

Done.
EOF
