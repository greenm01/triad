+++
title = "Troubleshooting"
weight = 50
+++

# Troubleshooting

## Check the Session Log

Start with Triad's log summary:

```bash
triad logs
```

Compatibility symlinks point to the live logs. Check the session log first; it
is written earliest in the startup chain and captures River, Triad, and shell
output:

```bash
tail -n 200 ~/.local/state/triad/triad-session-latest.log
```

The daemon log points to the active supervised Triad process:

```bash
tail -n 200 ~/.local/state/triad/triad-latest.log
```

List all session logs:

```bash
ls -lt ~/.local/state/triad/
```

## Validate Your Config

Check for syntax errors without restarting:

```bash
triad validate-config
```

Point at a specific file:

```bash
triad validate-config --config ~/.config/triad/config.kdl
```

## Confirm IPC Is Responding

Inside a running session:

```bash
triad msg state
triad msg workspaces
```

If either hangs, Triad isn't running or the socket is missing:

```bash
ls $XDG_RUNTIME_DIR/triad.sock
```

## Session Doesn't Appear in Display Manager

Check where your display manager reads Wayland session files:

```bash
ls /usr/share/wayland-sessions/
ls ~/.local/share/wayland-sessions/
```

Install the desktop entry to the right location:

```bash
TRIAD_WAYLAND_SESSION_DIR=/usr/share/wayland-sessions \
  tools/install_live_session.sh
```

Many display managers ignore `~/.local/share/wayland-sessions`. Use the system
path unless you know yours supports user-local sessions.

## Shell Doesn't Start

If Triad starts but no bar or shell appears, check the log for failed launch
entries. Verify the shell command is on `PATH`:

```bash
which noctalia
which waybar
```

If a command is missing, install it or update the profile in your config:

```kdl
profile "waybar" {
  launch "waybar"
  stop   "pkill" "-x" "waybar"
}
```

## Workspace Buttons Are Missing

Run `triad msg workspaces` to check that Triad sees your workspaces. Check that
River is a build from `dc654a4` or later, which has `river-workspace-v1`. When it
is missing, the Triad log says "River optional protocol unavailable" for
`river_workspace_manager_v1`. If you updated from a Triad release with
`triad-wayland-proxy`, restart shells that were started through it. For Waybar,
check that your config uses `ext/workspaces`. For stock Noctalia 5.6, check that the
workspaces widget is present in the bar. See
[Shell Setup](@/configuration/shell-setup.md#standard-wayland-workspaces) for examples.

## A Red Banner Appears

Triad found problems in your config and didn't apply it. The banner's title
says what Triad did instead, and below it are the first few problems, each with
its file and line:

- **Config error: kept the running config.** A save didn't validate, so your
  session keeps the config it had.
- **Config error: Triad reload refused.** `triad-reload` (Ctrl+Alt+r by
  default) won't restart into a config that doesn't validate.
- **Config error: running your last good config.** Your config didn't validate
  at login, so Triad started with the last one that did, saved in
  `~/.local/state/triad/last-good-config.kdl`.
- **Config error: running Triad's built-in defaults.** The same, with no saved
  copy to fall back on.

Run `triad validate-config` for the full list, then fix and save. The banner
clears when a good config loads. Commands under `config-notification
{ reload-failed }` get the error text in `TRIAD_CONFIG_ERROR`.

## Config Edit Breaks Startup

Triad doesn't start with a config that fails validation; it falls back to the
last good config, then its built-in one, and shows the banner above. To start
from a specific file instead:

```bash
triad --config ~/.config/triad/config.kdl.bak
```

Or reset to defaults by moving your config aside — Triad writes a starter
config on first run if none exists.

## Enable Diagnostic Logging

Normal sessions keep behavior logs off. Enable them for a diagnostic session:

```bash
TRIAD_SESSION_DEV_MODE=1 ~/.local/bin/triad session
```

Logs are written to:

```bash
~/.local/state/triad/behavior/
```

Inside a running session, toggle dev mode without restarting:

```bash
triad msg dev-mode on
triad msg dev-mode status
triad msg dev-mode off
```

## Doctor the Live Session

Run the live-session doctor when you want the checks without doing a reload:

```bash
nimble doctorLive
```

This checks your config, Janet assets, live binaries, supervisor metadata, and
daemon identity. If the session is stale, it tells you to restart River/Triad
before you reload. `nimble liveReload` runs these checks automatically.

## Live Reload

To apply a new Triad build without losing your windows:

```bash
nimble liveReload
```

This builds release binaries, captures a restore snapshot, and asks the running
manager to restart. Your windows stay in place.

The shell manager can stay running through a WM reload.
Starting a new River/Triad session loads the newly installed processes.
