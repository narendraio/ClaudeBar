#!/usr/bin/python3
"""ClaudeBar PreCompact hook: signals that a conversation is being compacted.

Non-blocking — drops an event file that the ClaudeBar app picks up to show an
animated "Compacting conversation…" progress bar on the Touch Bar.
"""
import sys, os, json, time, uuid

BASE = os.path.expanduser("~/.claude/claudebar")
EVENTS = os.path.join(BASE, "events")

try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)

os.makedirs(EVENTS, exist_ok=True)
cwd = data.get("cwd", "") or ""
event = {
    "type": "compact",
    "cwd": cwd,
    "folder": os.path.basename(cwd),
    "session_id": data.get("session_id", ""),
    "trigger": data.get("trigger", ""),   # "manual" or "auto"
    "ts": time.time(),
}
path = os.path.join(EVENTS, uuid.uuid4().hex + ".json")
tmp = path + ".tmp"
with open(tmp, "w") as f:
    json.dump(event, f)
os.replace(tmp, path)
sys.exit(0)
