#!/usr/bin/python3
"""ClaudeBar PreToolUse permission hook.

Claude Code runs this before a Bash tool call. It hands the request to the
ClaudeBar Touch Bar app and blocks until the user taps Allow/Deny there.

Safety: if ClaudeBar isn't running, the session isn't in default permission
mode, or the user doesn't answer in time, the hook defers (prints nothing)
so Claude's normal terminal permission prompt happens as usual.
"""
import sys, os, json, time, uuid

BASE = os.path.expanduser("~/.claude/claudebar")
PENDING = os.path.join(BASE, "pending")
ALLOWLIST = os.path.join(BASE, "allowlist.txt")
POLL = 0.2
TIMEOUT = 110  # keep below the hook's own timeout in settings.json (120s)


def allowlisted(cmd):
    cmd = (cmd or "").strip()
    if not cmd:
        return False
    try:
        with open(ALLOWLIST) as f:
            return any(line.strip() == cmd for line in f)
    except FileNotFoundError:
        return False


def emit(decision=None, reason=None):
    if decision:
        out = {"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": decision}}
        if reason:
            out["hookSpecificOutput"]["permissionDecisionReason"] = reason
        sys.stdout.write(json.dumps(out))
    sys.exit(0)


def app_running():
    return os.system("pgrep -x ClaudeBar >/dev/null 2>&1") == 0


def main():
    try:
        data = json.load(sys.stdin)
    except Exception:
        emit()  # malformed input -> defer

    if data.get("tool_name") != "Bash":
        emit()
    if data.get("permission_mode") != "default":
        emit()  # leave acceptEdits / bypassPermissions / plan sessions alone

    ti = data.get("tool_input") or {}
    command = ti.get("command", "")
    if allowlisted(command):
        emit("allow")  # always-allowed earlier from the Touch Bar
    if not app_running():
        emit()  # ClaudeBar off -> normal terminal prompt

    os.makedirs(PENDING, exist_ok=True)
    rid = uuid.uuid4().hex
    req = os.path.join(PENDING, rid + ".req")
    dec = os.path.join(PENDING, rid + ".dec")

    cwd = data.get("cwd", "") or ""
    payload = {
        "id": rid,
        "tool": data.get("tool_name", ""),
        "command": ti.get("command", ""),
        "description": ti.get("description", ""),
        "cwd": cwd,
        "folder": os.path.basename(cwd),
        "session_id": data.get("session_id", ""),
        "ts": time.time(),
    }
    tmp = req + ".tmp"
    with open(tmp, "w") as f:
        json.dump(payload, f)
    os.replace(tmp, req)

    decision = None
    deadline = time.time() + TIMEOUT
    try:
        while time.time() < deadline:
            if os.path.exists(dec):
                with open(dec) as f:
                    decision = f.read().strip()
                break
            time.sleep(POLL)
    finally:
        for p in (req, dec):
            try:
                os.remove(p)
            except OSError:
                pass

    if decision == "allow":
        emit("allow")
    elif decision == "deny":
        emit("deny", "Denied from ClaudeBar Touch Bar")
    else:
        emit()  # timeout -> defer to normal prompt


if __name__ == "__main__":
    main()
