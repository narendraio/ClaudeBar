# ClaudeBar

A native macOS **Touch Bar** companion for [Claude Code](https://claude.com/claude-code).

ClaudeBar lives in the Touch Bar **Control Strip** (right side, next to brightness/volume). Tap it to see your usage, approve permission prompts, watch live sessions, and get a little celebration when a task finishes — all without leaving the Touch Bar.

> ⚠️ Requires a Mac with a physical Touch Bar (e.g. the 2016–2021 Intel/M1 MacBook Pro). No Touch Bar, no app.

---

## Features

- **Control Strip icon** with a live status dot — gray (idle), green (Claude is working), blue (your turn), red (waiting on a permission decision). The icon animates while Claude is busy.
- **Current Usage** — the real `/usage` numbers: current 5-hour **session** and 7-day **week** limits, each with a `% used` gauge and reset time.
- **Usage** — 30-day token total, estimated cost, today's tokens, and a sparkline.
- **Sessions** — every running Claude Code session with a live context-window fill gauge; tap one to focus its terminal window.
- **Bash permission prompts on the Touch Bar** — when Claude asks to run a Bash command, Allow / Deny / Always right from the Touch Bar. Risky commands (`rm -rf`, `sudo`, force-push, …) are flagged. "Always" appends to an allowlist for silent auto-approval.
- **"Done" animation** — a Lottie celebration plays across the bar when a session finishes a turn (skipped if that session's terminal is already frontmost).
- **Compaction progress bar** — a "Compacting conversation… NN%" bar while Claude compacts the context.

## How it works

ClaudeBar is a Swift Package Manager executable assembled into a `.app` bundle. It runs as a menu-bar-less `.accessory` agent and renders into the Touch Bar Control Strip using private `DFRFoundation` APIs (the technique pioneered by [Pock](https://github.com/pigigaldi/Pock) / [MTMR](https://github.com/Toxblh/MTMR)).

It talks to Claude Code through:

- **Local transcript files** — `~/.claude/projects/**/*.jsonl` for token/cost usage (read-only).
- **Session files** — `~/.claude/sessions/<pid>.json` for live session state.
- **Hooks** (see install) — a `PreToolUse` hook bridges Bash permission prompts to the Touch Bar; `Stop` and `PreCompact` hooks drop event files the app reacts to.
- **The statusLine command** — Claude Code feeds subscription rate limits to the status line on stdin; a small patch tees that JSON to a file ClaudeBar reads (this is the only local source of the `/usage` numbers).

### Privacy

Everything stays on your machine. ClaudeBar makes **no network requests** — it only reads local Claude Code files. The numbers it shows are computed locally or copied from data Claude Code already produces.

---

## Build

```bash
git clone https://github.com/narendraio/ClaudeBar.git
cd ClaudeBar
./build.sh        # compiles release + assembles ClaudeBar.app
open ClaudeBar.app
```

Requirements: macOS 13+, Swift 5.9+ (Xcode command-line tools), a Touch Bar. The Lottie dependency is fetched automatically by SwiftPM on first build.

To launch automatically at login, add `ClaudeBar.app` in **System Settings → General → Login Items**.

## Install the Claude Code integration

The Touch Bar UI works on its own, but the permission prompts, "done" animation, compaction bar, and live `/usage` numbers need three hooks and a one-line status-line patch in `~/.claude`.

Run the installer:

```bash
./install.sh
```

It copies the hook scripts into `~/.claude/claudebar/`, patches your status line to expose rate limits, and prints the `hooks` block to add to `~/.claude/settings.json`. Then start a **fresh** `claude` session (hooks are snapshotted at session start).

> **What this changes globally:** the hooks live in `~/.claude/settings.json`, so they apply to *every* Claude Code session on your machine, not just this project. While ClaudeBar is running, default-mode Bash calls route to the Touch Bar for approval; the permission hook checks `pgrep ClaudeBar` and defers (normal terminal behavior) whenever the app isn't running. Remove the `hooks` block to fully opt out.

---

## Project layout

```
Sources/ClaudeBar/
  main.swift                 NSApplication bootstrap (.accessory policy)
  AppDelegate.swift          Touch Bar UI, navigation, all screens
  PrivateTouchBarAPI.swift   DFRFoundation Control Strip wrappers
  UsageStore.swift           parses ~/.claude/projects/**/*.jsonl
  RateLimits.swift           reads the statusLine-captured /usage limits
  Sessions.swift             live session + context-window detection
  Permissions.swift          file-based IPC with the permission hook
  TerminalFocus.swift        parent-PID walk to focus a session's terminal
  ContextBarView.swift       pill gauge   SparklineView.swift  usage chart
  DoneAnimationView.swift    Lottie "done" celebration
  CompactionProgressView.swift  compaction progress bar
hooks/                       permission / stop / compact hook scripts
build.sh                     build + bundle    install.sh  hook setup
```

## Credits

- Animations via [lottie-ios](https://github.com/airbnb/lottie-ios).
- Control Strip technique from [Pock](https://github.com/pigigaldi/Pock) and [MTMR](https://github.com/Toxblh/MTMR).

Not affiliated with Anthropic. "Claude" and "Claude Code" are trademarks of Anthropic.

## License

[MIT](LICENSE) © 2026 Narendra
