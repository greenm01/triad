# AGENTS.md — guide for AI coding agents

`CONTRIBUTING.md` holds the rules for every patch: checks, formatting, code,
config and command docs, dependencies, and commits. Read it first and follow
it. This file adds only what an agent needs beyond it.

## Working rules

1. Think before coding. State assumptions, surface tradeoffs, and ask when
   intent is genuinely ambiguous.
2. Keep changes simple. Do not add speculative features, abstractions, or
   configurability.
3. Make surgical edits. Touch only files needed for the request and clean up
   only the mess your change creates.
4. Define verification. Turn every bugfix or feature into concrete checks and
   run them before finishing when feasible.
5. Run `nph` on touched Nim files and `nim check` before every commit, and run
   Nim tests and builds serially, as `CONTRIBUTING.md` describes. These are
   the rules agents break most often.
6. Re-read `docs/triad-style-guide.md` and `docs/dod-architecture.md` at the
   start of every session and after every context compaction.

## Live reload

`nimble liveReload` swaps the binaries of the session it runs in. Run it only
inside your own Triad session, as the final verification step for runtime,
compositor, reload, or session-behavior changes, after automated tests and
build checks pass. If the session has had a recent keyboard lock, reload hang,
missing-manager incident, or manual recovery after `nimble liveReload`, do not
run it again without explicit human approval.

## DOD runtime direction

The runtime model is the source of truth. Production code should not rebuild
compositor-shaped object graphs or bypass the state/query layer.

When changing runtime, state, or systems code:

1. Prefer indexed queries and iterators over allocation-returning helpers in hot
   production paths.
2. Keep mutation centralized in `src/state` and `src/entities`; systems should
   use the `src/state/engine.nim` facade instead of reaching into entity tables
   or relationship indexes directly.
3. Keep daemon and protocol code as thin adapters: translate compositor events
   into model messages, and translate effects or projections back to compositor
   actions.
4. Treat `Model.update(msg)` as the reducer boundary. If profiling shows event
   copying is expensive, prefer an in-place reducer design over adding side
   mutation paths.

## Live debugging evidence

For live reload, compositor, focus, session restore, or window-placement bugs:

1. Do not delete `$XDG_RUNTIME_DIR/triad-live-restore.json` as cleanup. Live
   restore preserves this handoff file and marks it with
   `restore_status: "applied"` after a successful restore so stale state is not
   replayed.
2. Inspect the retained restore snapshot before and after `nimble liveReload`
   when debugging reload behavior. It records active tag, focused window,
   per-tag focus, window geometry, maximized/fullscreen state, and focus
   history.
3. Use the behavior JSONL logs for cross-session live debugging. The dev
   default path is
   `${XDG_STATE_HOME:-$HOME/.local/state}/triad/behavior/triad-behavior-YYYY-MM-DD.jsonl`.
   These logs are outside the repo, roll daily, cap each day at 5 MiB, and keep
   seven days by default.
4. Relevant live-restore behavior events include `live_restore_loaded`,
   `live_restore_applied`, `live_restore_committed`, and
   `live_restore_snapshot_dumped`. Shell reload events include
   `shell_startup_decision`, `shell_config_reload_decision`, `shell_spawned`,
   `shell_released`, and `shell_stop_*`. Niri-compatible shell stream events include
   `niri_compat_ipc_server_starting`,
   `niri_compat_event_stream_subscribed`, and
   `niri_compat_event_stream_disconnected`. Pointer drag and resize events
   are `pointer_op_started` and `pointer_op_finished`; the finish event says
   whether the operation ended on button release, whether resize-end was sent,
   and the drop target. `layout_projection` events from a manage pass carry
   `manage_reason`, which names the message or effect that requested it.
   Prefer citing these JSON events when explaining a live reload, focus,
   pointer, or shell disappearance bug.
5. Behavior JSONL logs are off by default in normal sessions. Enable the
   development bundle with `triad --dev-mode` or `TRIAD_DEV_MODE=1`, or force
   only behavior logging with `TRIAD_BEHAVIOR_LOG=1`. `TRIAD_BEHAVIOR_LOG=0`
   overrides startup dev mode and keeps behavior logs off. In a running
   session, use `triad msg dev-mode on|off|toggle|status` to change or inspect
   the live diagnostics mode. To redirect or tune logs, use
   `TRIAD_BEHAVIOR_LOG_DIR`, `TRIAD_BEHAVIOR_LOG_MAX_BYTES`, and
   `TRIAD_BEHAVIOR_LOG_KEEP_DAYS`. Keep generated logs out of git.
6. If `nimble liveReload` reports that the running daemon does not expose a
   `perf-status` PID, first verify whether `triad msg perf-status` returns a
   valid `perf-status` reply outside the agent sandbox. A one-version-old
   hardened daemon may answer `perf-status` without `pid`; `tools/live_reload.sh`
   treats that as a bootstrap-compatible daemon only when the live process
   executable matches the installed `$TRIAD_LIVE_BIN_DIR/triad`.
