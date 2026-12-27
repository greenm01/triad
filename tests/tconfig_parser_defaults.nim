import std/sets
import tconfig_support
import kdl
import ../src/config/keysyms
import ../src/core/layout_selection_codec
import ../src/core/native_layout_codec
import ../src/systems/binding_profiles

suite "KDL Configuration Parser: parser defaults":
  test "Parser reads layout, workspace, binding, and command settings":
    let path = getCurrentDir() / "test_config_dod.kdl"
    writeFile(
      path,
      """
theme {
  accent-color "#778899"
}
layout {
  gaps 32
  centering-policy "always"
  centering-target "fit-group"
  default-column-width { proportion 0.7 }
  default-window-width { proportion 0.8 }
  default-window-height { proportion 0.9 }
  master {
    count 2
    split-ratio 0.6
  }
  spiral {
    ratio 0.7
    main-pane-ratio 0.4
    main-pane "top"
    clockwise #false
  }
  border {
    width 3
    active-color "#112233"
    inactive-color "#445566"
  }
  frame-tabs {
    active-color "#010203"
    active-unfocused-color "#040506"
    inactive-color "#07080980"
    active-line-color "#0a0b0c"
    active-unfocused-line-color "#0d0e0f"
    empty-background-color "#11121340"
  }
  scroller-focus-center #true
  scroller-prefer-center #true
  scroller-proportion-presets 1.2 0.25 0.5 0.5
  enable-animations #false
  animation-speed 0.4
  animation-snap-threshold 2.5
  frame-rate 144
  smart-gaps #true
  arrow-crosses-outputs #true
  layout-cycle "scroller" "deck" "vertical-grid"
}
workspaces {
  default-count 4
  default-layout "scroller"
}
output "HDMI-A-1" {
  focus-at-startup
  workspaces 2 4 -1 2
  mode 2560 1440 119.998
  scale 1.25
  position 10 20
  transform "flipped-90"
  adaptive-sync #true
}
output "DP-1" {
  workspaces "invalid"
  mode 1920 1080 120
  enabled #false
}
workspace-rules {
  workspace 1 name="term"
  workspace 2 name="web" default-layout="grid" open-on-output="HDMI-A-1"
}
window-rule {
  match app-id="qemu"
  default-workspace 3
  open-on-output "HDMI-A-1"
  open-named-scratchpad "files"
  default-column-width { proportion 0.65 }
  default-window-width { proportion 0.75 }
  default-window-height { proportion 0.85 }
  min-width 640
  min-height 400
  max-width 1920
  max-height 1200
  open-floating #true
  open-focused #false
  open-fullscreen #false
  open-maximized #true
  open-maximized-to-edges #false
  open-on-all-workspaces #true
  open-overlay #true
  open-unmanaged-global #true
  respect-size-hints #false
  center-floating #true
  parented-role "tool"
  presentation-mode "async"
  border {
    width 5
    active-color "#abcdef"
    inactive-color "#12345680"
  }
  focus-ring {
    width 7
    active-color "#fedcba"
  }
  clip-to-geometry #true
  default-floating-position x=32 y=48 relative-to="bottom-left"
  dialog-viewport-jump #true
  floating {
    x-ratio 0.02
    y-ratio 0.08
    width 880
    height 640
  }
}
spawn-at-startup "notify-send" "triad"
environment {
  GTK_THEME "Adwaita:dark"
  TRIAD_EMPTY ""
  SSH_AUTH_SOCK #null
  GTK_THEME "Breeze"
  BAD-NAME "ignored"
}
shells {
  enabled #true
  active "noctalia"
  cycle "noctalia" "waybar"
  watchdog {
    enabled #true
    fallback "waybar"
    exclusive-focus-timeout-ms 12000
  }
  profile "noctalia" {
    launch "qs" "-c" "noctalia"
    stop "qs" "kill" "-c" "noctalia" "--any-display"
    niri-compat #true
  }
  profile "waybar" {
    launch "waybar"
    stop "pkill" "-x" "waybar"
    niri-compat #true
  }
}
janet {
  enabled #true
  automation-dir "~/triad-automation"
  layout-dir "~/triad-layouts"
  fuel-limit 1000000
}
terminal { command "kitty" }
screenshot {
  directory "~/shots"
  filename-prefix "triad-test"
  capture-command "grim -t png"
  region-selector-command "slurp -d"
  clipboard-command "wl-copy --type image/png"
  show-pointer #true
}
input {
  keyboard {
    repeat-rate 40
    repeat-delay 300
    numlock
    capslock #false
    xkb {
      rules "evdev"
      model "pc105"
      layout "us,us"
      variant ",dvorak"
      options "grp:alt_shift_toggle,ctrl:nocaps"
    }
  }
  mouse {
    natural-scroll
    accel-profile "flat"
    accel-speed -0.25
    scroll-method "on-button-down"
    scroll-button 274
    scroll-button-lock
    left-handed #false
    middle-emulation
    scroll-factor 1.5
  }
  touchpad {
    tap
    tap-button-map "left-middle-right"
    drag #false
    drag-lock
    dwt
    dwtp #false
    natural-scroll
    click-method "clickfinger"
    accel-profile "adaptive"
    accel-speed 0.2
    scroll-method "two-finger"
    disabled-on-external-mouse
  }
  trackpoint {
    off #false
    scroll-method "on-button-down"
    middle-emulation
  }
  trackball {
    accel-profile "none"
    scroll-factor 0.75
  }
}
screen-lock { command "swaylock" }
window-menu-command "bemenu"
scratchpad {
  width-ratio 0.7
  height-ratio 0.6
}
overview {
  outer-gap 80
  inner-gap-multiplier 1.75
  zoom 0.25
  tab-mode
  scroller-indicators
  hot-corners {
    size 12
    top-left
    top-right #false
    bottom-right
  }
}
recent-windows {
  debounce-ms 500
  open-delay-ms 90
  highlight {
    active-color "#101112"
    urgent-color "#202122"
    padding 18
    corner-radius 4
  }
  previews {
    max-height 360
    max-scale 0.4
  }
  binds {
    bind "Alt+Tab" "recent-window-next --scope workspace"
  }
}
cursor {
  theme "Bibata"
  size 32
  shake-to-find
  hide-when-typing
  hide-after-inactive-ms 1250
}
presentation-mode "async"
allow-exit-session #true
protocol-surfaces {
  enabled #true
  visible-debug #true
}
hotkey-overlay {
  skip-at-startup
  hide-not-bound
  position "center"
  columns 4
}
layout-switch-toast {
  enabled #true
  timeout-ms 1200
  ring-color "#00ff00"
}
config-notification {
  reload-succeeded "notify-send" "Triad" "Config reloaded"
  reload-failed "notify-send Triad failed"
  reload-rolled-back "notify-send" "Triad" "Config rolled back"
  unknown-notification "notify-send" "ignored"
}
capture-session {
  started "notify-send" "Triad" "Screen sharing started"
  stopped "notify-send" "Triad" "Screen sharing stopped"
}
bindings {
  mirror-hjkl-arrows #true
  bind "Super+Return" "spawn-terminal"
  bind "SUPER+CTRL+c" "center-tile" allow-inhibiting=#false
  bind "Super+/" "toggle-hotkey-overlay" hotkey-overlay-title="Show Important Hotkeys"
  bind "Super+Shift+?" "focus-last" hotkey-overlay-title=#null
  bind "NONE+F12" "focus-last"
  bind "Super+Escape" "lock-session" on-release=#true
  bind "Ctrl+Alt+l" "lock-session" while-locked=#true
  pointer-bind "Super+left" "move"
  pointer-bind "Super+middle" "toggle-maximized"
  pointer-bind "right" "close-window" mode="overview"
  pointer-bind "Super+btn_back" "focus-last"
  axis-bind "Super+wheel-up" "focus-column-left"
  axis-bind "Super+wheel-down" "focus-column-right" mode="overview" allow-inhibiting=#false
  axis-bind "Super+up" "focus-up"
  gesture-bind "Super+swipe-left" "focus-left" fingers=3
  gesture-bind "Super+swipe-up" "toggle-overview" fingers=4 mode="normal" allow-inhibiting=#false
  gesture-bind "Super+pinch-in" "focus-up" fingers=3
  gesture-bind "Super+swipe-down" "focus-down" fingers=2
}
switch-events {
  lid-open "spawn notify-send open"
  lid-open "spawn notify-send opened"
  lid-close "lock-session"
  tablet-mode-on "spawn onboard"
  unknown-switch "spawn ignored"
}
""",
    )
    let config = loadConfig(path)
    removeFile(path)

    check config.theme.accentColorSet
    check config.theme.accentColor == 0x778899ff'u32
    check config.layout.gaps == 32
    check config.mirrorHjklArrows
    check config.layout.borderWidth == 3
    check config.layout.focusedBorderColor == 0x112233ff'u32
    check config.layout.frameTabs.activeColor == 0x010203ff'u32
    check config.layout.frameTabs.activeUnfocusedColor == 0x040506ff'u32
    check config.layout.frameTabs.inactiveColor == 0x07080980'u32
    check config.layout.frameTabs.activeLineColor == 0x0a0b0cff'u32
    check config.layout.frameTabs.activeUnfocusedLineColor == 0x0d0e0fff'u32
    check config.layout.frameTabs.emptyBackgroundColor == 0x11121340'u32
    check config.layout.centeringPolicy == "always"
    check config.layout.centeringTarget == "fit-group"
    check config.layout.scrollerProportionPresets ==
      @[1.0'f32, 0.25'f32, 0.5'f32, 0.5'f32]
    check config.layout.animationSnapThreshold == 2.5'f32
    check config.layout.frameRate == 144
    check config.layout.arrowCrossesOutputs
    check config.layout.spiral.ratio == 0.7'f32
    check config.layout.spiral.mainPaneRatioSet
    check config.layout.spiral.mainPaneRatio == 0.4'f32
    check config.layout.spiral.mainPane == "top"
    check config.layout.spiral.clockwiseSet
    check not config.layout.spiral.clockwise
    check config.layout.layoutCycle ==
      @[LayoutMode.Scroller, LayoutMode.Scroller, LayoutMode.Scroller]
    check config.layout.layoutSelections[1].kind == LayoutSelectionKind.Custom
    check config.layout.layoutSelections[1].customId.layoutIdString() == "deck"
    check config.layout.layoutSelections[2].kind == LayoutSelectionKind.Custom
    check config.layout.layoutSelections[2].customId.layoutIdString() == "vertical-grid"
    check config.workspaces.defaultCount == 4
    check config.workspaces.defaultLayout == LayoutMode.Scroller
    check config.outputRules.len == 2
    check config.outputRules[0].target == "HDMI-A-1"
    check config.outputRules[0].focusAtStartup
    check config.outputRules[0].workspaceSlots == @[2'u32, 4'u32]
    check config.outputRules[0].modeSet
    check config.outputRules[0].modeWidth == 2560
    check config.outputRules[0].modeHeight == 1440
    check config.outputRules[0].modeRefresh == 119998
    check config.outputRules[0].scaleSet
    check config.outputRules[0].scale == 1.25'f32
    check config.outputRules[0].positionSet
    check config.outputRules[0].positionX == 10
    check config.outputRules[0].positionY == 20
    check config.outputRules[0].transformSet
    check config.outputRules[0].transform ==
      OutputConfigTransform.OutputTransformFlipped90
    check config.outputRules[0].adaptiveSyncSet
    check config.outputRules[0].adaptiveSync
    check config.outputRules[1].target == "DP-1"
    check config.outputRules[1].workspaceSlots.len == 0
    check config.outputRules[1].modeSet
    check config.outputRules[1].modeWidth == 1920
    check config.outputRules[1].modeHeight == 1080
    check config.outputRules[1].modeRefresh == 120000
    check config.tagRules.len == 2
    check config.tagRules[0].tagId == 1
    check config.tagRules[0].name == "term"
    check not config.tagRules[0].defaultLayoutSet
    check config.tagRules[1].tagId == 2
    check config.tagRules[1].defaultLayoutSet
    check config.tagRules[1].defaultLayout == LayoutMode.Scroller
    check config.tagRules[1].defaultLayoutSelection.kind == LayoutSelectionKind.Custom
    check config.tagRules[1].defaultLayoutSelection.customId.layoutIdString() == "grid"
    check config.tagRules[1].openOnOutput == "HDMI-A-1"
    check config.windowRules.len == 1
    check config.windowRules[0].matches.len == 1
    check config.windowRules[0].matches[0].appIdSet
    check config.windowRules[0].matches[0].appId == "qemu"
    check not config.windowRules[0].matches[0].titleSet
    check config.windowRules[0].defaultWorkspace == 3
    check config.windowRules[0].openOnOutput == "HDMI-A-1"
    check config.windowRules[0].openNamedScratchpad == "files"
    check config.windowRules[0].defaultColumnWidthSet
    check config.windowRules[0].defaultColumnWidth == 0.65'f32
    check config.windowRules[0].defaultWindowWidthSet
    check config.windowRules[0].defaultWindowWidth == 0.75'f32
    check config.windowRules[0].defaultWindowHeightSet
    check config.windowRules[0].defaultWindowHeight == 0.85'f32
    check config.windowRules[0].minWidthSet
    check config.windowRules[0].minWidth == 640
    check config.windowRules[0].minHeightSet
    check config.windowRules[0].minHeight == 400
    check config.windowRules[0].maxWidthSet
    check config.windowRules[0].maxWidth == 1920
    check config.windowRules[0].maxHeightSet
    check config.windowRules[0].maxHeight == 1200
    check config.windowRules[0].openFloatingSet
    check config.windowRules[0].openFloating
    check config.windowRules[0].openFocusedSet
    check not config.windowRules[0].openFocused
    check config.windowRules[0].openFullscreenSet
    check not config.windowRules[0].openFullscreen
    check config.windowRules[0].openMaximizedSet
    check config.windowRules[0].openMaximized
    check config.windowRules[0].openMaximizedToEdgesSet
    check not config.windowRules[0].openMaximizedToEdges
    check config.windowRules[0].openOnAllWorkspacesSet
    check config.windowRules[0].openOnAllWorkspaces
    check config.windowRules[0].openOverlaySet
    check config.windowRules[0].openOverlay
    check config.windowRules[0].openUnmanagedGlobalSet
    check config.windowRules[0].openUnmanagedGlobal
    check config.windowRules[0].respectSizeHintsSet
    check not config.windowRules[0].respectSizeHints
    check config.windowRules[0].centerFloatingSet
    check config.windowRules[0].centerFloating
    check config.windowRules[0].parentedRoleSet
    check config.windowRules[0].parentedRole == ParentedRole.Tool
    check config.windowRules[0].presentationModeSet
    check config.windowRules[0].presentationMode == PresentationMode.PresentationAsync
    check config.windowRules[0].border.widthSet
    check config.windowRules[0].border.width == 5
    check config.windowRules[0].border.activeColorSet
    check config.windowRules[0].border.activeColor == 0xabcdefff'u32
    check config.windowRules[0].border.inactiveColorSet
    check config.windowRules[0].border.inactiveColor == 0x12345680'u32
    check config.windowRules[0].focusRing.widthSet
    check config.windowRules[0].focusRing.width == 7
    check config.windowRules[0].focusRing.activeColorSet
    check config.windowRules[0].focusRing.activeColor == 0xfedcbaff'u32
    check config.windowRules[0].clipToGeometrySet
    check config.windowRules[0].clipToGeometry
    check config.windowRules[0].defaultFloatingPosition.set
    check config.windowRules[0].defaultFloatingPosition.x == 32
    check config.windowRules[0].defaultFloatingPosition.y == 48
    check config.windowRules[0].defaultFloatingPosition.relativeTo ==
      FloatingPositionAnchor.BottomLeft
    check config.windowRules[0].dialogViewportJumpSet
    check config.windowRules[0].dialogViewportJump
    check config.windowRules[0].floating.xRatioSet
    check config.windowRules[0].floating.xRatio == 0.02'f32
    check config.windowRules[0].floating.yRatioSet
    check config.windowRules[0].floating.yRatio == 0.08'f32
    check config.windowRules[0].floating.widthSet
    check config.windowRules[0].floating.width == 880
    check config.windowRules[0].floating.heightSet
    check config.windowRules[0].floating.height == 640
    check config.startupCommands == @[@["notify-send", "triad"]]
    check config.environment.len == 4
    check config.environment[0].name == "GTK_THEME"
    check config.environment[0].value == "Adwaita:dark"
    check config.environment[1].name == "TRIAD_EMPTY"
    check config.environment[1].value == ""
    check config.environment[2].name == "SSH_AUTH_SOCK"
    check config.environment[2].unset
    check config.environment[3].name == "GTK_THEME"
    check config.environment[3].value == "Breeze"
    check config.shells.configured
    check config.shells.enabled
    check config.shells.active == "noctalia"
    check config.shells.cycle == @["noctalia", "waybar"]
    check config.shells.watchdog.enabled
    check config.shells.watchdog.fallback == "waybar"
    check config.shells.watchdog.exclusiveFocusTimeoutMs == 12000
    check config.shells.profiles.len == 2
    check config.shells.profiles[0].launch == @["qs", "-c", "noctalia"]
    check config.shells.profiles[1].stop == @["pkill", "-x", "waybar"]
    check config.shells.profiles[1].niriCompat
    check config.janet.enabled
    check config.janet.automationDir == "~/triad-automation"
    check config.janet.layoutDir == "~/triad-layouts"
    check config.janet.fuelLimit == 1000000
    check config.terminal.command.len > 0
    check config.screenshot.directory == "~/shots"
    check config.screenshot.filenamePrefix == "triad-test"
    check config.screenshot.captureCommand == "grim -t png"
    check config.screenshot.regionSelectorCommand == "slurp -d"
    check config.screenshot.clipboardCommand == "wl-copy --type image/png"
    check config.screenshot.showPointer
    check config.input.keyboard.repeatRateSet
    check config.input.keyboard.repeatRate == 40
    check config.input.keyboard.repeatDelaySet
    check config.input.keyboard.repeatDelay == 300
    check config.input.keyboard.numlockSet
    check config.input.keyboard.numlock
    check config.input.keyboard.capslockSet
    check not config.input.keyboard.capslock
    check config.input.keyboard.xkb.rulesSet
    check config.input.keyboard.xkb.rules == "evdev"
    check config.input.keyboard.xkb.modelSet
    check config.input.keyboard.xkb.model == "pc105"
    check config.input.keyboard.xkb.layoutSet
    check config.input.keyboard.xkb.layout == "us,us"
    check config.input.keyboard.xkb.variantSet
    check config.input.keyboard.xkb.variant == ",dvorak"
    check config.input.keyboard.xkb.optionsSet
    check config.input.keyboard.xkb.options == "grp:alt_shift_toggle,ctrl:nocaps"
    check config.input.mouse.naturalScrollSet
    check config.input.mouse.naturalScroll
    check config.input.mouse.accelProfileSet
    check config.input.mouse.accelProfile == InputAccelProfile.AccelFlat
    check config.input.mouse.accelSpeedSet
    check config.input.mouse.accelSpeed == -0.25'f32
    check config.input.mouse.scrollMethodSet
    check config.input.mouse.scrollMethod == InputScrollMethod.ScrollOnButtonDown
    check config.input.mouse.scrollButtonSet
    check config.input.mouse.scrollButton == 274'u32
    check config.input.mouse.scrollButtonLockSet
    check config.input.mouse.scrollButtonLock
    check config.input.mouse.leftHandedSet
    check not config.input.mouse.leftHanded
    check config.input.mouse.middleEmulationSet
    check config.input.mouse.middleEmulation
    check config.input.mouse.scrollFactorSet
    check config.input.mouse.scrollFactor == 1.5'f32
    check config.input.touchpad.tapSet
    check config.input.touchpad.tap
    check config.input.touchpad.tapButtonMapSet
    check config.input.touchpad.tapButtonMap == InputButtonMap.ButtonMapLeftMiddleRight
    check config.input.touchpad.dragSet
    check not config.input.touchpad.drag
    check config.input.touchpad.dragLockSet
    check config.input.touchpad.dragLock
    check config.input.touchpad.dwtSet
    check config.input.touchpad.dwt
    check config.input.touchpad.dwtpSet
    check not config.input.touchpad.dwtp
    check config.input.touchpad.pointer.naturalScrollSet
    check config.input.touchpad.pointer.naturalScroll
    check config.input.touchpad.clickMethodSet
    check config.input.touchpad.clickMethod == InputClickMethod.ClickFinger
    check config.input.touchpad.pointer.accelProfileSet
    check config.input.touchpad.pointer.accelProfile == InputAccelProfile.AccelAdaptive
    check config.input.touchpad.pointer.accelSpeedSet
    check config.input.touchpad.pointer.accelSpeed == 0.2'f32
    check config.input.touchpad.pointer.scrollMethodSet
    check config.input.touchpad.pointer.scrollMethod == InputScrollMethod.ScrollTwoFinger
    check config.input.touchpad.disabledOnExternalMouseSet
    check config.input.touchpad.disabledOnExternalMouse
    check config.input.trackpoint.offSet
    check not config.input.trackpoint.off
    check config.input.trackpoint.scrollMethod == InputScrollMethod.ScrollOnButtonDown
    check config.input.trackpoint.middleEmulation
    check config.input.trackball.accelProfileSet
    check config.input.trackball.accelProfile == InputAccelProfile.AccelNone
    check config.input.trackball.scrollFactorSet
    check config.input.trackball.scrollFactor == 0.75'f32
    check config.screenLock.command == @["swaylock"]
    check config.windowMenu.command == @["bemenu"]
    check config.scratchpad.widthRatio == 0.7'f32
    check config.overview.outerGap == 80
    check config.overview.innerGapMultiplier == 1.75'f32
    check config.overview.zoom == 0.25'f32
    check config.overview.tabMode
    check config.overview.scrollerIndicators
    check config.overview.hotCorners.size == 12
    check config.overview.hotCorners.topLeft
    check not config.overview.hotCorners.topRight
    check not config.overview.hotCorners.bottomLeft
    check config.overview.hotCorners.bottomRight
    check config.recentWindows.enabled
    check config.recentWindows.debounceMs == 500
    check config.recentWindows.openDelayMs == 90
    check config.recentWindows.highlight.activeColor == 0x101112ff'u32
    check config.recentWindows.highlight.urgentColor == 0x202122ff'u32
    check config.recentWindows.highlight.padding == 18
    check config.recentWindows.highlight.cornerRadius == 4
    check config.recentWindows.previews.maxHeight == 360
    check config.recentWindows.previews.maxScale == 0.4'f32
    check config.commandForBinding("Tab", Alt, BindingMode.BindRecent) ==
      "recent-window-next --scope workspace"
    check config.cursor.theme == "Bibata"
    check config.cursor.shakeToFind
    check config.cursor.hideWhenTyping
    check config.cursor.hideAfterInactiveMs == 1250
    check config.presentationMode == PresentationMode.PresentationAsync
    check config.allowExitSession
    check config.protocolSurfaces.enabled
    let defaults = loadConfigNodes(@[])
    check defaults.layout.frameTabs.activeColor == DefaultFrameTabActiveColor
    check defaults.layout.frameTabs.activeUnfocusedColor ==
      DefaultFrameTabActiveUnfocusedColor
    check defaults.layout.frameTabs.inactiveColor == DefaultFrameTabInactiveColor
    check defaults.layout.frameTabs.activeLineColor == DefaultFrameTabActiveLineColor
    check defaults.layout.frameTabs.activeUnfocusedLineColor ==
      DefaultFrameTabActiveUnfocusedLineColor
    check defaults.layout.frameTabs.emptyBackgroundColor ==
      DefaultFrameEmptyBackgroundColor
    check config.hotkeyOverlay.skipAtStartup
    check config.hotkeyOverlay.hideNotBound
    check config.hotkeyOverlay.position == HotkeyOverlayPosition.Center
    check config.hotkeyOverlay.columns == 4
    check config.layoutSwitchToast.enabled
    check config.layoutSwitchToast.timeoutMs == 1200
    check config.layoutSwitchToast.ringColor == 0x00ff00ff'u32
    check config.configNotification.reloadSucceeded ==
      @["notify-send", "Triad", "Config reloaded"]
    check config.configNotification.reloadFailed == @["notify-send", "Triad", "failed"]
    check config.configNotification.reloadRolledBack ==
      @["notify-send", "Triad", "Config rolled back"]
    check config.captureSession.started ==
      @["notify-send", "Triad", "Screen sharing started"]
    check config.captureSession.stopped ==
      @["notify-send", "Triad", "Screen sharing stopped"]
    check config.keyBindings.len > 0
    check config.commandForBinding("c", Super + Ctrl) == "center-tile"
    let uppercaseBindings =
      config.keyBindings.filterIt(it.key == "c" and it.modifiers == Super + Ctrl)
    check uppercaseBindings.len == 1
    check uppercaseBindings[0].bypassShortcutsInhibit
    check config.commandForBinding("Slash", Super) == "toggle-hotkey-overlay"
    let titledBindings =
      config.keyBindings.filterIt(it.key == "Slash" and it.modifiers == Super)
    check titledBindings.len == 1
    check titledBindings[0].hotkeyOverlayTitleKind ==
      HotkeyOverlayTitleKind.HotkeyTitleCustom
    check titledBindings[0].hotkeyOverlayTitle == "Show Important Hotkeys"
    let hiddenBindings =
      config.keyBindings.filterIt(it.key == "Question" and it.modifiers == Super)
    check hiddenBindings.len == 1
    check hiddenBindings[0].hotkeyOverlayTitleKind ==
      HotkeyOverlayTitleKind.HotkeyTitleHidden
    check config.commandForBinding("F12", 0'u32) == "focus-last"
    let releaseBindings =
      config.keyBindings.filterIt(it.key == "Escape" and it.modifiers == Super)
    check releaseBindings.len == 1
    check releaseBindings[0].onRelease
    check not releaseBindings[0].whileLocked
    let lockedBindings =
      config.keyBindings.filterIt(it.key == "l" and it.modifiers == Ctrl + Alt)
    check lockedBindings.len == 1
    check lockedBindings[0].whileLocked
    check not lockedBindings[0].onRelease
    check config.pointerBindings.len == 4
    check config.pointerBindings.anyIt(
      it.button == 0x110'u32 and it.op == PointerOpKind.OpMove
    )
    check config.pointerBindings.anyIt(
      it.button == 0x112'u32 and it.command == "toggle-maximized"
    )
    check config.pointerBindings.anyIt(
      it.button == 0x111'u32 and it.command == "close-window" and
        it.mode == BindingMode.BindOverview
    )
    check config.pointerBindings.anyIt(
      it.button == 0x116'u32 and it.command == "focus-last"
    )
    check config.axisBindings.len == 2
    check config.axisBindings.anyIt(
      it.direction == AxisBindingDirection.AxisUp and it.modifiers == Super and
        it.command == "focus-column-left"
    )
    check config.axisBindings.anyIt(
      it.direction == AxisBindingDirection.AxisDown and it.modifiers == Super and
        it.command == "focus-column-right" and it.mode == BindingMode.BindOverview and
        it.bypassShortcutsInhibit
    )
    check config.gestureBindings.len == 2
    check config.gestureBindings.anyIt(
      it.direction == GestureBindingDirection.GestureSwipeLeft and it.fingers == 3 and
        it.modifiers == Super and it.command == "focus-left"
    )
    check config.gestureBindings.anyIt(
      it.direction == GestureBindingDirection.GestureSwipeUp and it.fingers == 4 and
        it.modifiers == Super and it.command == "toggle-overview" and
        it.mode == BindingMode.BindNormal and it.bypassShortcutsInhibit
    )
    check config.switchEvents.len == 3
    check config.switchEvents.anyIt(
      it.kind == SwitchEventKind.SwitchLidOpen and
        it.command == "spawn notify-send opened"
    )
    check config.switchEvents.anyIt(
      it.kind == SwitchEventKind.SwitchLidClose and it.command == "lock-session"
    )
    check config.switchEvents.anyIt(
      it.kind == SwitchEventKind.SwitchTabletModeOn and it.command == "spawn onboard"
    )

  test "HJKL mirroring preserves binding settings":
    let path = getCurrentDir() / "test_config_mirror.kdl"
    writeFile(
      path,
      """
bindings {
  mirror-hjkl-arrows #true
  bind "Super+h" "focus-left" allow-inhibiting=#false
  bind "Super+j" "focus-down" mode="overview"
  bind "Super+k" "focus-up" allow-inhibiting=#false
  bind "Super+Left" "custom-left"
}
""",
    )
    let config = loadConfig(path)
    removeFile(path)

    check config.commandForBinding("Left", Super) == "custom-left"
    check config.commandForBinding("Down", Super, BindingMode.BindOverview) ==
      "focus-down"
    let mirroredDown = config.keyBindings.filterIt(
      it.key == "Down" and it.modifiers == Super and it.mode == BindingMode.BindOverview
    )
    check mirroredDown.len == 1
    let mirroredUp = config.keyBindings.filterIt(
      it.key == "Up" and it.modifiers == Super and it.command == "focus-up"
    )
    check mirroredUp.len == 1
    check mirroredUp[0].bypassShortcutsInhibit

  test "Config adds hotkey overlay fallback when key slot is free":
    let path = getCurrentDir() / "test_config_hotkey_fallback.kdl"
    writeFile(
      path,
      """
bindings {
  bind "Super+q" "close-window"
}
""",
    )
    let config = loadConfig(path)
    removeFile(path)

    check config.hotkeyOverlay.skipAtStartup
    check config.hotkeyOverlay.position == HotkeyOverlayPosition.Top
    check config.hotkeyOverlay.columns == 2
    check config.msgKindForBinding("Question", Super) == MsgKind.CmdToggleHotkeyOverlay

    writeFile(
      path,
      """
bindings {
  bind "Super+Shift+Slash" "focus-last"
}
""",
    )
    let occupied = loadConfig(path)
    removeFile(path)

    check occupied.msgKindForBinding("Question", Super) == MsgKind.CmdFocusLast

  test "Config normalizes shifted punctuation aliases":
    let path = getCurrentDir() / "test_config_shifted_key_aliases.kdl"
    writeFile(
      path,
      """
bindings {
  bind "Super+Shift+/" "toggle-hotkey-overlay"
  bind "Super+Shift+1" "focus-last"
  bind "Super+Shift+grave" "close-window"
}
""",
    )
    let config = loadConfig(path)
    removeFile(path)

    check config.commandForBinding("Question", Super) == "toggle-hotkey-overlay"
    check config.commandForBinding("!", Super) == "focus-last"
    check config.commandForBinding("~", Super) == "close-window"
    check keySymForBinding("Question", Super) == 0x3f'u32
    check keySymForBinding("!", Super) == 0x21'u32
    check keySymForBinding("~", Super) == 0x7e'u32
    check keySymForBinding("Slash", Super + Shift) == 0x3f'u32
    check parseKeySpec("Super+Shift+/").keySym == 0x3f'u32
    check config.keyBindings.anyIt(it.key == "Question" and it.keySym == 0x3f'u32)

  test "XF86 multimedia key names map to keysyms":
    check keySymForBinding("XF86AudioRaiseVolume", Super) == 0x1008ff13'u32
    check keySymForBinding("XF86AudioLowerVolume", Super) == 0x1008ff11'u32
    check keySymForBinding("XF86AudioMute", Super) == 0x1008ff12'u32
    check keySymForBinding("XF86MonBrightnessUp", Super) == 0x1008ff02'u32
    check keySymForBinding("XF86MonBrightnessDown", Super) == 0x1008ff03'u32
    check keySymForBinding("XF86Display", Super) == 0x1008ff59'u32
    check keySymForBinding("XF86PowerOff", Super) == 0x1008ff2a'u32

  test "Key name aliases map to canonical keysyms":
    check keySymForBinding("Enter", Super) == 0xff0d'u32
    check keySymForBinding("esc", Super) == 0xff1b'u32
    check keySymForBinding("page-up", Super) == 0xff55'u32
    check keySymForBinding("PRIOR", Super) == 0xff55'u32
    check keySymForBinding("next", Super) == 0xff56'u32
    check keySymForBinding("unknown", Super) == 0'u32
    check parseKeySpec("Super+enter").keySym == 0xff0d'u32

  test "Config clamps hotkey overlay columns and ignores invalid position":
    let path = getCurrentDir() / "test_config_hotkey_overlay_layout.kdl"
    writeFile(
      path,
      """
hotkey-overlay {
  position "left"
  columns 9
}
""",
    )
    let config = loadConfig(path)
    removeFile(path)

    check config.hotkeyOverlay.position == HotkeyOverlayPosition.Top
    check config.hotkeyOverlay.columns == 4

  test "cursor shake-to-find defaults off and supports explicit false":
    let path = getCurrentDir() / "test_config_cursor_shake.kdl"
    writeFile(
      path,
      """
cursor {
  theme "default"
  size 24
}
""",
    )
    let defaultOff = loadConfig(path)
    removeFile(path)

    check not defaultOff.cursor.shakeToFind

    writeFile(
      path,
      """
cursor {
  theme "default"
  size 24
  shake-to-find #false
}
""",
    )
    let explicitFalse = loadConfig(path)
    removeFile(path)

    check not explicitFalse.cursor.shakeToFind

  test "Fallback config shows centered hotkey overlay at startup":
    let path = getCurrentDir() / "test_config_fallback_defaults.kdl"
    writeFile(path, FallbackConfigContent)
    let config = loadConfig(path)
    removeFile(path)

    check not config.hotkeyOverlay.skipAtStartup
    check config.hotkeyOverlay.hideNotBound
    check config.hotkeyOverlay.position == HotkeyOverlayPosition.Center
    check config.hotkeyOverlay.columns == 2
    check config.layoutSwitchToast.enabled
    check config.layoutSwitchToast.timeoutMs == DefaultLayoutSwitchToastTimeoutMs
    check config.layoutSwitchToast.ringColor == DefaultLayoutSwitchToastRingColor
    check config.layout.frameRate == DefaultFrameRate
    check not config.layout.arrowCrossesOutputs
    check config.shells.watchdog.enabled
    check config.shells.watchdog.exclusiveFocusTimeoutMs ==
      DefaultShellWatchdogExclusiveFocusTimeoutMs
    check config.janet.enabled
    check config.janet.automationDir == DefaultJanetAutomationDir
    check config.janet.layoutDir == DefaultJanetLayoutDir
    check config.janet.fuelLimit == DefaultJanetFuelLimit
    check config.msgKindForBinding("Question", Super) == MsgKind.CmdToggleHotkeyOverlay

  test "Janet script-dir remains a compatibility alias for automation-dir":
    let legacy = loadConfigNodes(
      parseKdl(
        """
janet {
  script-dir "~/legacy-janet"
}
"""
      )
    )

    check legacy.janet.scriptDir == "~/legacy-janet"
    check legacy.janet.automationDir == "~/legacy-janet"
    check legacy.janet.layoutDir == DefaultJanetLayoutDir

    let explicit = loadConfigNodes(
      parseKdl(
        """
janet {
  script-dir "~/legacy-janet"
  automation-dir "~/automation"
  layout-dir "~/layouts"
}
"""
      )
    )

    check explicit.janet.scriptDir == "~/legacy-janet"
    check explicit.janet.automationDir == "~/automation"
    check explicit.janet.layoutDir == "~/layouts"

  test "Default bindings follow Niri-style movement and scratchpad chords":
    let config = loadConfig(getCurrentDir() / "config.default.kdl")

    for i, binding in config.keyBindings:
      for j in (i + 1) ..< config.keyBindings.len:
        let other = config.keyBindings[j]
        check not (
          binding.key == other.key and binding.modifiers == other.modifiers and
          binding.mode == other.mode and binding.layoutScope == other.layoutScope
        )

    check config.msgKindForBinding("h", Super + Ctrl) == MsgKind.CmdMoveWindowLeft
    check config.msgKindForBinding("Left", Super + Ctrl) == MsgKind.CmdMoveWindowLeft
    check config.msgKindForBinding("j", Super + Ctrl) == MsgKind.CmdMoveWindowDown
    check config.msgKindForBinding("Down", Super + Ctrl) == MsgKind.CmdMoveWindowDown
    check config.msgKindForBinding("k", Super + Ctrl) == MsgKind.CmdMoveWindowUp
    check config.msgKindForBinding("Up", Super + Ctrl) == MsgKind.CmdMoveWindowUp
    check config.msgKindForBinding("l", Super + Ctrl) == MsgKind.CmdMoveWindowRight
    check config.msgKindForBinding("Right", Super + Ctrl) == MsgKind.CmdMoveWindowRight
    check config.msgKindForBinding("h", Super + Alt) == MsgKind.CmdMoveColumnLeft
    check config.msgKindForBinding("Left", Super + Alt) == MsgKind.CmdMoveColumnLeft
    check config.msgKindForBinding("l", Super + Alt) == MsgKind.CmdMoveColumnRight
    check config.msgKindForBinding("Right", Super + Alt) == MsgKind.CmdMoveColumnRight
    check config.scratchpad.widthRatio == 0.8'f32
    check config.scratchpad.heightRatio == 0.9'f32
    check config.msgKindForBinding("s", Super) == MsgKind.CmdMoveToScratchpad
    check config.msgKindForBinding("s", Super + Alt) == MsgKind.CmdToggleScratchpad
    check config.msgKindForBinding("s", Super + Shift) == MsgKind.CmdRestoreScratchpad
    check config.commandForBinding("h", Super + Shift) == "move-workspace-to-output left"
    check config.commandForBinding("Left", Super + Shift) ==
      "move-workspace-to-output left"
    check config.commandForBinding("j", Super + Shift) == "move-workspace-to-output down"
    check config.commandForBinding("Down", Super + Shift) ==
      "move-workspace-to-output down"
    check config.commandForBinding("k", Super + Shift) == "move-workspace-to-output up"
    check config.commandForBinding("Up", Super + Shift) == "move-workspace-to-output up"
    check config.commandForBinding("l", Super + Shift) ==
      "move-workspace-to-output right"
    check config.commandForBinding("Right", Super + Shift) ==
      "move-workspace-to-output right"
    check config.msgKindForBinding("b", Super + Shift) == MsgKind.CmdMinimize
    check config.msgKindForBinding("f", Super + Shift) == MsgKind.CmdToggleFullscreen
    check keySymForBinding("f", Super + Shift) == uint32(ord('f'))
    for key in ["c", "v", "x"]:
      check config.commandForBinding(key, Super).len == 0
    check config.commandForBinding("Print", 0'u32).len == 0
    check config.commandForBinding("Print", Ctrl).len == 0
    check config.commandForBinding("Print", Alt).len == 0
    check config.commandForBinding("Print", Super).len == 0
    check config.msgKindForBinding("Question", Super) == MsgKind.CmdToggleHotkeyOverlay
    check config.msgKindForBinding("Delete", Ctrl + Alt) == MsgKind.CmdExitSession
    check keySymForBinding("Delete", Ctrl + Alt) == 0xffff'u32
    check not config.hotkeyOverlay.skipAtStartup
    check config.hotkeyOverlay.hideNotBound
    check config.hotkeyOverlay.position == HotkeyOverlayPosition.Center
    check config.hotkeyOverlay.columns == 2
    check config.msgKindForBinding("Tab", Alt, BindingMode.BindRecent) ==
      MsgKind.CmdRecentWindowNext
    check config.msgKindForBinding("Tab", Alt + Shift, BindingMode.BindRecent) ==
      MsgKind.CmdRecentWindowPrev
    check config.commandForBinding("Tab", Super) == "focus-last"
    check config.commandForBinding("1", Super + Alt) == "scroller"
    check config.commandForBinding("2", Super + Alt) == "notion"
    check config.commandForBinding("3", Super + Alt) == "dwindle"
    check config.commandForBinding("4", Super + Alt) == "grid"
    check config.commandForBinding("5", Super + Alt) == "center-tile"
    check config.commandForBinding("6", Super + Alt) == "spiral"
    check config.commandForBinding("7", Super + Alt) == "i3"
    check config.commandForBinding("e", Super, BindingMode.BindNormal, "i3") ==
      "split-tree-layout-toggle-split"
    check config.commandForBinding("l", Super + Alt, BindingMode.BindNormal, "dwindle") ==
      "dwindle-split-right"
    check config.commandForBinding("x", Super + Alt, BindingMode.BindNormal, "dwindle") ==
      "bsp-preselect-cancel"
    check config.commandForBinding("s", Super, BindingMode.BindNormal, "i3") ==
      "split-tree-layout-stacking"
    check config.commandForBinding("s", Super + Ctrl, BindingMode.BindNormal, "i3") ==
      "move-to-scratchpad"
    check config.commandForBinding("w", Super, BindingMode.BindNormal, "i3") ==
      "split-tree-layout-tabbed"
    check config.commandForBinding("h", Super + Alt, BindingMode.BindNormal, "i3") ==
      "split-tree-split-horizontal"
    check config.commandForBinding("v", Super + Alt, BindingMode.BindNormal, "i3") ==
      "split-tree-split-vertical"
    check config.commandForBinding("h", Super + Alt, BindingMode.BindNormal, "notion") ==
      "frame-split-horizontal"
    check config.commandForBinding("h", Super + Alt, BindingMode.BindNormal, "dwindle") ==
      "dwindle-split-left"
    check config.commandForBinding("h", Super) == "focus-left"
    check config.commandForBinding("Left", Super) == "focus-left"
    check config.commandForBinding("j", Super) == "focus-down"
    check config.commandForBinding("Down", Super) == "focus-down"
    check config.commandForBinding("k", Super) == "focus-up"
    check config.commandForBinding("Up", Super) == "focus-up"
    check config.commandForBinding("l", Super) == "focus-right"
    check config.commandForBinding("Right", Super) == "focus-right"
    check config.commandForBinding("Page_Up", Super) == "frame-tab-prev"
    check config.commandForBinding("Page_Down", Super) == "frame-tab-next"
    for key in ["c", "v", "x"]:
      check config.commandForBinding(key, Super).len == 0
    check config.layoutIdForBinding("c", Super + Ctrl) == "center-tile"
    check config.layoutIdForBinding("v", Super + Ctrl) == "deck"
    check config.layoutIdForBinding("x", Super + Ctrl) == "monocle"
    check config.layoutIdForBinding("c", Super + Shift) == "right-tile"
    check parseTextCommand("split-tree-layout-toggle-split").get().kind ==
      MsgKind.CmdSplitTreeLayoutToggleSplit
    check parseTextCommand("split-tree-layout-stacking").get().kind ==
      MsgKind.CmdSplitTreeLayoutStacking
    check parseTextCommand("split-tree-layout-tabbed").get().kind ==
      MsgKind.CmdSplitTreeLayoutTabbed
    check parseTextCommand("dwindle-split-horizontal").get().kind ==
      MsgKind.CmdBspPreselect
    check parseTextCommand("dwindle-split-horizontal").get().bspPreselectDirection ==
      Direction.DirRight
    let tgmix = parseTextCommand("layout-tgmix").get()
    check tgmix.kind == MsgKind.CmdSetCustomLayout
    check tgmix.customLayout.layoutIdString() == "tgmix"
    let spiral = parseTextCommand("layout-spiral").get()
    check spiral.kind == MsgKind.CmdSetCustomLayout
    check spiral.customLayout.layoutIdString() == "spiral"
    let shortScroller = parseTextCommand("scroller").get()
    check shortScroller.kind == MsgKind.CmdSetLayout
    check shortScroller.newLayout == LayoutMode.Scroller
    let shortNotion = parseTextCommand("notion").get()
    check shortNotion.kind == MsgKind.CmdSetCustomLayout
    check shortNotion.customLayout.layoutIdString() == "notion"
    let shortDwindle = parseTextCommand("dwindle").get()
    check shortDwindle.kind == MsgKind.CmdSetCustomLayout
    check shortDwindle.customLayout.layoutIdString() == "dwindle"
    let shortI3 = parseTextCommand("i3").get()
    check shortI3.kind == MsgKind.CmdSetNativeLayout
    check shortI3.nativeLayout.nativeLayoutIdString() == "i3"
    check parseTextCommand("not-a-layout").isNone
    let preset = parseTextCommand("switch-proportion-preset -1").get()
    check preset.kind == MsgKind.CmdSwitchProportionPreset
    check preset.proportionPresetDelta == -1

  test "Default configs bind keyboard resize in every layout":
    let shipped = loadConfig(getCurrentDir() / "config.default.kdl")
    let fallback = loadConfigNodes(parseKdl(FallbackConfigContent))

    for config in [shipped, fallback]:
      check config.commandForBinding("-", Super) == "resize-width -0.1"
      check config.commandForBinding("=", Super) == "resize-width 0.1"
      check config.commandForBinding("-", Super + Alt) == "resize-height -0.1"
      check config.commandForBinding("=", Super + Alt) == "resize-height 0.1"

  test "Default configs do not reserve workspace rules":
    let shipped = loadConfig(getCurrentDir() / "config.default.kdl")
    let fallback = loadConfigNodes(parseKdl(FallbackConfigContent))

    check shipped.workspaces.defaultCount == 3
    check shipped.workspaces.defaultLayout == LayoutMode.Scroller
    check shipped.tagRules.len == 0
    check fallback.workspaces.defaultCount == 3
    check fallback.workspaces.defaultLayout == LayoutMode.Scroller
    check fallback.tagRules.len == 0

  test "layout-scoped bindings parse as normal-mode canonical layout overrides":
    let config = loadConfigNodes(
      parseKdl(
        """
bindings {
  bind "Super+v" "spawn global"
  layout "split-tree" {
    bind "Super+v" "split-tree-split-vertical"
  }
  layout "notion" {
    bind "Super+Alt+h" "frame-split-horizontal"
  }
}
"""
      )
    )

    check config.commandForBinding("v", Super) == "spawn global"
    check config.commandForBinding("v", Super, BindingMode.BindNormal, "i3") ==
      "split-tree-split-vertical"
    check config.commandForBinding("h", Super + Alt, BindingMode.BindNormal, "notion") ==
      "frame-split-horizontal"

  test "layout-scoped normal bindings shadow global always bindings":
    let config = loadConfig(getCurrentDir() / "config.default.kdl")
    var state = initRuntimeStateFromConfig(config)

    discard state.applyRuntimeUpdate(
      Msg(kind: MsgKind.CmdSetNativeLayout, nativeLayout: nativeLayoutId("i3"))
    )
    var resolved = state.model.resolvedKeyBindings()
    var matches = resolved.filterIt(
      it.key == "h" and it.modifiers == Super + Alt and
        it.mode in {BindingMode.BindAlways, BindingMode.BindNormal}
    )
    check matches.len == 1
    check matches[0].command == "split-tree-split-horizontal"

    discard state.applyRuntimeUpdate(Msg(kind: MsgKind.CmdOpenOverview))
    resolved = state.model.resolvedKeyBindings()
    matches = resolved.filterIt(
      it.key == "h" and it.modifiers == Super + Alt and
        it.mode in {BindingMode.BindAlways, BindingMode.BindNormal}
    )
    check matches.len == 2
    check matches.anyIt(it.command == "move-column-left")
    check matches.anyIt(it.command == "split-tree-split-horizontal")

    discard state.applyRuntimeUpdate(Msg(kind: MsgKind.CmdCloseOverview))
    discard state.applyRuntimeUpdate(
      Msg(kind: MsgKind.CmdSetLayout, newLayout: LayoutMode.Scroller)
    )
    resolved = state.model.resolvedKeyBindings()
    matches = resolved.filterIt(
      it.key == "h" and it.modifiers == Super + Alt and
        it.mode in {BindingMode.BindAlways, BindingMode.BindNormal}
    )
    check matches.len == 1
    check matches[0].command == "move-column-left"

  test "bindings fall back to a layout that can type their key":
    let ru = toHashSet([0x6ca'u32, 0xff0d'u32]) # Cyrillic_shorti, Return
    let us = toHashSet([0x71'u32, 0xff0d'u32]) # q, Return
    let close = KeyBindingConfig(key: "q", keySym: 0x71'u32, command: "close-window")
    let pinned = close.layoutFallbackBinding([ru, us])
    check pinned.isSome
    check pinned.get().hasLayoutOverride
    check pinned.get().layoutOverride == 1'u32
    check pinned.get().command == "close-window"
    # Every layout types Return, so it needs no fallback.
    check KeyBindingConfig(key: "Return", keySym: 0xff0d'u32).layoutFallbackBinding(
      [ru, us]
    ).isNone
    # An explicit layout= wins, and one layout has nothing to fall back to.
    check KeyBindingConfig(key: "q", keySym: 0x71'u32, hasLayoutOverride: true).layoutFallbackBinding(
      [ru, us]
    ).isNone
    check close.layoutFallbackBinding([us]).isNone

  test "config defaults clamp invalid runtime values":
    var model = Model()
    model.applyConfig(
      Config(
        layout: LayoutConfig(
          gaps: -9,
          centeringPolicy: "sideways",
          defaultColumnWidth: 4.0,
          scrollerProportionPresets: @[2.0'f32, 0.5'f32, 0.5'f32, 0.0'f32],
          defaultWindowWidth: -1.0,
          defaultWindowHeight: 0.0,
          defaultMasterCount: 0,
          defaultMasterRatio: 2.0,
          spiral: SpiralLayoutConfig(
            ratio: 2.0,
            mainPaneRatioSet: true,
            mainPaneRatio: 0.0,
            mainPane: "sideways",
            clockwiseSet: false,
            clockwise: false,
          ),
          animationSpeed: 5.0,
          animationSnapThreshold: 100.0,
          frameRate: 1000,
        ),
        workspaces: WorkspaceConfig(defaultCount: 0),
        overview: OverviewConfig(
          outerGap: -1,
          zoom: 99.0,
          hotCorners: OverviewHotCornersConfig(size: 5000, topLeft: true),
        ),
        layoutSwitchToast: LayoutSwitchToastConfig(timeoutMs: 100000),
        scratchpad: ScratchpadConfig(widthRatio: 4.0, heightRatio: 0.0),
      )
    )

    check model.outerGaps == 0
    check model.centeringPolicy == "never"
    check model.defaultColumnWidth == 1.0'f32
    check model.scrollerProportionPresets == @[0.05'f32, 0.5'f32, 1.0'f32]
    check model.defaultWindowWidth == 0.05'f32
    check model.defaultWindowHeight == 0.05'f32
    check model.defaultMasterCount == 1
    check model.defaultMasterRatio == 0.95'f32
    check model.spiral.ratio == 0.95'f32
    check model.spiral.mainPaneRatioSet
    check model.spiral.mainPaneRatio == 0.05'f32
    check model.spiral.mainPane == "left"
    check model.spiral.clockwise
    check model.animationSpeed == 1.0'f32
    check model.animationSnapThreshold == 64.0'f32
    check model.frameRate == 240
    check model.defaultWorkspaceCount == DefaultWorkspaceCount
    check model.defaultWorkspaceLayout == LayoutMode.Scroller
    check model.overviewOuterGap == DefaultOverviewOuterGap
    check model.overviewZoom == 0.75'f32
    check not model.overviewScrollerIndicators
    check model.overviewHotCorners.size == 1000
    check model.layoutSwitchToast.timeoutMs == 60000
    check model.scratchpadWidthRatio == 1.0'f32
    check model.scratchpadHeightRatio == 0.1'f32

  test "Parser resolves declared Janet layouts in layout selections":
    let config = loadConfigNodes(
      parseKdl(
        """
layout {
  layout-cycle "scroller" "spiral" "frame-tree" "i3" "grid"
}

workspaces {
  default-layout "cascade"
}

workspace-rules {
  workspace 2 name="web" default-layout="wide-master"
}

janet {
  layout "cascade" fallback="scroller"
  layout "wide-master" fallback="tile"
  layout "frame-policy" fallback="frame-tree"
  layout "split-policy" fallback="i3"
}
"""
      )
    )

    check config.janet.layouts.len == 4
    check config.janet.layouts[0].id.layoutIdString() == "cascade"
    check config.janet.layouts[0].fallback.builtin == LayoutMode.Scroller
    check config.janet.layouts[1].id.layoutIdString() == "wide-master"
    check config.janet.layouts[1].fallback.builtin == LayoutMode.Scroller
    check config.janet.layouts[2].id.layoutIdString() == "frame-policy"
    check config.janet.layouts[2].fallback.kind == LayoutSelectionKind.Native
    check config.janet.layouts[2].fallback.nativeId.nativeLayoutIdString() ==
      "frame-tree"
    check config.janet.layouts[3].id.layoutIdString() == "split-policy"
    check config.janet.layouts[3].fallback.kind == LayoutSelectionKind.Native
    check config.janet.layouts[3].fallback.nativeId.nativeLayoutIdString() == "i3"
    check config.layout.layoutCycle ==
      @[
        LayoutMode.Scroller, LayoutMode.Scroller, LayoutMode.Scroller,
        LayoutMode.Scroller, LayoutMode.Scroller,
      ]
    check config.layout.layoutSelections[1].kind == LayoutSelectionKind.Custom
    check config.layout.layoutSelections[1].customId.layoutIdString() == "spiral"
    check config.layout.layoutSelections[2].kind == LayoutSelectionKind.Native
    check config.layout.layoutSelections[2].nativeId.nativeLayoutIdString() ==
      "frame-tree"
    check config.layout.layoutSelections[3].kind == LayoutSelectionKind.Native
    check config.layout.layoutSelections[3].nativeId.nativeLayoutIdString() == "i3"
    check config.layout.layoutSelections[4].kind == LayoutSelectionKind.Custom
    check config.layout.layoutSelections[4].customId.layoutIdString() == "grid"
    check config.workspaces.defaultLayout == LayoutMode.Scroller
    check config.workspaces.defaultLayoutSelection.kind == LayoutSelectionKind.Custom
    check config.workspaces.defaultLayoutSelection.customId.layoutIdString() == "cascade"
    check config.tagRules[0].defaultLayout == LayoutMode.Scroller
    check config.tagRules[0].defaultLayoutSelection.kind == LayoutSelectionKind.Custom
    check config.tagRules[0].defaultLayoutSelection.customId.layoutIdString() ==
      "wide-master"

  test "Parser reserves bundled Janet layout names":
    let config = loadConfigNodes(
      parseKdl(
        """
layout {
  layout-cycle "notion" "dwindle" "spiral"
}

janet {
  layout "notion" fallback="scroller"
  layout "dwindle" fallback="scroller"
  layout "spiral" fallback="scroller"
}
"""
      )
    )

    check config.janet.layouts.len == 0
    check config.layout.layoutSelections.len == 3
    check config.layout.layoutSelections[0].kind == LayoutSelectionKind.Custom
    check config.layout.layoutSelections[0].customId.layoutIdString() == "notion"
    check config.layout.layoutSelections[0].nativeId.nativeLayoutIdString() ==
      "frame-tree"
    check config.layout.layoutSelections[1].kind == LayoutSelectionKind.Custom
    check config.layout.layoutSelections[1].customId.layoutIdString() == "dwindle"
    check config.layout.layoutSelections[1].nativeId.nativeLayoutIdString() == "bsp-tree"
    check config.layout.layoutSelections[2].kind == LayoutSelectionKind.Custom
    check config.layout.layoutSelections[2].customId.layoutIdString() == "spiral"
    check config.layout.layoutSelections[2].builtin == LayoutMode.Scroller

  test "Theme accent fills active chrome colors":
    let config = loadConfigNodes(
      parseKdl(
        """
theme {
  accent-color "#445566"
}
"""
      )
    )

    check config.theme.accentColorSet
    check config.theme.accentColor == 0x445566ff'u32
    check config.layout.focusedBorderColor == 0x445566ff'u32
    check config.layout.frameTabs.activeColor == 0x445566ff'u32
    check config.layout.frameTabs.activeLineColor == 0x445566ff'u32
    check config.layoutSwitchToast.ringColor == 0x445566ff'u32
    check config.recentWindows.highlight.activeColor == 0x445566ff'u32
    check config.layout.unfocusedBorderColor == DefaultUnfocusedBorderColor
    check config.layout.frameTabs.inactiveColor == DefaultFrameTabInactiveColor
    check config.recentWindows.highlight.urgentColor ==
      DefaultRecentWindowsHighlightUrgentColor

  test "Explicit active colors override theme accent":
    let config = loadConfigNodes(
      parseKdl(
        """
theme {
  accent-color "#445566"
}
layout {
  border {
    active-color "#010203"
  }
  frame-tabs {
    active-color "#040506"
    active-line-color "#070809"
  }
}
layout-switch-toast {
  ring-color "#0a0b0c"
}
recent-windows {
  highlight {
    active-color "#0d0e0f"
  }
}
"""
      )
    )

    check config.layout.focusedBorderColor == 0x010203ff'u32
    check config.layout.frameTabs.activeColor == 0x040506ff'u32
    check config.layout.frameTabs.activeLineColor == 0x070809ff'u32
    check config.layoutSwitchToast.ringColor == 0x0a0b0cff'u32
    check config.recentWindows.highlight.activeColor == 0x0d0e0fff'u32

  test "Theme accent accepts alpha and invalid values keep defaults":
    let alphaConfig = loadConfigNodes(
      parseKdl(
        """
theme {
  accent-color "#44556680"
}
"""
      )
    )
    let invalidConfig = loadConfigNodes(
      parseKdl(
        """
theme {
  accent-color "not-a-color"
}
"""
      )
    )

    check alphaConfig.theme.accentColorSet
    check alphaConfig.theme.accentColor == 0x44556680'u32
    check alphaConfig.layout.focusedBorderColor == 0x44556680'u32
    check not invalidConfig.theme.accentColorSet
    check invalidConfig.layout.focusedBorderColor == DefaultFocusedBorderColor

  test "Centering policy and fit-group target parse from layout options":
    let config = loadConfigNodes(
      parseKdl(
        """
layout {
  centering-policy "always"
  centering-target "fit-group"
}
"""
      )
    )
    let legacyConfig = loadConfigNodes(
      parseKdl(
        """
layout {
  center-focused-column "on-overflow"
}
"""
      )
    )

    check config.layout.centeringPolicy == "always"
    check config.layout.centeringTarget == "fit-group"
    check legacyConfig.layout.centeringPolicy == "on-overflow"
    var model = Model()
    model.applyConfig(config)
    check model.centeringPolicy == "always"
    check model.centeringTarget == "fit-group"

  test "Invalid explicit active colors do not block theme accent":
    let config = loadConfigNodes(
      parseKdl(
        """
theme {
  accent-color "#445566"
}
layout {
  border {
    active-color "bad"
  }
  frame-tabs {
    active-color "bad"
    active-line-color "bad"
  }
}
layout-switch-toast {
  ring-color "bad"
}
recent-windows {
  highlight {
    active-color "bad"
  }
}
"""
      )
    )

    check config.layout.focusedBorderColor == 0x445566ff'u32
    check config.layout.frameTabs.activeColor == 0x445566ff'u32
    check config.layout.frameTabs.activeLineColor == 0x445566ff'u32
    check config.layoutSwitchToast.ringColor == 0x445566ff'u32
    check config.recentWindows.highlight.activeColor == 0x445566ff'u32
