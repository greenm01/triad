# River limits

Triad runs as a River window manager client, so it can only do what River's
protocols allow. This page records the gaps Triad has hit, what Triad does about
each one, and what it costs. Triad works around River gaps itself and does not
depend on a patched River.

Checked against River 0.6.0-dev (`63c1bc4`).

## Pointer position arrives only in manage sequences

River sends `river_seat_v1.pointer_position` only inside a manage sequence. The
protocol also says that pointer motion alone must not start one. In practice
River starts a manage sequence when the window under the pointer changes, so
Triad sees no positions while the pointer moves within one window or over the
empty desktop.

Features that need live pointer motion work around this by sampling. Triad sends
`manage_dirty`, River starts an empty manage sequence and reports the position,
and Triad skips the manage and render work because nothing changed.

| Feature | Sampling |
| :--- | :--- |
| `cursor { shake-to-find }` | Every 250 ms while the pointer is still, every 33 ms for one second after it moves, and until an enlarged cursor shrinks back |
| `cursor { hide-when-typing; hide-after-inactive-ms }` | Every 100 ms while the cursor is hidden, so motion shows it again |

Each sample is a manage and render round trip in River. With `shake-to-find`
enabled on an idle desktop, measured CPU rose by about 0.4% of one core in
River and 0.2% in Triad. Moving the mouse costs more while fast sampling runs.
A shake can take up to a quarter second longer to register than it would with
a live motion stream.

## Shake-to-find resizes only River's cursors

Triad enlarges the cursor with `river_seat_v1.set_xcursor_theme`. River applies
the new size immediately to cursors it draws: its own cursor and the standard
shapes that clients request through `wp_cursor_shape_v1`. Clients that attach
their own cursor surface keep their cursor size, so shaking over those windows
does not enlarge the cursor.

## No ext-workspace-v1 in some River builds

Shells and bars use `ext-workspace-v1` for workspace buttons. River builds that
lack it get the protocol from Triad's optional
[`triad-wayland-proxy`](ext-workspace-v1.md), which forwards other traffic to
River. The proxy's peer credentials identify the proxy rather than the shell,
which can affect PID-based window rules.

## No native output mirroring

River has no output cloning and no public protocol for requesting it. Triad
reserves the `mirror` output rule and will wire it up once River supports it.
See [the todo entry](todo.md#native-output-mirroring) for the requirements.
