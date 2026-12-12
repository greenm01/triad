+++
title = "Key Bindings"
weight = 45
+++

# Key Bindings

Triad supports four binding types: keyboard, pointer buttons, scroll wheel, and
touchpad gestures. All live in the `bindings` block and reload on save.

## Keyboard Bindings

```kdl
bindings {
  bind "Super+Return"  "spawn kitty"
  bind "Super+Space"   "spawn fuzzel"
  bind "Super+q"       "close-window"
  bind "Super+o"       "toggle-overview"
  bind "Super+n"       "switch-layout"
  bind "Super+Shift+b" "minimize"
  bind "Super+Alt+b"   "restore-minimized"
  bind "Super+h"       "focus-left"
  bind "Super+l"       "focus-right"
  bind "Super+j"       "focus-down"
  bind "Super+k"       "focus-up"
  bind "Super+Alt+h"   "move-column-left"
  bind "Super+Alt+l"   "move-column-right"
  bind "Super+1"       "focus-workspace 1"
  bind "Super+Ctrl+1"  "move-to-workspace 1"
}
```

Your binds replace the defaults; they don't add to them. Once your config has
one `bind`, it has only the binds you write, plus `Super+?` for the hotkey
overlay unless you bind that command yourself. Start from the `bindings` block
in `config.default.kdl` to keep the defaults you want.

Modifiers are `Super` (or `Logo`, `Mod4`), `Ctrl`, `Alt` (or `Mod1`), `Shift`,
`Mod3` and `Mod5`. Combine them with `+`. Any other name, such as `Win` or
`Cmd`, is an error.

Keys take any XKB keysym name: `F1`, `KP_Enter`, `XF86AudioPlay` and so on.
Use `xkbcli interactive-wayland` or `wev` to find the name of any key.

The default config binds `Super+Shift+b` to minimize the focused window and
`Super+Alt+b` to restore the most recently minimized window.

### Keyboard Layouts

Bindings work under every keyboard layout. If you use `us,ru` and switch to
Russian, `Super+q` still fires: when the active layout can't type a binding's
key, Triad falls back to the first layout that can. A binding on a key the
active layout does type, such as `Super+й`, takes precedence.

To tie a binding to one layout, give it that layout's index:

```kdl
bindings {
  bind "Super+q" "close-window" layout=0
}
```

## Key Sequences

Separate chords with commas to bind a sequence. Press `Super+i`, let go, then
press `w`:

```kdl
bindings {
  bind "Super+i,s" "screenshot --clipboard-only"
  bind "Super+i,Shift+s" "screenshot"
  bind "Super+i,w" "screenshot-window --clipboard-only"
  bind "Super+i,Shift+w" "screenshot-window"
}
```

After the first chord, a panel lists the keys that can follow. Any other key,
Escape included, cancels the sequence and goes nowhere; so does waiting two
seconds. You may keep the first chord's modifiers held: `Super+i` then
`Super+w` fires the `w` bind, unless `"Super+i,Super+w"` is bound itself.
Sequences may run longer than two chords.

A comma separates chords only after a key, so `"Super+,"` still binds the
comma key, and `"Super+,,w"` means `Super+,` then `w`.

A chord can't both run a command and start a sequence. The defaults bind
`Super+s`, so `"Super+s,w"` is an error until you rebind or remove `Super+s`;
`triad validate-config` names both lines.

To change the timeout or hide the panel:

```kdl
key-sequence {
  timeout-ms 2000  // 0 waits until a key is pressed
  hint #true
}
```

## Pointer Bindings

Bind mouse buttons with `pointer-bind`:

```kdl
bindings {
  pointer-bind "Super+left"   "move"
  pointer-bind "Super+right"  "resize"
  pointer-bind "Super+middle" "toggle-maximized"
}
```

Button names: `left`, `right`, `middle`, `side`, `extra`, `forward`, `back`,
`task`.

## Scroll Wheel Bindings

Bind scroll axes with `axis-bind`:

```kdl
bindings {
  axis-bind "Super+wheel-up"    "focus-left"
  axis-bind "Super+wheel-down"  "focus-right"
}
```

## Gesture Bindings

Bind custom touchpad swipe gestures with `gesture-bind`:

```kdl
bindings {
  gesture-bind "Super+swipe-left"   "focus-tag-left"  fingers=3
  gesture-bind "Super+swipe-right"  "focus-tag-right" fingers=3
  gesture-bind "Super+swipe-up"     "toggle-overview" fingers=4
}
```

Gesture names are `swipe-left`, `swipe-right`, `swipe-up`, or `swipe-down`.
Set `fingers=3` or `fingers=4`.

## Layout-Scoped Bindings

Bind a key differently depending on the active layout. The layout-specific
binding takes precedence when that layout is active:

```kdl
bindings {
  bind "Super+Alt+h" "move-column-left"

  layout "i3" {
    bind "Super+Alt+h" "split-tree-split-horizontal"
    bind "Super+Alt+v" "split-tree-split-vertical"
    bind "Super+e"     "split-tree-layout-toggle-split"
    bind "Super+s"     "split-tree-layout-stacking"
    bind "Super+w"     "split-tree-layout-tabbed"
  }
}
```

## Spawning Programs

Use the same command text you would pass to `triad msg`:

```kdl
bindings {
  bind "Super+Space"  "spawn fuzzel"
  bind "Super+Print"  "screenshot --clipboard-only"
}
```

For the full list of commands you can bind, see
[IPC & Commands](@/usage/ipc-commands.md).

---

## Switch Events

Trigger commands based on hardware switch state changes, such as closing a laptop lid or toggling tablet mode.

| Event | Description |
|---|---|
| `lid-close` | Triggered when the laptop lid is closed. |
| `lid-open` | Triggered when the laptop lid is opened. |
| `tablet-mode-on` | Triggered when entering tablet mode. |
| `tablet-mode-off` | Triggered when leaving tablet mode. |

**Example:**

```kdl
switch-events {
  lid-close "lock-session"
  tablet-mode-on "spawn onboard"
}
```
