# ext-workspace-v1

Shells and bars show Triad workspaces through the standard `ext-workspace-v1`
protocol. River serves it. Triad, as River's window manager, describes its
workspaces with River's `river-workspace-v1` protocol and handles the requests
River passes back.

```
Triad workspace state
  -> river-workspace-v1 (Triad to River)
       -> ext-workspace-v1 (River to shells and bars)
```

The shell doesn't need to speak Triad IPC, and Triad doesn't need a private
adapter for each shell. Noctalia, Waybar's `ext/workspaces` module, and other
`ext-workspace-v1` clients connect to River's display as usual. Waybar's module
uses `"on-click": "activate"` for click-to-switch.

## Requirements

`river-workspace-v1` arrived in River 0.6 development builds at `dc654a4`.
Triad binds it when River advertises it. On older River builds, shells get no
workspace list; Niri-compatible IPC still works for shells that support it.

Earlier Triad releases shipped `triad-wayland-proxy` to fill this gap. Triad no
longer ships or starts it, and the session installer and `nimble liveReload`
remove an installed copy. A shell launched through the proxy keeps its old
`WAYLAND_DISPLAY` until it is relaunched, so restart it after updating.

## What shells see

- Each output is a workspace group. Clients can create a workspace in a group;
  Triad creates it empty and doesn't move focus to it.
- Configured workspaces, workspaces created through the protocol, occupied
  workspaces, and the workspaces shown on an output appear in the list.
- A workspace shown on its output is `active`. Coordinates follow Triad's
  workspace order.
- Every workspace can be activated. Workspaces with a tag can also be
  deactivated, which shows another workspace on the same output, and assigned
  to another output, which keeps focus on the current output and replaces the
  moved workspace there if it was shown. Empty, inactive dynamic workspaces can
  be removed.
- Triad applies all requests from one client commit in one batch, removals
  first, so a workspace created in the same commit can reuse a freed slot.

River sends the initial workspace list when a client binds the manager, but it
sends the `done` event only at the end of its next manage sequence or when the
client binds a `wl_output`.

## Testing

With River and Triad built, `tests/workspace_smoke/smoke.py` runs a headless
two-output River session with `triad supervise` and drives `ext-workspace-v1`
over the Wayland wire protocol:

```sh
python3 tests/workspace_smoke/smoke.py --river /path/to/river --triad ./triad
```

Add `--wlr-randr /path/to/wlr-randr` to exercise output removal and
`--wtype /path/to/wtype` to send a workspace shortcut through River.

## Shells and Bars

This table starts from the shell list in `README.md`. The last column records
what matters for an `ext-workspace-v1` integration.

| Shell or bar | Current README path | ext-workspace-v1 status | Triad note |
| :--- | :--- | :--- | :--- |
| [Noctalia v5](https://github.com/noctalia-dev/noctalia) | `ext-workspace-v1`. Upstream 5.6 also reads window metadata from the Niri socket. | Upstream 5.6 has an `ext-workspace-v1` backend. | Works through River's `ext-workspace-v1` with no extra setup. |
| [DankMaterialShell](https://github.com/AvengeMedia/DankMaterialShell) | Niri IPC; native IPC fork/PR pending | Documented for workspace integration | Good target for the standard workspace path. |
| [Waybar](https://github.com/Alexays/Waybar) | Niri IPC; native IPC fork/PR pending | Uses `ext/workspaces` | Verified with Waybar 0.15. |
| [Wayle](https://github.com/wayle-rs/wayle) | Niri IPC; native IPC fork/PR pending | Not confirmed in public docs | Track as a later shell target. Current public docs describe compositor-specific workspace modules. |
| [Ironbar](https://github.com/JakeStanger/ironbar) | Niri IPC; native IPC fork/PR pending | Not confirmed in current docs | Track as a later bar target. Prior discussion asked for the standard workspace protocol, but current support needs verification. |

## Triad Mapping

Triad tags map naturally to workspaces:

| Triad | ext-workspace-v1 |
| :--- | :--- |
| configured workspace slot | optional workspace `id` |
| tag name or slot label | workspace `name` |
| workspace shown on its output | `active` state |
| pruned workspace | `removed` event |
| focus workspace command | client `activate` request |

Triad IPC also handles layout control, diagnostics, and scripting.

## References

- `README.md`, Shell Support table
- <https://wayland.app/protocols/ext-workspace-v1>
- <https://codeberg.org/river/river/issues/1402#issuecomment-11282755>
- <https://codeberg.org/river/river/issues/1402#issuecomment-15930749>
- <https://github.com/Alexays/Waybar/wiki/Module:-Workspaces>
- <https://pkg.go.dev/github.com/AvengeMedia/DankMaterialShell/core>
- <https://isaacfreund.com/docs/wayland/river-window-management-v1/>
