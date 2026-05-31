#!/usr/bin/python3
"""ClaudeBar Stop hook: records when a session finishes a turn (your turn now).

Non-blocking — just drops an event file that the ClaudeBar app picks up to
flash the Control Strip icon and post a macOS notification.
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
    "type": "stop",
    "cwd": cwd,
    "folder": os.path.basename(cwd),
    "session_id": data.get("session_id", ""),
    "ts": time.time(),
}
path = os.path.join(EVENTS, uuid.uuid4().hex + ".json")
tmp = path + ".tmp"
with open(tmp, "w") as f:
    json.dump(event, f)
os.replace(tmp, path)
sys.exit(0)
