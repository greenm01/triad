# Configuring Triad

Triad uses the KDL format. Edit your configuration at `~/.config/triad/config.kdl`. We provide a default configuration on the first start.

Examples live in `examples/config/`.

## Basics

### Command Line Overrides
Use the `--config` (or `-c`) flag to test a configuration:

```sh
triad -c /path/to/my-config.kdl
```

### Validation
Check your config without launching the daemon:

```sh
triad validate-config
```

It lists every problem with its file, line and column, and suggests a fix
where it can:

```
~/.config/triad/config.kdl:42:5: bindings.bind[12] "Super+Enterr": unknown key "Enterr"; did you mean "Enter"?
```

Validation checks what each bind means, not just its shape: unknown keys,
modifiers, commands, command arguments, modes and layout scopes are errors, and
so is a key bound twice. A `layout "name" { }` scope must name a built-in
layout or a Janet layout declared with `janet { layout "name" }`. It also catches malformed includes, unknown blocks, invalid
regexes and script errors.

### Hot Reloading
Triad watches your config, and every file it includes, and reloads when you
save. A config with any error is never half-applied:

- **On reload**, Triad keeps running the config it has.
- **At login**, Triad runs the last config that loaded cleanly, kept in
  `$XDG_STATE_HOME/triad/last-good-config.kdl`. With no such copy it runs its
  built-in defaults.
- **`triad-reload`** (Ctrl+Alt+r) refuses to restart while the config is
  broken.

Each case shows a red banner at the top of the screen naming the problems. It
stays until a good config loads; `dismiss-config-error` hides it sooner.

### Config Notifications
Run a command when a reload succeeds, fails or is rolled back:

```kdl
config-notification {
    reload-failed "sh" "-c" "notify-send 'Triad config' \"$TRIAD_CONFIG_ERROR\""
}
```

The command gets `TRIAD_CONFIG_EVENT` (`reload-succeeded`, `reload-failed` or
`reload-rolled-back`) and `TRIAD_CONFIG_ERROR`, the problems found. A broken
config at login fires `reload-failed`.

### Modular Configuration
Split your configuration into multiple files:

```kdl
include "bindings.kdl"
include optional=#true "~/.config/triad/local.kdl"
```

## Naming
We prefer clear, descriptive names:
*   **Descriptive:** `centering-policy` instead of `cfc`.
*   **Verbose:** `split-ratio` instead of `mfact`.
*   **Positive:** `open-floating` instead of `isfloating`.
*   **Action-oriented:** Verbs for commands (`maximize-column`, `move-window-left`).

## Environment & Startup

### Environment Variables
Set variables for processes Triad starts in the `environment` block.

| Variable Name | Value | Description |
| :--- | :--- | :--- |
| `NAME` | `"Value"` | Sets a value. |
| `NAME` | `#null` | Removes a variable. |

### Startup Commands
Run commands at startup with `spawn-at-startup`.

```kdl
spawn-at-startup "waybar"
spawn-at-startup "nm-applet" "--indicator"
```

Run commands when River reports screencopy capture sessions starting or
stopping:

```kdl
capture-session {
  started "notify-send" "Triad" "Screen sharing started"
  stopped "notify-send" "Triad" "Screen sharing stopped"
}
```

Triad passes `TRIAD_CAPTURE_EVENT`, `TRIAD_CAPTURE_ACTIVE`,
`TRIAD_CAPTURE_WINDOW_TOTAL`, `TRIAD_CAPTURE_OUTPUT_TOTAL`,
`TRIAD_CAPTURE_TOTAL`, and `TRIAD_CAPTURE_JSON` to these commands.
`triad-capture-hook` is a ready-to-use hook helper installed by
`tools/install_live_session.sh`; from a repo checkout, run
`sh tools/triad-capture-hook.sh`.

```kdl
capture-session {
  started "triad-capture-hook"
  stopped "triad-capture-hook"
}
```

### Shell & Bar Profiles
Manage shells and status bars in the `shells` block. Triad sets `$TRIAD_SOCKET` for every profile. Use `niri-compat #true` if a shell needs the Niri IPC facade and `$NIRI_SOCKET`.

For standard Wayland workspace buttons, use stock Noctalia 5.6 or Waybar's
`ext/workspaces` module. They need a River build with
[`river-workspace-v1`](ext-workspace-v1.md).

**Example Profile:**
```kdl
shells {
  enabled #true
  active "waybar"
  profile "waybar" {
    launch "waybar"
    stop "pkill" "-x" "waybar"
  }
}
```

## Layout & Workspaces

### Theme
Use `theme.accent-color` when you want one active chrome color across Triad:

```kdl
theme {
  accent-color "#7fc8ff"
}
```

The accent color fills active border, active frame-tab, active tab-line, layout
toast ring, and recent-window highlight colors when those fields are not set
directly. Specific color fields still win.

### The Layout Block
Control window geometry.

| Setting | Format | Description |
| :--- | :--- | :--- |
| `gaps` | `Pixels` | Gaps around windows. |
| `centering-policy` | `"never"`, `"always"`, `"on-overflow"` | When scroller centering moves the viewport. |
| `centering-target` | `"focused-panel"`, `"fit-group"` | What scroller centering places in the middle. `"fit-group"` centers the maximal run of whole panels that fits without clipping and advances that run one panel at a time as focus moves. |
| `center-focused-column` | Compatibility alias | Niri-compatible alias for `centering-policy`; use that instead. |
| `scroller-focus-center` | `Bool` | Mango-compatible. `#true` acts as `centering-policy "always"`; `#false` leaves the policy alone. Use `centering-policy` instead. |
| `scroller-prefer-center` | `Bool` | Mango-compatible. `#true` acts as `centering-policy "on-overflow"`; `#false` leaves the policy alone. Use `centering-policy` instead. |
| `border` | `Block` | Global `width`, `active-color`, and `inactive-color`. |
| `smart-gaps` | `Bool` | Remove gaps when only one window is visible. |
| `arrow-crosses-outputs` | `Bool` | At the last window in a direction, `focus-left/right/up/down` go on to the monitor on that side. Off by default. Does not apply in the overview. |
| `layout-cycle` | `List` | Layout IDs to rotate through. |

### Workspaces
Workspaces are virtual rooms. You can name them, pin them to monitors, and set default layouts.

| Setting | Format | Description |
| :--- | :--- | :--- |
| `default-count` | `Int` | Minimum number of workspaces to keep open. |
| `default-layout` | `String` | Default layout ID or Janet layout name. |

**Example Rules:**
```kdl
workspaces {
  default-count 5
  default-layout "scroller"
}

workspace-rules {
  workspace 1 name="term"
  workspace 2 name="web" default-layout="deck"
}
```

### Output Rules
Configure monitors in the `output` section:

```kdl
output {
  layout {
    row "DP-1" "HDMI-A-1"
  }

  monitor "DP-1" {
    scale 1.5
    workspaces 1 2 3
  }

  monitor "HDMI-A-1" {
    mode "preferred"
    position "auto-right"
  }
}
```

#### Output mirroring limitation

Native output mirroring is blocked by stock River. River currently exposes each
physical display as a separate logical output and advertises no public protocol
request that lets Triad clone one logical desktop onto another display. The
`mirror "SOURCE"` output field is reserved for a future native implementation;
do not rely on it as a supported monitor configuration on River today.

Triad's existing screencopy presentation prototype is not native mirroring. The
target remains an independent desktop, pointer coordinates are not shared, and
River composes cursor, layer-shell, and session-lock content independently for
the two outputs. Any prototype behavior is unsupported and must not be used as
evidence that River or Triad provides output cloning.

The [native mirroring roadmap](todo.md#native-output-mirroring) records the
required River semantics, upstream issue findings, and the public protocol path
Triad can implement once an unmodified River release advertises it. Triad will
not maintain a River fork or require users to install a private River build.

## Window Rules
Window rules define behavior based on identity or state.

### Matching
Every rule begins with a `match` or `exclude` block. 

| Matcher | Type | Description |
| :--- | :--- | :--- |
| `app-id` | `Regex` | Match application ID. |
| `title` | `Regex` | Match window title. |

### Behavior

| Property | Values | Description |
| :--- | :--- | :--- |
| `open-floating` | `Bool` | Force window to open floating. |
| `open-fullscreen` | `Bool` | Force fullscreen mode. |
| `default-workspace` | `Int` | Send window to a specific workspace. |
| `idle-inhibit` | `"none"`, `"focused"`, `"visible"` | Prevent screen idle/sleep. |

**Example Rules:**
```kdl
window-rule {
  match app-id="^org\.keepassxc\.KeePassXC$"
  open-floating #true
  center-floating #true
}
```

## Input
Configure keyboards and mice in the `input` block.

```kdl
input {
  keyboard {
    repeat-rate 40
    repeat-delay 300
  }

  touchpad {
    tap #true
    natural-scroll #true
  }
}
```

### Cursor visibility

Set `cursor { hide-when-typing #true }` to hide Triad's cursor while typing.
With River window-management protocol v7, a physical non-modifier key hides the
cursor for that seat. With v4 through v6, Triad shortcuts trigger hiding. River
displays Triad's cursor when no application owns pointer focus. Pointer motion
restores it. `hide-after-inactive-ms` also hides the cursor after the configured
period of inactivity.

### Shake to find

Set `cursor { shake-to-find #true }` to enlarge the cursor briefly when you
shake the mouse back and forth. The cursor doubles in size, with a minimum
increase of 24 pixels, and shrinks back shortly after the shaking stops.

River reports the pointer position only when Triad asks for it, so Triad samples
the position while this option is on. This adds a small idle CPU cost, and
windows that draw their own cursor keep its normal size. See
[River limits](river-limits.md#pointer-position-arrives-only-in-manage-sequences).

## Bindings
Triad supports keyboard, pointer, wheel, and gesture bindings.

Your binds replace the defaults; they don't add to them. Once your config has
one `bind`, it has only the binds you write, plus `Super+?` for the hotkey
overlay unless you bind that command yourself. Start from the `bindings` block
in `config.default.kdl` to keep the defaults you want.

```kdl
bindings {
  bind "Super+Return" "spawn kitty"
  bind "Super+q" "close-window"

  pointer-bind "Super+left" "move"
  pointer-bind "Super+right" "resize"
}
```

Keys take any xkb keysym name, with or without modifiers: `F1`, `KP_Enter`,
`XF86AudioPlay`, `XF86MonBrightnessUp` and so on. Modifiers are `Super` (or
`Logo`, `Mod4`), `Ctrl`, `Alt` (or `Mod1`), `Shift`, `Mod3` and `Mod5`; any
other name, such as `Win` or `Cmd`, is an error.

Bindings work under every keyboard layout. If you use `us,ru` and switch to
Russian, `Super+q` still fires: when the active layout can't type a binding's
key, Triad falls back to the first layout that can. A binding on a key the
active layout does type, such as `Super+й`, takes precedence. To tie a binding
to one layout, give it that layout's index: `bind "Super+q" "close-window"
layout=0`.

### Key Sequences

Separate chords with commas to bind a sequence. Press `Super+o`, let go,
then press `w`:

```kdl
bindings {
  bind "Super+o,s" "screenshot --clipboard-only"
  bind "Super+o,Shift+s" "screenshot"
  bind "Super+o,w" "screenshot-window --clipboard-only"
  bind "Super+o,Shift+w" "screenshot-window"
}
```

After the first chord, a panel lists the keys that can follow. Any other key,
Escape included, cancels the sequence and goes nowhere; so does waiting two
seconds. You may keep the first chord's modifiers held: `Super+o` then
`Super+w` fires the `w` bind, unless `"Super+o,Super+w"` is bound itself.
Sequences may run longer than two chords.

A comma separates chords only after a key, so `"Super+,"` still binds the
comma key and `"Super+,,w"` means `Super+,` then `w`.

A chord can't both run a command and start a sequence. The defaults bind
`Super+s`, so `"Super+s,w"` is an error until you rebind or remove `Super+s`;
validation names both lines.

`mode` and layout scopes apply to the whole sequence and `on-release` to its
last chord. To change the timeout or hide the panel:

```kdl
key-sequence {
  timeout-ms 2000  // 0 waits until a key is pressed
  hint #true
}
```

`triad msg dispatch-binding key "Super+o,w"` runs a sequence's command;
`"Super+o"` alone starts it.

### Pointer Bindings

Pointer move/resize works for floating windows and for tiled windows in Triad's
built-in/native layouts. Tiled scroller windows can be dragged between columns
or into another column stack using the nearest insertion gap, including visible
scroller workspaces on other outputs. Native layouts support tiled drag targets
and split-ratio resize from window edges.

In the bundled master-stack layouts (`tile`, `right-tile`, `center-tile`,
`vertical-tile`, the decks), dragging a window edge resizes exactly as
`resize-width` and `resize-height` do: an edge on the master split moves the
master ratio, and an edge shared with a neighbour in the same master or stack
group changes that window's share of the group.

The move and resize pointer bindings also carry the expected gesture behavior:
right-click while moving toggles whether the dragged window will drop as tiled or
floating, and double-clicking a tiled resize edge triggers the resize-edge
gesture. In scroller layouts, left/right resize-edge double-click toggles a
full-width column and top/bottom double-click resets the window height; vertical
scroller transposes those directions. Binding the same pointer chord to another
command overrides that gesture.

## Native Features

### Recent Windows
A Most Recently Used (MRU) switcher with previews.

```kdl
recent-windows {
  enabled #true
  debounce-ms 500
  open-delay-ms 150
}
```

### Hotkey Overlay
A visual guide to your keybindings. Use `hotkey-overlay` to configure it.

### Screenshot
Configure native screenshot behavior and external tools.

```kdl
screenshot {
  directory "~/Pictures/Screenshots"
  capture-command "grim"
  region-selector-command "slurp"
}
```

## Integration

### Shell Compatibility
Triad provides a compatibility layer for shells that use the Niri workspace schema. Set `niri-compat #true` in your shell profile to enable it.

### Janet Scripting
Embed Janet for automation. 

```kdl
janet {
  enabled #true
  automation-dir "~/.config/triad/automation"
  layout-dir "~/.config/triad/layouts"
}
```
