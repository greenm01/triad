# Contributing

Triad is still young, but it is not a dumping ground. Keep patches small. Make the change easy to review. If a change touches policy, layout, IPC, or startup, say what behavior changed and why.

Prefer boring fixes over clever ones. Triad sits between the compositor and the user's session; a cute abstraction is not worth a broken desktop.

## Before a Patch

Run the checks that match the work:

```bash
nimble test
nimble build
nimble verify
```

`verify` is the slow pass. Use it before sending anything broad. For live-session work, use `nimble liveReload` from inside Triad so the doctor checks run before the binaries are swapped.

Run Nim tests and builds one at a time. `nimble test*`, `nimble build*`, `nimble liveReload`, and direct `nim c` share `tests/nimcache` and other build outputs; run two at once and they link against each other's stale artifacts.

Before every commit, format and check:

```bash
nph <touched .nim, .nims, and .nimble files>
nim check --hints:off --nimcache:tests/nimcache src/triad.nim
```

`nph --check` reports formatting problems without writing. A patch that fails it will be sent back.

## Code

Write Nim that can be read under pressure. Keep state changes explicit. Keep protocol boundaries plain. Avoid helper layers that only rename the thing underneath them.

Read [`docs/triad-style-guide.md`](docs/triad-style-guide.md) and [`docs/dod-architecture.md`](docs/dod-architecture.md) first. They are short, and they are binding. In brief:

- Keep data apart from logic. Types hold data; `src/state` and `src/entities` change it; systems go through the `src/state/engine.nim` facade.
- Do not repeat logic. Put a shared pattern in one place.
- Keep files small and split them by domain when they grow.
- Touch only what the change needs. No speculative features, abstractions, or options.

When fixing a bug, add a focused test unless the bug only appears in a live River session. If it does, document the manual check in the commit or PR.

## Config and Commands

A change to a config option or a command is also a docs change. Follow [`docs/configuration.md`](docs/configuration.md), and update it and [`docs/comp/config-command-matrix.md`](docs/comp/config-command-matrix.md) in the same patch.

## Dependencies

Do not use stdlib modules that `dlopen` a system library at runtime. `std/re` and `std/nre` need PCRE1, which current distros no longer ship; use `regex`. `ldd` cannot see these loads, so `tools/check_deps.sh` checks the embedded library names during `nimble verify`.

Give libraries we own, such as nimkdl, a `>=` lower bound, never an `==` pin. Exact versions belong only in `nix/triad-nim-lock.json`, and every new `requires` needs a matching entry there.

## Docs

Docs should tell the truth without ceremony. Use active verbs. Cut filler. If a feature is unfinished, say so. If a trade-off is ugly, name it.

Put user-facing docs in `docs/`. Keep filenames lowercase with hyphens. The root README should stay short enough for a first-time reader.

## Commits

Use direct commit messages:

```text
Fix focus restore after tag switch
Document monitor matching rules
Add IPC snapshot test
```

No slogans. No process notes. The commit should describe the tree after the change.

## AI Agents

Agent-written patches are welcome and held to the same rules. [`AGENTS.md`](AGENTS.md) adds what an agent needs beyond this file. You answer for what your agent sends: read the diff and run the checks yourself.
