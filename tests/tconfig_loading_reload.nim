import tconfig_support
import ../src/daemon/reload_runtime
from ../src/daemon/state import initTriadDaemon

proc loadStrictConfigContent(content, name: string): ConfigLoadResult =
  let path =
    getTempDir() / ("triad-config-" & name & "-" & $getCurrentProcessId() & ".kdl")
  writeFile(path, content)
  result = loadConfigStrict(path)
  removeFile(path)

suite "KDL Configuration Parser: loading reload":
  test "config application preserves live window state":
    let initial = initRuntimeStateFromConfig(
      Config(
        layout: LayoutConfig(
          gaps: 8,
          borderWidth: DefaultBorderWidth,
          focusedBorderColor: DefaultFocusedBorderColor,
          unfocusedBorderColor: DefaultUnfocusedBorderColor,
        ),
        workspaces: WorkspaceConfig(defaultCount: 3),
      )
    )
    var state = initial
    discard state.applyRuntimeUpdate(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 7, appId: "brave", title: "Brave")
    )
    discard state.applyRuntimeUpdate(
      Msg(
        kind: MsgKind.WlWindowDimensions,
        dimensionsWindowId: 7,
        actualWidth: 1200,
        actualHeight: 800,
      )
    )

    let config = Config(
      layout: LayoutConfig(
        gaps: 24,
        centerFocusedColumn: "on-overflow",
        defaultColumnWidth: 0.66,
        defaultWindowWidth: 0.77,
        defaultWindowHeight: 0.88,
        defaultMasterCount: 2,
        defaultMasterRatio: 0.6,
        borderWidth: 4,
        focusedBorderColor: 0x112233ff'u32,
        unfocusedBorderColor: 0x445566ff'u32,
        frameTabs: FrameTabsConfig(
          activeColor: 0x010203ff'u32,
          activeUnfocusedColor: 0x040506ff'u32,
          inactiveColor: 0x07080980'u32,
          activeLineColor: 0x0a0b0cff'u32,
          activeUnfocusedLineColor: 0x0d0e0fff'u32,
          emptyBackgroundColor: 0x11121340'u32,
        ),
        scrollerFocusCenter: true,
        scrollerPreferCenter: true,
        enableAnimations: false,
        animationSpeed: 0.5,
        smartGaps: true,
        layoutCycle: @[LayoutMode.Scroller, LayoutMode.Deck, LayoutMode.VerticalGrid],
      ),
      workspaces: WorkspaceConfig(defaultCount: 4, defaultLayout: LayoutMode.Scroller),
      tagRules: @[
        TagRule(tagId: 1, name: "term"),
        TagRule(
          tagId: 2, name: "web", defaultLayoutSet: true, defaultLayout: LayoutMode.Grid
        ),
      ],
      windowRules: @[WindowRule(appIdMatch: "brave", keyboardShortcutsInhibit: true)],
      startupCommands: @[@["notify-send", "triad"]],
      terminal: TerminalConfig(command: @["kitty"]),
      screenshot: ScreenshotConfig(showPointer: true),
      overview: OverviewConfig(outerGap: -1, innerGapMultiplier: 1.5, zoom: 0.25),
      floating: FloatingConfig(
        xRatio: 0.2,
        yRatio: 0.3,
        widthRatio: 0.4,
        heightRatio: 0.5,
        minWidth: 80,
        minHeight: 90,
      ),
      screenLock: ScreenLockConfig(command: @["swaylock"]),
      windowMenu: WindowMenuConfig(command: @["bemenu"]),
      environment: @[
        EnvironmentEntryConfig(name: "GTK_THEME", value: "Adwaita:dark"),
        EnvironmentEntryConfig(name: "SSH_AUTH_SOCK", unset: true),
      ],
      scratchpad: ScratchpadConfig(widthRatio: 0.7, heightRatio: 0.6),
      cursor: CursorConfig(theme: "Bibata", size: 32),
      configNotification:
        ConfigNotificationConfig(reloadSucceeded: @["notify-send", "reloaded"]),
      presentationMode: PresentationMode.PresentationAsync,
      allowExitSession: true,
      protocolSurfaces: ProtocolSurfacesConfig(enabled: true),
      keyBindings: @[
        KeyBindingConfig(
          key: "r",
          modifiers: 12'u32,
          command: "triad-reload",
          bypassShortcutsInhibit: true,
        )
      ],
      pointerBindings: @[
        PointerBindingConfig(
          button: 0x110'u32,
          modifiers: 64'u32,
          op: PointerOpKind.OpMove,
          command: "move",
        )
      ],
      axisBindings: @[
        AxisBindingConfig(
          direction: AxisBindingDirection.AxisUp,
          modifiers: 64'u32,
          command: "focus-left",
        )
      ],
      gestureBindings: @[
        GestureBindingConfig(
          direction: GestureBindingDirection.GestureSwipeLeft,
          fingers: 3,
          modifiers: 64'u32,
          command: "focus-left",
        )
      ],
      switchEvents: @[
        SwitchEventConfig(kind: SwitchEventKind.SwitchLidClose, command: "lock-session")
      ],
    )

    check state.applyRuntimeConfig(config)
    check state.model.validateInvariants().ok
    check state.model.outerGaps == 24
    check state.model.innerGaps == 12
    check state.model.borderWidth == 4
    check state.model.frameTabs.activeColor == 0x010203ff'u32
    check state.model.frameTabs.activeUnfocusedColor == 0x040506ff'u32
    check state.model.frameTabs.inactiveColor == 0x07080980'u32
    check state.model.frameTabs.activeLineColor == 0x0a0b0cff'u32
    check state.model.frameTabs.activeUnfocusedLineColor == 0x0d0e0fff'u32
    check state.model.frameTabs.emptyBackgroundColor == 0x11121340'u32
    check state.model.defaultWorkspaceCount == 4
    check state.model.layoutCycle ==
      @[LayoutMode.Scroller, LayoutMode.Deck, LayoutMode.VerticalGrid]
    check state.model.terminal.command == @["kitty"]
    check state.model.environment.len == 2
    check state.model.overviewZoom == 0.25'f32
    check state.model.configNotification.reloadSucceeded == @["notify-send", "reloaded"]
    check state.model.keyBindings.len == 1
    check state.model.axisBindings.len == 1
    check state.model.gestureBindings.len == 1
    check state.model.switchEvents.len == 1

    let snapshot = state.model.shellSnapshot()
    check snapshot.windows.len == 1
    check snapshot.windows[0].id == 7
    check snapshot.windows[0].appId == "brave"
    check snapshot.windows[0].actualW == 1200
    check snapshot.workspaces[0].name == "term"

  test "Default reload binding requests full Triad reload":
    let bindings = defaultKeyBindings()
    let reloads = bindings.filterIt(it.command == "triad-reload")
    check reloads.len == 1
    check reloads[0].key == "r"
    check reloads[0].modifiers == 12'u32
    check reloads[0].bypassShortcutsInhibit
    check bindings.allIt(it.command != "reload-config")

  test "Default parser bindings mirror Mango scratchpad chords":
    let bindings = defaultKeyBindings()

    check bindings.anyIt(
      it.key == "s" and it.modifiers == Super and it.command == "move-to-scratchpad"
    )
    check bindings.anyIt(
      it.key == "s" and it.modifiers == Super + Alt and it.command == "toggle-scratchpad"
    )
    check bindings.anyIt(
      it.key == "s" and it.modifiers == Super + Shift and
        it.command == "restore-scratchpad"
    )
    check bindings.anyIt(
      it.key == "b" and it.modifiers == Super + Shift and it.command == "minimize"
    )
    check bindings.anyIt(
      it.key == "b" and it.modifiers == Super + Alt and it.command == "restore-minimized"
    )

  test "Default parser bindings expose the layout strip":
    let bindings = defaultKeyBindings()

    check bindings.anyIt(
      it.key == "1" and it.modifiers == Super + Alt and it.command == "scroller"
    )
    check bindings.anyIt(
      it.key == "2" and it.modifiers == Super + Alt and it.command == "notion"
    )
    check bindings.anyIt(
      it.key == "3" and it.modifiers == Super + Alt and it.command == "dwindle"
    )
    check bindings.anyIt(
      it.key == "7" and it.modifiers == Super + Alt and it.command == "i3"
    )

  test "Strict config load rejects invalid KDL":
    let path = getCurrentDir() / "test_invalid_reload.kdl"
    writeFile(path, "layout { gaps ")
    let loaded = loadConfigStrict(path)
    removeFile(path)

    check not loaded.ok
    check loaded.error.len > 0

  test "Strict config load accepts supported output rule fields":
    let loaded = loadStrictConfigContent(
      """
output "DP-1" {
  mirror "eDP-1"
  focus-at-startup
  workspaces 1 2 2
  mode 2560 1440 120
  scale 1.25
  position -1920 0
  transform "flipped-90"
  adaptive-sync #true
}
output "desc:Dell U2720Q" {
  mode "highrr"
  scale "auto"
  position "auto-center-right"
  transform 5
  disabled #false
  vrr 2
  reserved_area top=10 right=20 bottom=30 left=40
}
output "" {
  mode "preferred"
  position "auto"
}
output {
  layout {
    row "DP-4" align="center"
    row "DP-3" "DP-2" "DP-1"
  }
  monitor "DP-3" {
    mode "1920x1080@60"
    enabled #true
  }
  default {
    scale "auto"
  }
}
""",
      "valid-output",
    )

    check loaded.ok
    check loaded.config.outputRules.len == 5
    check loaded.config.outputRules[0].mirrorSet
    check loaded.config.outputRules[0].mirrorSource == "eDP-1"
    check loaded.config.outputRules[0].workspaceSlots == @[1'u32, 2'u32]
    check loaded.config.outputRules[1].modeKind == OutputModeKind.OutputModeHighRr
    check loaded.config.outputRules[1].scaleAuto
    check loaded.config.outputRules[1].positionKind ==
      OutputPositionKind.OutputPositionAutoCenterRight
    check loaded.config.outputRules[1].enabledSet
    check loaded.config.outputRules[1].enabled
    check loaded.config.outputRules[1].adaptiveSync
    check loaded.config.outputRules[1].reservedLeft == 40
    check loaded.config.outputRules[2].target.len == 0
    check loaded.config.outputRules[3].target == "DP-3"
    check loaded.config.outputRules[4].target.len == 0
    check loaded.config.outputRules[4].scaleAuto
    check loaded.config.outputLayoutRows.len == 2
    check loaded.config.outputLayoutRows[0].targets == @["DP-4"]
    check loaded.config.outputLayoutRows[0].align == OutputLayoutRowAlign.Center
    check loaded.config.outputLayoutRows[1].targets == @["DP-3", "DP-2", "DP-1"]

    let state = initRuntimeStateFromConfig(loaded.config)
    check state.model.outputRules[0].mirrorSet
    check state.model.outputRules[0].mirrorSource == "eDP-1"

    let shorthand = loadStrictConfigContent(
      """
output {
  layout "DP-3" "DP-2" "DP-1"
}
""", "valid-output-layout-shorthand",
    )
    check shorthand.ok
    check shorthand.config.outputLayoutRows.len == 1
    check shorthand.config.outputLayoutRows[0].targets == @["DP-3", "DP-2", "DP-1"]

  test "Strict config load accepts theme accent":
    let loaded = loadStrictConfigContent(
      """
theme {
  accent-color "#112233"
}
""", "theme-accent",
    )

    check loaded.ok
    check loaded.config.theme.accentColorSet
    check loaded.config.theme.accentColor == 0x112233ff'u32
    check loaded.config.layout.focusedBorderColor == 0x112233ff'u32

  test "Strict config load rejects unknown theme fields":
    let loaded = loadStrictConfigContent(
      """
theme {
  accent "#112233"
}
""", "theme-unknown",
    )

    check not loaded.ok
    check loaded.error.contains("unknown field")

  test "Strict config load rejects invalid output rule fields":
    let cases = @[
      (
        name: "missing-target",
        content: """
output {
  mode 1920 1080 60
}
""",
        needle: "output[0]: unknown grouped output child \"mode\"",
      ),
      (
        name: "bad-target-type",
        content: """
output 1 {
  mode 1920 1080 60
}
""",
        needle: "output[0]: output target must be a string",
      ),
      (
        name: "bad-group-monitor-target",
        content: """
output {
  monitor 1 {
    mode "preferred"
  }
}
""",
        needle: "output[0]: monitor[0]: output target must be a string",
      ),
      (
        name: "group-unknown-child",
        content: """
output {
  screen "DP-1" {
    mode "preferred"
  }
}
""",
        needle: "output[0]: unknown grouped output child \"screen\"",
      ),
      (
        name: "duplicate-group-default",
        content: """
output {
  default {
    scale "auto"
  }
  default {
    mode "preferred"
  }
}
""",
        needle: "output[0]: default output rule is duplicated",
      ),
      (
        name: "bad-mirror",
        content: """
output "DP-1" {
  mirror ""
}
""",
        needle: "output \"DP-1\" mirror: expected one non-empty output target",
      ),
      (
        name: "self-mirror",
        content: """
output "DP-1" {
  mirror "DP-1"
}
""",
        needle: "output \"DP-1\" mirror: an output cannot mirror itself",
      ),
      (
        name: "fallback-mirror",
        content: """
output "" {
  mirror "eDP-1"
}
""",
        needle: "output \"\" mirror: fallback output rules cannot mirror",
      ),
      (
        name: "unknown-field",
        content: """
output "DP-1" {
  mystery "right"
}
""",
        needle: "output \"DP-1\" mystery: unknown field",
      ),
      (
        name: "fallback-workspace",
        content: """
output "" {
  workspaces 1
}
""",
        needle: "output \"\" workspaces: fallback output rules cannot set",
      ),
      (
        name: "contradictory-enabled",
        content: """
output "DP-1" {
  enabled #true
  disabled #true
}
""",
        needle: "output \"DP-1\" enabled: enabled and disabled fields request",
      ),
      (
        name: "unsupported-hyprland-field",
        content: """
output "DP-1" {
  auto "right"
}
""",
        needle: "output \"DP-1\" auto: field is not supported",
      ),
      (
        name: "bad-mode",
        content: """
output "DP-1" {
  mode 1920 1080
}
""",
        needle: "output \"DP-1\" mode: expected 1 or 3 argument",
      ),
      (
        name: "bad-scale",
        content: """
output "DP-1" {
  scale "bogus"
}
""",
        needle: "output \"DP-1\" scale: expected a numeric scale or auto",
      ),
      (
        name: "bad-position",
        content: """
output "DP-1" {
  position "middle"
}
""",
        needle: "output \"DP-1\" position: expected XxY",
      ),
      (
        name: "duplicate-layout",
        content: """
output {
  layout "DP-1"
  layout "DP-2"
}
""",
        needle: "output[0]: layout is duplicated",
      ),
      (
        name: "duplicate-layout-target",
        content: """
output {
  layout {
    row "DP-1" "DP-1"
  }
}
""",
        needle: "output[0] layout row[0]: duplicate output target \"DP-1\"",
      ),
      (
        name: "bad-layout-align",
        content: """
output {
  layout {
    row "DP-1" align="middle"
  }
}
""",
        needle: "output[0] layout row[0] align: expected left, center, or right",
      ),
      (
        name: "layout-position-conflict",
        content: """
output {
  layout "DP-1"
  monitor "DP-1" {
    position "0x0"
  }
}
""",
        needle:
          "output \"DP-1\" position: cannot be set for an output listed in output layout",
      ),
      (
        name: "bad-transform",
        content: """
output "DP-1" {
  transform "inverted"
}
""",
        needle: "output \"DP-1\" transform: expected one of",
      ),
      (
        name: "bad-adaptive-sync",
        content: """
output "DP-1" {
  adaptive-sync "true"
}
""",
        needle: "output \"DP-1\" adaptive-sync: expected a bool value",
      ),
      (
        name: "bad-workspace",
        content: """
output "DP-1" {
  workspaces 1 -2
}
""",
        needle: "output \"DP-1\" workspaces: workspace ids must be positive",
      ),
      (
        name: "bad-reserved-area",
        content: """
output "DP-1" {
  reserved_area top=-1
}
""",
        needle:
          "output \"DP-1\" reserved_area: reserved area values must be non-negative",
      ),
    ]

    for testCase in cases:
      let loaded = loadStrictConfigContent(testCase.content, testCase.name)
      check not loaded.ok
      check loaded.error.contains(testCase.needle)

  test "Configured reserved area is additive over live usable output area":
    var state = initRuntimeStateFromConfig(
      Config(
        outputRules: @[
          OutputRule(
            target: "HDMI-A-1",
            reservedAreaSet: true,
            reservedTop: 10,
            reservedRight: 20,
            reservedBottom: 30,
            reservedLeft: 40,
          )
        ]
      )
    )

    discard state.applyRuntimeUpdate(
      Msg(kind: MsgKind.WlOutputDimensions, outputId: 1, width: 1000, height: 700)
    )
    discard state.applyRuntimeUpdate(
      Msg(kind: MsgKind.WlOutputName, nameOutputId: 1, outputName: "HDMI-A-1")
    )
    discard state.applyRuntimeUpdate(
      Msg(
        kind: MsgKind.WlOutputUsable,
        usableOutputId: 1,
        usableX: 0,
        usableY: 24,
        usableW: 1000,
        usableH: 676,
      )
    )

    var model = state.model
    let outputId = model.outputForExternal(ExternalOutputId(1))
    let output = model.outputData(outputId).get()
    check output.baseUsableY == 24
    check output.usableX == 40
    check output.usableY == 34
    check output.usableW == 940
    check output.usableH == 636

    model.applyConfig(Config())
    let restored = model.outputData(outputId).get()
    check restored.usableX == 0
    check restored.usableY == 24
    check restored.usableW == 1000
    check restored.usableH == 676

  test "Strict config load rejects invalid window rule regex":
    let path = getCurrentDir() / "test_invalid_window_rule_regex.kdl"
    writeFile(
      path,
      """
window-rule {
  match app-id="["
  open-floating #true
}
""",
    )
    let loaded = loadConfigStrict(path)
    removeFile(path)

    check not loaded.ok
    check loaded.error.contains("window-rule[0].match[0] app-id")

  test "Strict config load accepts shipped and fallback configs":
    let shipped = loadConfigStrict(getCurrentDir() / "config.default.kdl")
    check shipped.ok

    let fallback = loadStrictConfigContent(FallbackConfigContent, "fallback-config")
    check fallback.ok

    for example in walkFiles(getCurrentDir() / "examples" / "config" / "*.kdl"):
      let loaded = loadConfigStrict(example)
      if not loaded.ok:
        echo example, ": ", loaded.error
      check loaded.ok

  test "Startup config load uses built-in fallback after strict validation failure":
    let path =
      getTempDir() / ("triad-startup-invalid-" & $getCurrentProcessId() & ".kdl")
    writeFile(
      path,
      """
terminal {
  command "custom-terminal"
}

bindings {
  bind "Super+t" "spawn custom-terminal"
}

window-rule {
  match app-id="["
  open-floating #true
}
""",
    )

    var daemon = initTriadDaemon()
    daemon.setupConfig(path)
    let loaded = daemon.loadStartupConfig()

    check loaded.usedFallback
    check loaded.error.contains("window-rule[0].match[0] app-id")
    check daemon.configWatchPaths == @[path.absoluteConfigPath()]
    check loaded.config.commandForBinding("t", Super) == "spawn-terminal"
    check loaded.config.terminal.command != @["custom-terminal"]

    removeFile(path)

  test "Startup config load prefers the last good config and watches every file":
    let dir = getTempDir() / ("triad-startup-last-good-" & $getCurrentProcessId())
    createDir(dir)
    let root = dir / "config.kdl"
    let binds = dir / "binds.kdl"
    let cache = dir / "state" / "last-good-config.kdl"
    writeFile(root, "include \"binds.kdl\"\n")
    writeFile(binds, "bindings {\n  bind \"Super+x\" \"close-window\"\n}\n")

    var daemon = initTriadDaemon()
    daemon.lastGoodConfigPath = cache
    daemon.setupConfig(root)
    let good = daemon.loadStartupConfig()
    check good.source == StartupConfigSource.User
    check fileExists(cache)
    check loadConfigStrict(cache).ok

    writeFile(binds, "bindings {\n  bind \"Win+x\" \"close-window\"\n}\n")
    let broken = daemon.loadStartupConfig()
    check broken.source == StartupConfigSource.LastGood
    check broken.usedFallback
    check broken.config.commandForBinding("x", Super) == "close-window"
    check broken.issues.len == 1
    check broken.issues[0].file == binds
    check daemon.configWatchPaths.contains(binds)
    check broken.source.startupConfigErrorTitle().contains("last good")

    removeFile(cache)
    let builtin = daemon.loadStartupConfig()
    check builtin.source == StartupConfigSource.Builtin
    removeDir(dir)

  test "Startup config load falls back when required include is missing":
    let dir = getTempDir() / ("triad-startup-missing-include-" & $getCurrentProcessId())
    createDir(dir)
    let root = dir / "root.kdl"
    writeFile(root, "include \"missing.kdl\"\n")

    var daemon = initTriadDaemon()
    daemon.setupConfig(root)
    let loaded = daemon.loadStartupConfig()

    check loaded.usedFallback
    check loaded.error.contains("included config not found")
    check daemon.configWatchPaths == @[root.absoluteConfigPath()]
    check loaded.config.commandForBinding("Delete", Ctrl + Alt) == "exit-session"

    removeFile(root)
    removeDir(dir)

  test "Startup setup creates fallback config when path is absent":
    let dir = getTempDir() / ("triad-startup-absent-config-" & $getCurrentProcessId())
    createDir(dir)
    let configPath = dir / "config.kdl"

    var daemon = initTriadDaemon()
    daemon.setupConfig(configPath)
    let loaded = daemon.loadStartupConfig()

    check fileExists(configPath)
    check not loaded.usedFallback
    check daemon.configWatchPaths == @[configPath.absoluteConfigPath()]
    check loaded.config.commandForBinding("Delete", Ctrl + Alt) == "exit-session"

    removeFile(configPath)
    removeDir(dir)

  test "Startup setup preserves broken config symlink and falls back":
    let dir = getTempDir() / ("triad-startup-broken-link-" & $getCurrentProcessId())
    createDir(dir)
    let configPath = dir / "config.kdl"
    let missingTarget = dir / "missing" / "config.kdl"
    createSymlink(missingTarget, configPath)

    var daemon = initTriadDaemon()
    daemon.setupConfig(configPath)
    let loaded = daemon.loadStartupConfig()

    check symlinkExists(configPath)
    check not fileExists(configPath)
    check loaded.usedFallback
    check daemon.configWatchPaths == @[configPath.absoluteConfigPath()]
    check loaded.config.commandForBinding("r", Ctrl + Alt) == "triad-reload"

    removeFile(configPath)
    removeDir(dir)

  test "Config includes merge in place and root settings can override":
    let dir = getTempDir() / ("triad-config-include-" & $getCurrentProcessId())
    createDir(dir)
    let included = dir / "base.kdl"
    let root = dir / "root.kdl"
    writeFile(
      included,
      """
layout {
  gaps 8
}

workspaces {
  default-count 5
}
""",
    )
    writeFile(
      root,
      """
include "base.kdl"

layout {
  gaps 24
}
""",
    )

    let loaded = loadConfigStrict(root)
    check loaded.ok
    check loaded.config.layout.gaps == 24
    check loaded.config.workspaces.defaultCount == 5
    check loaded.configPaths ==
      @[root.absoluteConfigPath(), included.absoluteConfigPath()]

    removeFile(root)
    removeFile(included)
    removeDir(dir)

  test "Config includes register bindings from nested files":
    let dir = getTempDir() / ("triad-config-bind-include-" & $getCurrentProcessId())
    let configDir = dir / "config"
    createDir(configDir)
    let included = configDir / "keybinds.kdl"
    let root = dir / "root.kdl"
    writeFile(
      included,
      """
bindings {
  bind "Super+Return" "spawn foot"
}
""",
    )
    writeFile(root, "include \"config/keybinds.kdl\"\n")

    let loaded = loadConfigStrict(root)
    check loaded.ok
    check loaded.config.commandForBinding("Return", Super) == "spawn foot"
    check loaded.configPaths ==
      @[root.absoluteConfigPath(), included.absoluteConfigPath()]

    removeFile(root)
    removeFile(included)
    removeDir(configDir)
    removeDir(dir)

  test "Config includes register bindings from multiple files":
    let dir =
      getTempDir() / ("triad-config-multi-bind-include-" & $getCurrentProcessId())
    let configDir = dir / "config"
    createDir(configDir)
    let first = configDir / "base-keybinds.kdl"
    let second = configDir / "app-keybinds.kdl"
    let root = dir / "root.kdl"
    writeFile(
      first,
      """
bindings {
  bind "Super+Return" "spawn foot"
}
""",
    )
    writeFile(
      second,
      """
bindings {
  bind "Super+Space" "spawn fuzzel"
}
""",
    )
    writeFile(
      root,
      """
include "config/base-keybinds.kdl"
include "config/app-keybinds.kdl"
""",
    )

    let loaded = loadConfigStrict(root)
    check loaded.ok
    check loaded.config.commandForBinding("Return", Super) == "spawn foot"
    check loaded.config.commandForBinding("Space", Super) == "spawn fuzzel"
    check loaded.configPaths ==
      @[
        root.absoluteConfigPath(),
        first.absoluteConfigPath(),
        second.absoluteConfigPath(),
      ]

    removeFile(root)
    removeFile(first)
    removeFile(second)
    removeDir(configDir)
    removeDir(dir)

  test "Strict config load rejects misspelled include directive":
    let dir = getTempDir() / ("triad-config-include-typo-" & $getCurrentProcessId())
    let configDir = dir / "config"
    createDir(configDir)
    let included = configDir / "keybinds.kdl"
    let root = dir / "root.kdl"
    writeFile(
      included,
      """
bindings {
  bind "Super+Return" "spawn foot"
}
""",
    )
    writeFile(root, "incude \"config/keybinds.kdl\"\n")

    let loaded = loadConfigStrict(root)
    check not loaded.ok
    check loaded.issues[0].message ==
      "unknown top-level config node \"incude\"; did you mean \"include\"?"

    removeFile(root)
    removeFile(included)
    removeDir(configDir)
    removeDir(dir)

  test "Strict config load suggests nearest top-level config node":
    let loaded = loadStrictConfigContent(
      """
bindngs {
  bind "Super+Return" "spawn foot"
}
""",
      "unknown-top-level-suggestion",
    )

    check not loaded.ok
    check loaded.issues[0].message ==
      "unknown top-level config node \"bindngs\"; did you mean \"bindings\"?"

  test "Strict config load rejects unknown binding modifiers":
    let cases = @[
      ("Win+q", "unknown modifier \"Win\"; did you mean \"Super\"?"),
      ("Mod+q", "unknown modifier \"Mod\"; did you mean \"Super\"?"),
      ("Supr+q", "unknown modifier \"Supr\"; did you mean \"Super\"?"),
      ("Sihft+q", "unknown modifier \"Sihft\"; did you mean \"Shift\"?"),
      ("Banana+q", "unknown modifier \"Banana\""),
    ]
    for (spec, message) in cases:
      let loaded = loadStrictConfigContent(
        "bindings {\n  bind \"" & spec & "\" \"close-window\"\n}\n", "unknown-modifier"
      )
      check not loaded.ok
      check loaded.issues[0].message == "bindings.bind[0] \"" & spec & "\": " & message

  test "Strict config load rejects unknown modifiers in scoped and pointer binds":
    let loaded = loadStrictConfigContent(
      """
bindings {
  layout "i3" {
    bind "Cmd+e" "split-tree-layout-toggle-split"
  }
  pointer-bind "Meta+left" "move"
}
""",
      "unknown-modifier-scoped",
    )
    check not loaded.ok
    check loaded.error.contains("bindings.layout[0].bind[0] \"Cmd+e\"")
    check loaded.error.contains("bindings.pointer-bind[1] \"Meta+left\"")

  test "Lenient config load drops binds with unknown modifiers":
    let path =
      getTempDir() / ("triad-lenient-modifier-" & $getCurrentProcessId() & ".kdl")
    writeFile(
      path,
      """
bindings {
  bind "Win+q" "close-window"
  bind "Super+t" "spawn-terminal"
}
""",
    )
    let config = loadConfig(path)
    removeFile(path)
    check not config.keyBindings.anyIt(it.command == "close-window")
    check config.keyBindings.anyIt(it.key == "t" and it.modifiers == 64'u32)

  test "Key spec reports unknown modifiers":
    check parseKeySpec("Super+q").error == ""
    check parseKeySpec("super+SHIFT+q").error == ""
    check parseKeySpec("Win+q").error.startsWith("unknown modifier \"Win\"")

  test "Strict config load checks what binds mean":
    let cases = @[
      (
        "bind \"Super+Enterr\" \"close-window\"",
        "bindings.bind[0] \"Super+Enterr\": unknown key \"Enterr\"; did you mean \"Enter\"?",
      ),
      (
        "bind \"Super+q\" \"close-windw\"",
        "bindings.bind[0] \"Super+q\": unknown command \"close-windw\"; did you mean \"close-window\"?",
      ),
      (
        "bind \"Super+1\" \"focus-workspace two\"",
        "bindings.bind[0] \"Super+1\": invalid arguments for \"focus-workspace\": \"focus-workspace two\"",
      ),
      (
        "bind \"Super+q\" \"close-window\" mode=\"overveiw\"",
        "bindings.bind[0].mode: unknown mode \"overveiw\"; did you mean \"overview\"?",
      ),
      (
        "bind \"Super+q\" \"close-window\" on-release=\"yes\"",
        "bindings.bind[0].on-release: expected #true or #false",
      ),
      (
        "bind \"Super+\" \"close-window\"",
        "bindings.bind[0] \"Super+\": missing key name after the last \"+\"",
      ),
      (
        "pointer-bind \"Super+lft\" \"move\"",
        "bindings.pointer-bind[0] \"Super+lft\": unknown mouse button \"lft\"",
      ),
    ]
    for (line, message) in cases:
      let loaded =
        loadStrictConfigContent("bindings {\n  " & line & "\n}\n", "bind-meaning")
      check not loaded.ok
      check loaded.issues.len == 1
      if loaded.issues.len == 1:
        check loaded.issues[0].message == message
        check loaded.issues[0].line == 2
        check loaded.issues[0].col == 3

  test "Strict config load checks bind layout scopes":
    let typo = loadStrictConfigContent(
      """
bindings {
  layout "scroler" {
    bind "Super+e" "close-window"
  }
}
""",
      "layout-scope-typo",
    )
    check not typo.ok
    check typo.issues.len == 1
    check typo.issues[0].line == 2
    check typo.issues[0].message ==
      "bindings.layout[0] \"scroler\": unknown layout \"scroler\"; did you mean \"scroller\"?"

    let undeclared = loadStrictConfigContent(
      "bindings {\n  layout \"mything\" {\n    bind \"Super+e\" \"close-window\"\n  }\n}\n",
      "layout-scope-undeclared",
    )
    check not undeclared.ok
    check undeclared.issues[0].message.endsWith(
      "declare a Janet layout with janet { layout \"mything\" }"
    )

    let accepted = loadStrictConfigContent(
      """
janet {
  layout "mything"
}
bindings {
  layout "mything" { bind "Super+e" "close-window"; }
  layout "scroller" { bind "Super+e" "close-window"; }
  layout "i3" { bind "Super+e" "close-window"; }
  layout "split-tree" { bind "Super+w" "close-window"; }
  layout "notion" { bind "Super+e" "close-window"; }
  layout "dwindle" { bind "Super+e" "close-window"; }
  layout "tile" { bind "Super+e" "close-window"; }
}
""",
      "layout-scope-known",
    )
    if not accepted.ok:
      echo accepted.error
    check accepted.ok

  test "Strict config load accepts xkb key names":
    let loaded = loadStrictConfigContent(
      """
bindings {
  bind "Super+F1" "toggle-hotkey-overlay"
  bind "XF86AudioPlay" "spawn playerctl play-pause"
  bind "Super+KP_Enter" "spawn-terminal"
}
""",
      "xkb-key-names",
    )
    check loaded.ok
    check loaded.config.keyBindings.anyIt(it.key == "F1" and it.keySym == 0xffbe'u32)

  test "Strict config load reports every problem with its line":
    let loaded = loadStrictConfigContent(
      """
bindings {
  bind "Win+q" "close-window"
  bind "Super+t" "spawn-terminal"
  bind "Super+Enterr" "spawn-terminal"
}
lyout {
  gaps 8
}
""",
      "many-problems",
    )
    check not loaded.ok
    check loaded.issues.len == 3
    check loaded.issues.mapIt(it.line) == @[2, 4, 6]
    check loaded.error.splitLines().len == 3
    check loaded.error.splitLines()[0].contains(".kdl:2:3: bindings.bind[0]")

  test "Strict config load rejects duplicate binds, aliases included":
    let loaded = loadStrictConfigContent(
      """
bindings {
  bind "Super+Return" "spawn-terminal"
  bind "Mod4+Enter" "close-window"
  bind "Super+Return" "close-window" mode="overview"
}
""",
      "duplicate-binds",
    )
    check not loaded.ok
    check loaded.issues.len == 1
    check loaded.issues[0].line == 3
    check loaded.issues[0].message.contains("key already bound at ")
    check loaded.issues[0].message.endsWith(".kdl:2")

  test "Key sequences split on commas that follow a key":
    check splitKeySequence("Super+s,w") == @["Super+s", "w"]
    check splitKeySequence("Super+,") == @["Super+,"]
    check splitKeySequence("Super+,,w") == @["Super+,", "w"]
    check splitKeySequence("Super+s,,") == @["Super+s", ","]
    check splitKeySequence("Super+s, Shift+w") == @["Super+s", "Shift+w"]
    check splitKeySequence("Super+s,") == @["Super+s", ""]
    check parseKeySequence("Super+s,")[1].error.contains("write \"Comma\"")

  test "Strict config load accepts the key sequences from issue 18":
    let loaded = loadStrictConfigContent(
      """
bindings {
  bind "Super+o,s" "screenshot --clipboard-only"
  bind "Super+o,Shift+s" "screenshot"
  bind "Super+o,w" "screenshot-window --clipboard-only"
  bind "Super+o,Shift+w" "screenshot-window"
  bind "Super+o,x,y" "close-window"
  bind "Super+," "adjust-master-ratio -0.05"
}
""",
      "key-sequences",
    )
    if not loaded.ok:
      echo loaded.error
    check loaded.ok
    let window = loaded.config.keyBindings.filterIt(it.command == "screenshot-window")
    check window.len == 1
    check window[0].prefix.len == 1
    check window[0].prefix[0].key == "o"
    check window[0].prefix[0].modifiers == 64'u32
    check window[0].key == "w"
    check window[0].modifiers == 1'u32
    check loaded.config.keyBindings.anyIt(
      it.command == "close-window" and it.prefix.len == 2
    )
    check loaded.config.keyBindings.anyIt(it.key == "," and it.prefix.len == 0)
    check loaded.config.keySequence.timeoutMs == 2000
    check loaded.config.keySequence.hint

  test "Strict config load rejects key sequences that collide":
    let prefixBound = loadStrictConfigContent(
      """
bindings {
  bind "Super+s" "move-to-scratchpad"
  bind "Super+s,w" "screenshot-window"
}
""",
      "sequence-prefix-bound",
    )
    check not prefixBound.ok
    check prefixBound.issues.len == 1
    check prefixBound.issues[0].line == 3
    check prefixBound.issues[0].message.contains("\"Super+s\" is bound at ")
    check prefixBound.issues[0].message.contains("can't also start a key sequence")

    let boundAfter = loadStrictConfigContent(
      """
bindings {
  bind "Super+o,x" "close-window"
  bind "Super+o,x,y" "spawn-terminal"
  bind "Mod4+o,x" "spawn-terminal"
}
""",
      "sequence-prefix-after",
    )
    check not boundAfter.ok
    check boundAfter.issues.mapIt(it.line) == @[3, 4]
    check boundAfter.issues[0].message.contains("can't also start a key sequence")
    check boundAfter.issues[1].message.contains("key already bound at ")

    let shorter = loadStrictConfigContent(
      """
bindings {
  bind "Super+o,x" "close-window"
  bind "Super+o" "spawn-terminal"
}
""",
      "sequence-shorter-after",
    )
    check not shorter.ok
    check shorter.issues[0].message.contains("starts the sequence \"Super+o,x\"")

    let otherMode = loadStrictConfigContent(
      """
bindings {
  bind "Super+o" "spawn-terminal" mode="overview"
  bind "Super+o,x" "close-window"
}
""",
      "sequence-other-mode",
    )
    check otherMode.ok

  test "Strict config load names the bad key of a sequence":
    let loaded = loadStrictConfigContent(
      """
bindings {
  bind "Super+o,Enterr" "spawn-terminal"
  bind "Super+p,Win+x" "close-window"
  bind "Super+o," "close-window"
}
""",
      "sequence-bad-step",
    )
    check not loaded.ok
    check loaded.issues.len == 3
    check loaded.issues[0].message.contains("key 2: unknown key \"Enterr\"")
    check loaded.issues[1].message.contains("key 2: unknown modifier \"Win\"")
    check loaded.issues[2].message.contains("write \"Comma\"")

  test "Strict config load checks the key-sequence block":
    let accepted = loadStrictConfigContent(
      "key-sequence {\n  timeout-ms 0\n  hint #false\n}\n", "key-sequence-block"
    )
    check accepted.ok
    check accepted.config.keySequence.timeoutMs == 0
    check not accepted.config.keySequence.hint

    let flag =
      loadStrictConfigContent("key-sequence {\n  hint\n}\n", "key-sequence-flag")
    check flag.ok
    check flag.config.keySequence.hint

    let tooLong = loadStrictConfigContent(
      "key-sequence {\n  timeout-ms 90000\n}\n", "key-sequence-too-long"
    )
    check not tooLong.ok
    check tooLong.issues[0].message.contains("expected 0 to 60000 milliseconds")

    let typo = loadStrictConfigContent(
      "key-sequence {\n  timout-ms 500\n}\n", "key-sequence-typo"
    )
    check not typo.ok
    check typo.issues[0].message.contains("timeout-ms")

  test "Strict config load points misplaced and split binds home":
    let topLevel =
      loadStrictConfigContent("bind \"Super+q\" \"close-window\"\n", "top-level-bind")
    check not topLevel.ok
    check topLevel.issues[0].message.contains("move it inside a bindings { } block")

    let split = loadStrictConfigContent(
      "bindings {\n  bind Super+1 focus-workspace 1\n}\n", "split-bind"
    )
    check not split.ok
    check split.issues[0].message.contains("quote the command")

  test "Strict config load names the included file for its errors":
    let dir = getTempDir() / ("triad-config-include-error-" & $getCurrentProcessId())
    createDir(dir)
    let mainPath = dir / "config.kdl"
    let bindsPath = dir / "binds.kdl"
    writeFile(mainPath, "include \"binds.kdl\"\ninclude \"missing.kdl\"\n")
    writeFile(bindsPath, "bindings {\n  bind \"Super+q\" \"close-window\"\n}\n")
    let missing = loadConfigStrict(mainPath)
    check not missing.ok
    check missing.issues[0].file == mainPath
    check missing.issues[0].line == 2
    check missing.configPaths.contains(bindsPath)

    writeFile(mainPath, "include \"binds.kdl\"\n")
    writeFile(
      bindsPath, "bindings {\n  bind \"Super+q\" \"close-window\" on-release=true\n}\n"
    )
    let broken = loadConfigStrict(mainPath)
    check not broken.ok
    check broken.issues[0].file == bindsPath
    check broken.issues[0].line == 2
    check broken.issues[0].detail.contains("binds.kdl:2:")
    check broken.issues[0].message.endsWith("; KDL 2 booleans are #true and #false")
    removeDir(dir)

  test "Strict config load omits distant top-level config suggestions":
    let loaded = loadStrictConfigContent(
      """
totally-custom {
  value #true
}
""", "unknown-top-level-no-suggestion",
    )

    check not loaded.ok
    check loaded.issues[0].message == "unknown top-level config node \"totally-custom\""

  test "Strict config load rejects malformed fields inside known blocks":
    let cases = @[
      (
        name: "layout-child-typo",
        content: """
layout {
  gap 8
}
""",
        needle: "layout: unknown field \"gap\"; did you mean \"gaps\"?",
      ),
      (
        name: "binding-child-typo",
        content: """
bindings {
  bnd "Super+Return" "spawn foot"
}
""",
        needle: "bindings: unknown field \"bnd\"; did you mean \"bind\"?",
      ),
      (
        name: "binding-missing-command",
        content: """
bindings {
  bind "Super+Return"
}
""",
        needle: "bindings.bind[0]: expected 2 argument(s)",
      ),
      (
        name: "input-child-typo",
        content: """
input {
  keybord {
    repeat-rate 40
  }
}
""",
        needle: "input: unknown field \"keybord\"; did you mean \"keyboard\"?",
      ),
      (
        name: "input-nested-child-typo",
        content: """
input {
  keyboard {
    repeet-rate 40
  }
}
""",
        needle:
          "input.keyboard: unknown field \"repeet-rate\"; did you mean \"repeat-rate\"?",
      ),
      (
        name: "window-rule-nested-child-typo",
        content: """
window-rule {
  floating {
    widht 800
  }
}
""",
        needle:
          "window-rule[0].floating: unknown field \"widht\"; did you mean \"width\"?",
      ),
      (
        name: "recent-windows-nested-child-typo",
        content: """
recent-windows {
  binds {
    bnd "Alt+Tab" "recent-window-next"
  }
}
""",
        needle: "recent-windows.binds: unknown field \"bnd\"; did you mean \"bind\"?",
      ),
      (
        name: "shell-profile-child-typo",
        content: """
shells {
  profile "demo" {
    lanuch "waybar"
  }
}
""",
        needle: "shells.profile: unknown field \"lanuch\"; did you mean \"launch\"?",
      ),
      (
        name: "notification-child-typo",
        content: """
config-notification {
  reload-succeded "notify-send" "ok"
}
""",
        needle:
          "config-notification: unknown field \"reload-succeded\"; did you mean \"reload-succeeded\"?",
      ),
    ]

    for testCase in cases:
      let loaded = loadStrictConfigContent(testCase.content, testCase.name)
      check not loaded.ok
      check loaded.issues[0].message == testCase.needle

  test "Optional missing config include is accepted":
    let dir = getTempDir() / ("triad-config-optional-include-" & $getCurrentProcessId())
    createDir(dir)
    let root = dir / "root.kdl"
    writeFile(
      root,
      """
include "missing.kdl" optional=#true

layout {
  gaps 12
}
""",
    )

    let loaded = loadConfigStrict(root)
    check loaded.ok
    check loaded.config.layout.gaps == 12
    check loaded.configPaths == @[root.absoluteConfigPath()]

    removeFile(root)
    removeDir(dir)

  test "Required missing config include is rejected":
    let dir = getTempDir() / ("triad-config-missing-include-" & $getCurrentProcessId())
    createDir(dir)
    let root = dir / "root.kdl"
    writeFile(root, "include \"missing.kdl\"\n")

    let loaded = loadConfigStrict(root)
    check not loaded.ok
    check loaded.error.contains("included config not found")

    removeFile(root)
    removeDir(dir)

  test "Recursive config include is rejected":
    let dir =
      getTempDir() / ("triad-config-recursive-include-" & $getCurrentProcessId())
    createDir(dir)
    let root = dir / "root.kdl"
    let child = dir / "child.kdl"
    writeFile(root, "include \"child.kdl\"\n")
    writeFile(child, "include \"root.kdl\"\n")

    let loaded = loadConfigStrict(root)
    check not loaded.ok
    check loaded.error.contains("recursive config include")

    removeFile(root)
    removeFile(child)
    removeDir(dir)

  test "Text command parser accepts targeted window recovery commands":
    let focus = parseTextCommand("focus-window 42")
    check focus.isSome
    check focus.get().kind == MsgKind.CmdFocusWindowById
    check focus.get().focusWindowId == 42

    let minimizedAlias = parseTextCommand("minimized")
    check minimizedAlias.isSome
    check minimizedAlias.get().kind == MsgKind.CmdMinimize

    let restoreAlias = parseTextCommand("restore_minimized")
    check restoreAlias.isSome
    check restoreAlias.get().kind == MsgKind.CmdRestoreMinimized

    let close = parseTextCommand("close-window 43")
    check close.isSome
    check close.get().kind == MsgKind.CmdCloseWindowById
    check close.get().closeWindowId == 43

    let exitFullscreen = parseTextCommand("exit-fullscreen 44")
    check exitFullscreen.isSome
    check exitFullscreen.get().kind == MsgKind.CmdExitFullscreenById
    check exitFullscreen.get().fullscreenWindowId == 44

    let toggleFullscreen = parseTextCommand("toggle-fullscreen 45")
    check toggleFullscreen.isSome
    check toggleFullscreen.get().kind == MsgKind.CmdToggleFullscreenById
    check toggleFullscreen.get().fullscreenWindowId == 45

  test "Text command parser accepts BSP preselection commands":
    let left = parseTextCommand("bsp-preselect-left")
    check left.isSome
    check left.get().kind == MsgKind.CmdBspPreselect
    check left.get().bspPreselectDirection == Direction.DirLeft

    let ratio = parseTextCommand("bsp-preselect-ratio 0.35")
    check ratio.isSome
    check ratio.get().kind == MsgKind.CmdBspPreselectRatio
    check abs(ratio.get().bspPreselectRatio - 0.35'f32) < 0.001'f32

    check parseTextCommand("bsp-preselect-ratio nope").isNone

    let dwindleHorizontal = parseTextCommand("dwindle-split-horizontal")
    check dwindleHorizontal.isSome
    check dwindleHorizontal.get().kind == MsgKind.CmdBspPreselect
    check dwindleHorizontal.get().bspPreselectDirection == Direction.DirRight

    let dwindleVertical = parseTextCommand("dwindle-split-vertical")
    check dwindleVertical.isSome
    check dwindleVertical.get().kind == MsgKind.CmdBspPreselect
    check dwindleVertical.get().bspPreselectDirection == Direction.DirDown

    let focusedToggle = parseTextCommand("toggle-fullscreen")
    check focusedToggle.isSome
    check focusedToggle.get().kind == MsgKind.CmdToggleFullscreen

    let fullscreenWindow = parseTextCommand("fullscreen-window")
    check fullscreenWindow.isSome
    check fullscreenWindow.get().kind == MsgKind.CmdToggleFullscreen

    let maximizeColumn = parseTextCommand("maximize-column")
    check maximizeColumn.isSome
    check maximizeColumn.get().kind == MsgKind.CmdMaximizeColumn

    let maximizeToEdges = parseTextCommand("maximize-window-to-edges")
    check maximizeToEdges.isSome
    check maximizeToEdges.get().kind == MsgKind.CmdToggleMaximized

    let screenshot = parseTextCommand(
      "screenshot-screen --path /tmp/a.png --hide-pointer --no-clipboard"
    )
    check screenshot.isSome
    check screenshot.get().kind == MsgKind.CmdScreenshot
    check screenshot.get().screenshotKind == ScreenshotKind.ShotScreen
    check screenshot.get().screenshotPath == "/tmp/a.png"
    check screenshot.get().screenshotPointerMode == ScreenshotPointerMode.PointerHide
    check screenshot.get().screenshotWriteToDisk
    check not screenshot.get().screenshotCopyToClipboard

    let clipboardOnly = parseTextCommand("screenshot --clipboard-only")
    check clipboardOnly.isSome
    check clipboardOnly.get().screenshotKind == ScreenshotKind.ShotRegion
    check not clipboardOnly.get().screenshotWriteToDisk
    check clipboardOnly.get().screenshotCopyToClipboard

    check parseTextCommand("screenshot --clipboard-only --no-clipboard").isNone
    check parseTextCommand("screenshot --path").isNone

  test "Config reload debouncer coalesces file watcher events":
    var debouncer: ConfigReloadDebouncer
    debouncer.schedule(1000, debounceMs = 200)
    debouncer.schedule(1050, debounceMs = 200)

    check not debouncer.takeDue(1249)
    check debouncer.takeDue(1250)
    check not debouncer.takeDue(1300)
