import std/[json, options, os, osproc, sequtils, strtabs, strutils, tables, unittest]
import ../src/core/app_identity
import ../src/core/[layout_selection_codec, native_layout_codec, triad_state]
import ../src/core/msg
import ../src/daemon/shell_runner
import ../src/daemon/process_handle
import
  ../src/ipc/[
    binding_dispatch, command_help, command_registry, commands, niri_cli, niri_compat,
    niri_shell_compat, shell_overlay, triad_native,
  ]
import ../src/types/[model, runtime_values, shell_snapshot]
import ../src/utils/behavior_log
import ../src/utils/runtime_deadlines

proc settleShellLifecycle(runner: var ShellRunner, model: Model, socketPath: string) =
  let deadline = monotonicMs() + 1000'i64
  while (runner.pendingLaunchActive or runner.stopCommands.len > 0) and
      monotonicMs() < deadline:
    runner.advanceShellLifecycle(model, socketPath, monotonicMs())
    runner.advanceStopCommands(monotonicMs())
    sleep(5)

proc installAppIdentityFixture() =
  let apps =
    getTempDir() / ("triad-compat-apps-" & $getCurrentProcessId()) / "applications"
  if dirExists(apps.parentDir()):
    removeDir(apps.parentDir())
  createDir(apps)
  writeFile(
    apps / "Alacritty.desktop",
    """
[Desktop Entry]
Name=Alacritty
Exec=alacritty
Icon=Alacritty
Categories=System;TerminalEmulator;
""",
  )
  putEnv("XDG_DATA_HOME", apps.parentDir())
  putEnv("XDG_DATA_DIRS", "")

proc snapshotForShell(): ShellSnapshot =
  ShellSnapshot(
    version: 1,
    activeTag: 1,
    activeWorkspaceIdx: 1,
    layoutCycle: @[LayoutMode.Scroller, LayoutMode.Grid, LayoutMode.Monocle],
    keyboardLayoutNames: @["us", "de"],
    keyboardLayoutIndex: 0,
    workspaces: @[
      ShellWorkspace(
        tagId: 1,
        workspaceIdx: 1,
        name: "main",
        layoutMode: LayoutMode.Scroller,
        isActive: true,
        focusedWindow: 10,
        occupied: true,
        outputName: "triad-0",
        columns: @[ShellColumn(idx: 1, widthProportion: 0.5, windows: @[10'u32])],
        masterCount: 1,
        masterSplitRatio: 0.5,
      ),
      ShellWorkspace(
        tagId: 2,
        workspaceIdx: 2,
        name: "web",
        layoutMode: LayoutMode.Grid,
        outputName: "triad-0",
        masterCount: 1,
        masterSplitRatio: 0.5,
      ),
      ShellWorkspace(
        tagId: 3,
        workspaceIdx: 3,
        name: "",
        layoutMode: LayoutMode.Scroller,
        outputName: "triad-0",
        masterCount: 1,
        masterSplitRatio: 0.5,
      ),
    ],
    windows: @[
      ShellWindow(
        id: 10,
        parentId: 9,
        title: "Terminal",
        appId: "Alacritty",
        tagId: some(1'u32),
        workspaceIdx: 1,
        outputName: "triad-0",
        colIdx: 1,
        winIdx: 1,
        isFocused: true,
        widthProportion: 0.5,
        heightProportion: 1.0,
        actualW: 777,
        actualH: 555,
      )
    ],
    outputs: @[
      ShellOutput(
        id: 0,
        name: "triad-0",
        w: 1920,
        h: 1080,
        refreshRate: 144000,
        physicalWidth: 600,
        physicalHeight: 340,
        scale: 2.0,
        transform: 1,
        isPrimary: true,
      )
    ],
  )

proc handleNiriRequest(line: string, snapshot: ShellSnapshot): NiriIpcResult =
  niri_compat.handleNiriRequest(line, snapshot)

proc handleTriadRequest(
    line: string,
    snapshot: ShellSnapshot,
    captureSessions: JsonNode = nil,
    captureSessionsSupported = true,
): TriadIpcResult =
  triad_native.handleTriadRequest(
    line, snapshot, captureSessions, captureSessionsSupported
  )

proc handleTriadAction(action: string, payload: JsonNode): TriadIpcResult =
  var actionPayload =
    %*{"version": TriadIpcVersion, "request": "action", "action": action}
  for key, value in payload:
    actionPayload[key] = value
  handleTriadRequest($(%*{"triad": actionPayload}), snapshotForShell())

proc handleTriadAction(action: string): TriadIpcResult =
  handleTriadAction(action, newJObject())

proc checkTriadActionMatchesText(action, textCommand: string, payload = newJObject()) =
  let actual = handleTriadAction(action, payload)
  let expected = parseTextCommand(textCommand)
  check parseJson(actual.reply)["ok"].getBool()
  check actual.messages.len == 1
  check expected.isSome
  check repr(actual.messages[0]) == repr(expected.get())

proc sampleCommand(
    spec: CommandView
): tuple[action: string, textCommand: string, payload: JsonNode] =
  result.action = spec.name
  result.payload = newJObject()
  case spec.argShape
  of CommandArgShape.NoArgs:
    result.textCommand = spec.name
  of CommandArgShape.OptionalWindowId, CommandArgShape.RequiredWindowId:
    result.textCommand = spec.name & " 42"
    result.payload["id"] = %42
  of CommandArgShape.WindowTagFollow:
    result.textCommand = spec.name & " 42 3 true"
    result.payload["id"] = %42
    result.payload["tag"] = %3
    result.payload["follow"] = %true
  of CommandArgShape.WindowWorkspaceFollow:
    result.textCommand = spec.name & " 42 2 true"
    result.payload["id"] = %42
    result.payload["workspace_idx"] = %2
    result.payload["follow"] = %true
  of CommandArgShape.WindowBool:
    result.textCommand = spec.name & " 42 true"
    result.payload["id"] = %42
    result.payload["value"] = %true
  of CommandArgShape.TagLayout:
    result.textCommand = spec.name & " 3 grid"
    result.payload["tag"] = %3
    result.payload["layout"] = %"grid"
  of CommandArgShape.RequiredTag:
    result.textCommand = spec.name & " 3"
    result.payload["tag"] = %3
  of CommandArgShape.RequiredWorkspaceIdx:
    result.textCommand = spec.name & " 2"
    result.payload["workspace_idx"] = %2
  of CommandArgShape.RequiredName:
    result.textCommand = spec.name & " named scratch"
    result.payload["name"] = %"named scratch"
  of CommandArgShape.RequiredOutput:
    result.textCommand = spec.name & " HDMI-A-1"
    result.payload["output"] = %"HDMI-A-1"
  of CommandArgShape.RequiredFloatDelta:
    result.textCommand = spec.name & " -0.25"
    result.payload["delta"] = %(-0.25)
  of CommandArgShape.RequiredFloatValue:
    result.textCommand = spec.name & " 0.75"
    result.payload["value"] = %0.75
  of CommandArgShape.RequiredIntCount:
    result.textCommand = spec.name & " 2"
    result.payload["count"] = %2
  of CommandArgShape.RequiredIntDelta:
    result.textCommand = spec.name & " -1"
    result.payload["delta"] = %(-1)
  of CommandArgShape.OptionalIntDelta:
    result.textCommand = spec.name & " -1"
    result.payload["delta"] = %(-1)
  of CommandArgShape.MoveDelta:
    result.textCommand = spec.name & " 12 -34"
    result.payload["dx"] = %12
    result.payload["dy"] = %(-34)
  of CommandArgShape.ResizeDelta:
    result.textCommand = spec.name & " 12 -34"
    result.payload["dw"] = %12
    result.payload["dh"] = %(-34)
  of CommandArgShape.RecentAdvance:
    result.textCommand = spec.name & " --scope output --filter app-id"
    result.payload["scope"] = %"output"
    result.payload["filter"] = %"app-id"
  of CommandArgShape.RecentScope:
    result.textCommand = spec.name & " workspace"
    result.payload["scope"] = %"workspace"
  of CommandArgShape.SpawnArgv:
    result.textCommand = spec.name & " sh -lc echo"
    result.payload["argv"] = %*["sh", "-lc", "echo"]
  of CommandArgShape.SplitTreeModeList:
    result.textCommand = spec.name & " splith stacking"
    result.payload["argv"] = %*["splith", "stacking"]
  of CommandArgShape.OptionalFloatDelta:
    result.textCommand = spec.name & " 0.05"
    result.payload["delta"] = %0.05
  of CommandArgShape.KeyboardLayoutTarget:
    result.textCommand = spec.name & " next"
    result.payload["layout"] = %"next"
  of CommandArgShape.WarpPointer:
    result.textCommand = spec.name & " 12 34"
    result.payload["x"] = %12
    result.payload["y"] = %34
  of CommandArgShape.Screenshot:
    result.textCommand =
      spec.name & " --path /tmp/triad.png --show-pointer --clipboard-only"
    result.payload["path"] = %"/tmp/triad.png"
    result.payload["show_pointer"] = %true
    result.payload["write_to_disk"] = %false
    result.payload["copy_to_clipboard"] = %true

proc writeFakeRecoveringShell(
    tmp: string
): tuple[fakeShell: string, logPath: string, statePath: string] =
  result.fakeShell = tmp / "fake-shell"
  result.logPath = tmp / "calls.log"
  result.statePath = tmp / "state"
  writeFile(
    result.fakeShell,
    """
#!/bin/sh
printf '%s\n' "$*" >> "$TRIAD_FAKE_SHELL_LOG"
if [ "$1" = "stop" ]; then
  exit 0
fi
count=0
if [ -f "$TRIAD_FAKE_SHELL_STATE" ]; then
  count="$(cat "$TRIAD_FAKE_SHELL_STATE")"
fi
count=$((count + 1))
printf '%s\n' "$count" > "$TRIAD_FAKE_SHELL_STATE"
handoffs="${TRIAD_FAKE_SHELL_HANDOFFS:-0}"
if [ "$count" -le "$handoffs" ]; then
  exit 0
fi
sleep 30
""",
  )
  setFilePermissions(result.fakeShell, {fpUserRead, fpUserWrite, fpUserExec})

proc singleShellModel(
    launch: seq[string], stop: seq[string] = @[], enabled = true, niriCompat = false
): Model =
  Model(
    shells: ShellsConfig(
      configured: true,
      enabled: enabled,
      active: "test-shell",
      profiles: @[
        ShellProfileConfig(
          name: "test-shell", launch: launch, stop: stop, niriCompat: niriCompat
        )
      ],
    )
  )

suite "Shell compatibility contracts":
  setup:
    installAppIdentityFixture()

  test "Niri workspace, window, and output reads use shell snapshots":
    let snapshot = snapshotForShell()
    let workspaces =
      parseJson(handleNiriRequest("\"Workspaces\"", snapshot).reply)["Ok"]["Workspaces"]
    check workspaces.len == 1
    check workspaces[0]["id"].getInt() == 1
    check workspaces[0]["idx"].getInt() == 1
    check workspaces[0]["name"].getStr() == "main"
    check workspaces[0]["output"].getStr() == "triad-0"
    check workspaces[0]["active_window_id"].getInt() == 10
    check not workspaces.getElems().anyIt(it["id"].getInt() == 2)
    check not workspaces.getElems().anyIt(it["id"].getInt() == 3)

    let windows =
      parseJson(handleNiriRequest("\"Windows\"", snapshot).reply)["Ok"]["Windows"]
    check windows.len == 1
    check windows[0]["id"].getInt() == 10
    check windows[0]["app_id"].getStr() == "Alacritty"
    check not windows[0].hasKey("raw_app_id")
    check windows[0]["layout"]["window_size"][0].getInt() == 777
    check windows[0]["layout"]["window_size"][1].getInt() == 555

    let outputs =
      parseJson(handleNiriRequest("\"Outputs\"", snapshot).reply)["Ok"]["Outputs"]
    check outputs.hasKey("triad-0")
    check outputs["triad-0"]["physical_size"].kind == JArray
    check outputs["triad-0"]["physical_size"].len == 2
    check outputs["triad-0"]["logical"]["width"].getInt() == 1920
    check outputs["triad-0"]["logical"]["height"].getInt() == 1080
    check outputs["triad-0"]["refresh_rate"].getInt() == 144000

    let keyboardLayouts = parseJson(
      handleNiriRequest("\"KeyboardLayouts\"", snapshot).reply
    )["Ok"]["KeyboardLayouts"]
    check keyboardLayouts["names"].len == 2
    check keyboardLayouts["names"][0].getStr() == "us"
    check keyboardLayouts["current_idx"].getInt() == 0

    let casts = parseJson(handleNiriRequest("\"Casts\"", snapshot).reply)["Ok"]["Casts"]
    check casts.len == 0

  test "Niri focused window prefers active workspace focus":
    var snapshot = snapshotForShell()
    snapshot.workspaces[0].isActive = false
    snapshot.workspaces[1].isActive = true
    snapshot.activeTag = 2
    snapshot.activeWorkspaceIdx = 2
    snapshot.workspaces[0].focusedWindow = 10
    snapshot.workspaces[1].focusedWindow = 20
    snapshot.windows[0].isFocused = false
    snapshot.windows.add(
      ShellWindow(
        id: 20,
        title: "Browser",
        appId: "brave-browser",
        tagId: some(2'u32),
        workspaceIdx: 2,
        outputName: "triad-0",
        colIdx: 1,
        winIdx: 1,
        widthProportion: 0.5,
        heightProportion: 1.0,
        actualW: 800,
        actualH: 600,
      )
    )

    let focused = parseJson(handleNiriRequest("\"FocusedWindow\"", snapshot).reply)[
      "Ok"
    ]["FocusedWindow"]
    check focused["id"].getInt() == 20
    check focused["workspace_id"].getInt() == 2

  test "Niri event stream exposes one global focused window":
    var snapshot = snapshotForShell()
    snapshot.workspaces[0].isActive = false
    snapshot.workspaces[1].isActive = true
    snapshot.activeTag = 2
    snapshot.activeWorkspaceIdx = 2
    snapshot.workspaces[0].focusedWindow = 10
    snapshot.workspaces[1].focusedWindow = 20
    snapshot.windows[0].isFocused = true
    snapshot.windows.add(
      ShellWindow(
        id: 20,
        title: "Browser",
        appId: "brave-browser",
        tagId: some(2'u32),
        workspaceIdx: 2,
        outputName: "triad-0",
        colIdx: 1,
        winIdx: 1,
        widthProportion: 0.5,
        heightProportion: 1.0,
        actualW: 800,
        actualH: 600,
      )
    )

    let niri = handleNiriRequest("\"Windows\"", snapshot)
    let windows = parseJson(niri.reply)["Ok"]["Windows"]
    check windows.filterIt(it["is_focused"].getBool()).len == 1
    check windows[1]["id"].getInt() == 20
    check windows[1]["workspace_id"].getInt() == 2

  test "Floating and tiling focus switch maps from text and niri commands":
    let parsed = parseTextCommand("switch-focus-between-floating-and-tiling")
    check parsed.isSome
    check parsed.get().kind == MsgKind.CmdSwitchFocusFloatingTiling
    let niri = handleNiriRequest(
      """{"Action":{"SwitchFocusBetweenFloatingAndTiling":{}}}""", snapshotForShell()
    )
    check niri.messages.len == 1
    check niri.messages[0].kind == MsgKind.CmdSwitchFocusFloatingTiling
    check niri.reply == """{"Ok":"Handled"}"""

  test "Niri actions map to Triad messages":
    let snapshot = snapshotForShell()
    let focusWs = handleNiriRequest(
      """{"Action":{"FocusWorkspace":{"reference":{"Index":2}}}}""", snapshot
    )
    check focusWs.messages.len == 1
    check focusWs.messages[0].kind == MsgKind.CmdFocusWorkspaceIndex
    check focusWs.messages[0].workspaceIndex == 2
    check focusWs.reply == """{"Ok":"Handled"}"""
    check focusWs.requestKind == "action"
    check focusWs.actionName == "FocusWorkspace"
    check focusWs.workspaceIndex == 2

    let focusWsId = handleNiriRequest(
      """{"Action":{"FocusWorkspace":{"reference":{"Id":2}}}}""", snapshot
    )
    check focusWsId.messages.len == 1
    check focusWsId.messages[0].kind == MsgKind.CmdFocusTag
    check focusWsId.messages[0].focusTag == 2
    check focusWsId.reply == """{"Ok":"Handled"}"""
    check focusWsId.requestKind == "action"
    check focusWsId.actionName == "FocusWorkspace"
    check focusWsId.workspaceId == 2

    let focusWsName = handleNiriRequest(
      """{"Action":{"FocusWorkspace":{"reference":{"Name":"web"}}}}""", snapshot
    )
    check focusWsName.messages.len == 1
    check focusWsName.messages[0].kind == MsgKind.CmdFocusTag
    check focusWsName.messages[0].focusTag == 2

    let focusMonitor = handleNiriRequest(
      """{"Action":{"FocusMonitor":{"output":"triad-0"}}}""", snapshot
    )
    check focusMonitor.messages.len == 1
    check focusMonitor.messages[0].kind == MsgKind.CmdFocusOutput
    check focusMonitor.messages[0].outputTarget == "triad-0"

    let focusNext =
      handleNiriRequest("""{"Action":{"FocusWorkspaceDown":{}}}""", snapshot)
    check focusNext.messages.len == 1
    check focusNext.messages[0].kind == MsgKind.CmdFocusTagRight

    let focusPrevious =
      handleNiriRequest("""{"Action":{"FocusWorkspaceUp":{}}}""", snapshot)
    check focusPrevious.messages.len == 1
    check focusPrevious.messages[0].kind == MsgKind.CmdFocusTagLeft

    var overviewSnapshot = snapshot
    overviewSnapshot.overviewActive = true
    overviewSnapshot.overviewSelectedWindow = 10

    let overviewFocusNext =
      handleNiriRequest("""{"Action":{"FocusWorkspaceDown":{}}}""", overviewSnapshot)
    check overviewFocusNext.messages.len == 1
    check overviewFocusNext.messages[0].kind == MsgKind.CmdFocusTagRight

    let overviewFocusPrevious =
      handleNiriRequest("""{"Action":{"FocusWorkspaceUp":{}}}""", overviewSnapshot)
    check overviewFocusPrevious.messages.len == 1
    check overviewFocusPrevious.messages[0].kind == MsgKind.CmdFocusTagLeft

    let overviewFocusWorkspace = handleNiriRequest(
      """{"Action":{"FocusWorkspace":{"reference":{"Index":2}}}}""", overviewSnapshot
    )
    check overviewFocusWorkspace.messages.len == 1
    check overviewFocusWorkspace.messages[0].kind == MsgKind.CmdFocusWorkspaceIndex
    check overviewFocusWorkspace.messages[0].workspaceIndex == 2

    let closeWin =
      handleNiriRequest("""{"Action":{"CloseWindow":{"id":10}}}""", snapshot)
    check closeWin.messages.len == 1
    check closeWin.messages[0].kind == MsgKind.CmdCloseWindowById
    check closeWin.messages[0].closeWindowId == 10

    let invalidClose =
      handleNiriRequest("""{"Action":{"CloseWindow":{"id":999}}}""", snapshot)
    check invalidClose.messages.len == 0
    check parseJson(invalidClose.reply).hasKey("Err")

    let spawn = handleNiriRequest(
      """{"Action":{"Spawn":{"command":["foot","-e","htop"]}}}""", snapshot
    )
    check spawn.messages.len == 1
    check spawn.messages[0].kind == MsgKind.CmdSpawn
    check spawn.messages[0].spawnCommand == @["foot", "-e", "htop"]

    let spawnSh = handleNiriRequest(
      """{"Action":{"SpawnSh":{"command":"notify-send triad"}}}""", snapshot
    )
    check spawnSh.messages.len == 1
    check spawnSh.messages[0].kind == MsgKind.CmdSpawn
    check spawnSh.messages[0].spawnCommand == @["sh", "-c", "notify-send triad"]

    let switchKeyboardLayout =
      handleNiriRequest("""{"Action":{"SwitchLayout":{"layout":"Next"}}}""", snapshot)
    check switchKeyboardLayout.messages.len == 1
    check switchKeyboardLayout.messages[0].kind == MsgKind.CmdSwitchKeyboardLayout
    check switchKeyboardLayout.messages[0].keyboardLayoutDelta == 1
    check switchKeyboardLayout.messages[0].keyboardLayoutIndex == -1
    check parseJson(switchKeyboardLayout.reply).hasKey("Ok")

    let powerOffMonitors =
      handleNiriRequest("""{"Action":{"PowerOffMonitors":{}}}""", snapshot)
    check powerOffMonitors.messages.len == 1
    check powerOffMonitors.messages[0].kind == MsgKind.CmdPowerOffMonitors
    check parseJson(powerOffMonitors.reply).hasKey("Ok")

    let powerOnMonitors =
      handleNiriRequest("""{"Action":{"PowerOnMonitors":{}}}""", snapshot)
    check powerOnMonitors.messages.len == 1
    check powerOnMonitors.messages[0].kind == MsgKind.CmdPowerOnMonitors
    check parseJson(powerOnMonitors.reply).hasKey("Ok")

    let reorderWorkspace = handleNiriRequest(
      """{"Action":{"MoveWorkspaceToIndex":{"index":2,"reference":{"Index":1}}}}""",
      snapshot,
    )
    check reorderWorkspace.messages.len == 1
    check reorderWorkspace.messages[0].kind == MsgKind.CmdReorderWorkspaceIndex
    check reorderWorkspace.messages[0].reorderWorkspaceIndex == 1
    check reorderWorkspace.messages[0].reorderTargetIndex == 2

    let reorderWorkspaceById = handleNiriRequest(
      """{"Action":{"MoveWorkspaceToIndex":{"index":1,"reference":{"Id":2}}}}""",
      snapshot,
    )
    check reorderWorkspaceById.messages.len == 1
    check reorderWorkspaceById.messages[0].kind == MsgKind.CmdReorderWorkspaceIndex
    check reorderWorkspaceById.messages[0].reorderWorkspaceIndex == 2
    check reorderWorkspaceById.messages[0].reorderTargetIndex == 1

    let maximizeColumn =
      handleNiriRequest("""{"Action":{"MaximizeColumn":{}}}""", snapshot)
    check maximizeColumn.messages.len == 1
    check maximizeColumn.messages[0].kind == MsgKind.CmdMaximizeColumn

    let maximizeToEdges =
      handleNiriRequest("""{"Action":{"MaximizeWindowToEdges":{}}}""", snapshot)
    check maximizeToEdges.messages.len == 1
    check maximizeToEdges.messages[0].kind == MsgKind.WlWindowMaximizeRequested
    check maximizeToEdges.messages[0].maximizeRequestId == 10

    var maximizedSnapshot = snapshot
    maximizedSnapshot.windows[0].isMaximized = true
    let unmaximizeToEdges = handleNiriRequest(
      """{"Action":{"MaximizeWindowToEdges":{}}}""", maximizedSnapshot
    )
    check unmaximizeToEdges.messages.len == 1
    check unmaximizeToEdges.messages[0].kind == MsgKind.WlWindowUnmaximizeRequested
    check unmaximizeToEdges.messages[0].unmaximizeRequestId == 10

    let fullscreenById =
      handleNiriRequest("""{"Action":{"FullscreenWindow":{"id":10}}}""", snapshot)
    check fullscreenById.messages.len == 1
    check fullscreenById.messages[0].kind == MsgKind.CmdToggleFullscreenById
    check fullscreenById.messages[0].fullscreenWindowId == 10

    let floatingById =
      handleNiriRequest("""{"Action":{"ToggleWindowFloating":{"id":10}}}""", snapshot)
    check floatingById.messages.len == 1
    check floatingById.messages[0].kind == MsgKind.CmdSetWindowFloatingById
    check floatingById.messages[0].floatingWindowId == 10
    check floatingById.messages[0].windowFloating

    let unsupported = handleNiriRequest(
      """{"Action":{"DoScreenTransition":{"delay_ms":0}}}""", snapshot
    )
    check unsupported.messages.len == 0
    check parseJson(unsupported.reply).hasKey("Err")

    let screenshot = handleNiriRequest(
      """{"Action":{"Screenshot":{"path":"/tmp/triad-shot.png"}}}""", snapshot
    )
    check screenshot.messages.len == 1
    check screenshot.messages[0].kind == MsgKind.CmdScreenshot
    check screenshot.messages[0].screenshotKind == ScreenshotKind.ShotRegion
    check screenshot.messages[0].screenshotPath == "/tmp/triad-shot.png"
    check screenshot.messages[0].screenshotPointerMode ==
      ScreenshotPointerMode.PointerShow
    check screenshot.messages[0].screenshotWriteToDisk
    check screenshot.messages[0].screenshotCopyToClipboard

    let screenshotClipboardOnly = handleNiriRequest(
      """{"Action":{"ScreenshotScreen":{"write-to-disk":false}}}""", snapshot
    )
    check screenshotClipboardOnly.messages.len == 1
    check screenshotClipboardOnly.messages[0].screenshotKind == ScreenshotKind.ShotScreen
    check not screenshotClipboardOnly.messages[0].screenshotWriteToDisk
    check screenshotClipboardOnly.messages[0].screenshotCopyToClipboard
    check screenshotClipboardOnly.messages[0].screenshotPointerMode ==
      ScreenshotPointerMode.PointerShow

    let screenshotWindow =
      handleNiriRequest("""{"Action":{"ScreenshotWindow":{}}}""", snapshot)
    check screenshotWindow.messages.len == 1
    check screenshotWindow.messages[0].screenshotKind == ScreenshotKind.ShotWindow
    check screenshotWindow.messages[0].screenshotPointerMode ==
      ScreenshotPointerMode.PointerHide

    let quitConfirm = handleNiriRequest("""{"Action":{"Quit":{}}}""", snapshot)
    check quitConfirm.messages.len == 1
    check quitConfirm.messages[0].kind == MsgKind.CmdExitSession

    let quitImmediate =
      handleNiriRequest("""{"Action":{"Quit":{"skip_confirmation":true}}}""", snapshot)
    check quitImmediate.messages.len == 1
    check quitImmediate.messages[0].kind == MsgKind.CmdExitSessionImmediate

  test "Triad native reads and layout commands use shell snapshots":
    var snapshot = snapshotForShell()
    snapshot.overviewActive = true
    snapshot.customLayouts = @[
      JanetLayoutConfig(
        id: janetLayoutId("notion"),
        fallback: nativeSelection(nativeLayoutId("frame-tree"), LayoutMode.Scroller),
      )
    ]
    snapshot.layoutCycleSelections = @[
      builtinSelection(LayoutMode.Scroller),
      customSelection(
        janetLayoutId("notion"),
        nativeSelection(nativeLayoutId("frame-tree"), LayoutMode.Scroller),
      ),
    ]

    let captureSessions = %*{
      "active": true,
      "window_total": 2,
      "output_total": 1,
      "windows": [{"id": 10, "count": 2}],
      "outputs": [{"id": 1, "count": 1}],
    }

    let stateReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"state"}}""", snapshot, captureSessions
    )
    check stateReply.handled
    let state = parseJson(stateReply.reply)["triad"]["state"]
    check state["capabilities"]["overview"].getBool()
    check state["capabilities"]["workspace_content_scroll"].getBool()
    check state["capabilities"]["keyboard_layout"].getBool()
    check state["capabilities"]["monitor_power"].getBool()
    check state["capabilities"]["capture_sessions"].getBool()
    check state["overview"]["is_open"].getBool()
    check state["layout"]["active_tag"].getInt() == 1
    check state["outputs"][0]["name"].getStr() == "triad-0"
    check state["outputs"][0]["scale"].getFloat() == 2.0
    check state["outputs"][0]["transform"].getStr() == "90"
    check state["windows"][0]["workspace_idx"].getInt() == 1
    check state["windows"][0]["parent_id"].getInt() == 9
    check state["capture_sessions"]["active"].getBool()
    check state["capture_sessions"]["window_total"].getInt() == 2
    check state["capture_sessions"]["windows"][0]["id"].getInt() == 10

    let capturesReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"captures"}}""", snapshot, captureSessions
    )
    let captures = parseJson(capturesReply.reply)["triad"]
    check captures["type"].getStr() == "captures"
    check captures["capture_sessions"]["output_total"].getInt() == 1
    check captures["capture_sessions"]["outputs"][0]["id"].getInt() == 1

    let workspacesReply =
      handleTriadRequest("""{"triad":{"version":1,"request":"workspaces"}}""", snapshot)
    let workspaces = parseJson(workspacesReply.reply)["triad"]["workspaces"]
    check workspaces[0]["tag_id"].getInt() == 1
    check workspaces[0]["workspace_idx"].getInt() == 1
    check workspaces[0]["focused_window_id"].getInt() == 10

    let outputsReply =
      handleTriadRequest("""{"triad":{"version":1,"request":"outputs"}}""", snapshot)
    let outputs = parseJson(outputsReply.reply)["triad"]["outputs"]
    check outputs[0]["name"].getStr() == "triad-0"
    check outputs[0]["physical_width"].getInt() == 600
    check outputs[0]["scale"].getFloat() == 2.0

    let windowsReply =
      handleTriadRequest("""{"triad":{"version":1,"request":"windows"}}""", snapshot)
    check parseJson(windowsReply.reply)["triad"]["windows"][0]["id"].getInt() == 10

    let focusedWindowReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"focused-window"}}""", snapshot
    )
    check parseJson(focusedWindowReply.reply)["triad"]["window"]["id"].getInt() == 10

    let overviewReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"overview-state"}}""", snapshot
    )
    check parseJson(overviewReply.reply)["triad"]["overview"]["is_open"].getBool()

    let keyboardLayoutsReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"keyboard-layouts"}}""", snapshot
    )
    let keyboardLayouts =
      parseJson(keyboardLayoutsReply.reply)["triad"]["keyboard_layouts"]
    check keyboardLayouts["names"][0].getStr() == "us"
    check keyboardLayouts["current_idx"].getInt() == 0

    let capabilitiesReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"capabilities"}}""", snapshot
    )
    let capabilities = parseJson(capabilitiesReply.reply)["triad"]["capabilities"]
    check parseJson(capabilitiesReply.reply)["triad"]["type"].getStr() == "capabilities"
    check capabilities["workspace_creation"].getBool()
    check capabilities["workspace_content_scroll"].getBool()
    check capabilities["output_metadata"].getBool()
    check capabilities["keyboard_layout"].getBool()
    check capabilities["monitor_power"].getBool()
    check capabilities["capture_sessions"].getBool()

    let v4StateReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"state"}}""",
      snapshot,
      nil,
      captureSessionsSupported = false,
    )
    let v4State = parseJson(v4StateReply.reply)["triad"]["state"]
    check not v4State["capabilities"]["capture_sessions"].getBool()
    check not v4State["capture_sessions"]["active"].getBool()
    check v4State["capture_sessions"]["windows"].len == 0

    let v4CapabilitiesReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"capabilities"}}""",
      snapshot,
      nil,
      captureSessionsSupported = false,
    )
    let v4Capabilities = parseJson(v4CapabilitiesReply.reply)["triad"]["capabilities"]
    check not v4Capabilities["capture_sessions"].getBool()

    let v4CapturesReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"captures"}}""",
      snapshot,
      nil,
      captureSessionsSupported = false,
    )
    let v4Captures = parseJson(v4CapturesReply.reply)["triad"]["capture_sessions"]
    check not v4Captures["active"].getBool()
    check v4Captures["window_total"].getInt() == 0

    let setLayout = handleTriadRequest(
      """{"triad":{"version":1,"request":"set-layout","layout":"deck","target":{"workspace_idx":2}}}""",
      snapshot,
    )
    check parseJson(setLayout.reply)["ok"].getBool()
    check setLayout.messages.len == 1
    check setLayout.messages[0].kind == MsgKind.CmdSetCustomLayout
    check setLayout.messages[0].customLayout.layoutIdString() == "deck"
    check setLayout.messages[0].customLayoutTargetTag == 2

    let setTGMix = handleTriadRequest(
      """{"triad":{"version":1,"request":"set-layout","layout":"tgmix"}}""", snapshot
    )
    check parseJson(setTGMix.reply)["ok"].getBool()
    check setTGMix.messages.len == 1
    check setTGMix.messages[0].kind == MsgKind.CmdSetCustomLayout
    check setTGMix.messages[0].customLayout.layoutIdString() == "tgmix"

    let layoutStateReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"layout-state"}}""", snapshot
    )
    let layoutState = parseJson(layoutStateReply.reply)["triad"]["state"]
    check layoutState["layouts"].getElems().anyIt(
      it["kind"].getStr() == "custom" and it["id"].getStr() == "notion" and
        it["fallback_layout"].getStr() == "frame-tree"
    )
    check layoutState["layout_cycle_entries"].getElems().anyIt(
      it["kind"].getStr() == "custom" and it["id"].getStr() == "notion" and
        it["fallback_layout"].getStr() == "frame-tree"
    )

    let commandsReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"commands"}}""", snapshotForShell()
    )
    check parseJson(commandsReply.reply)["ok"].getBool()
    let catalog = parseJson(commandsReply.reply)["triad"]["catalog"]
    check catalog["commands"].getElems().anyIt(it["name"].getStr() == "focus-next")
    check catalog["special_requests"].getElems().anyIt(
      it["name"].getStr() == "layout-state"
    )
    check catalog["special_requests"].getElems().anyIt(
      it["name"].getStr() == "capabilities"
    )
    check catalog["special_requests"].getElems().anyIt(
      it["name"].getStr() == "captures"
    )
    check catalog["special_requests"].getElems().anyIt(
      it["name"].getStr() == "workspaces"
    )

    let dispatchReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"dispatch-binding","kind":"key","binding":"Super+h"}}""",
      snapshotForShell(),
    )
    check dispatchReply.bindingDispatch.isSome
    check dispatchReply.bindingDispatch.get().kind == BindingDispatchKind.BindKey
    check dispatchReply.bindingDispatch.get().binding == "Super+h"

  test "Triad command registry has unique resolvable action names":
    var seen: seq[string] = @[]
    for name in allCommandNames():
      check name.len > 0
    for id in CommandId:
      let spec = commandSpec(id)
      check spec.name notin seen
      seen.add(spec.name)
      let canonical = resolveCommandId(spec.name)
      check canonical == some(id)
      for alias in spec.aliasesFor():
        check alias notin seen
        seen.add(alias)
        let resolved = resolveCommandId(alias)
        check resolved == some(id)

    check resolveCommandId("minimized") == some(CommandId.Minimize)
    check resolveCommandId("restore_minimized") == some(CommandId.RestoreMinimized)

  test "binding command identity ignores arguments":
    let recent =
      KeyBindingConfig(key: "grave", command: "recent-window-next --filter app-id")
    check recent.resolvedCommandId() == some(CommandId.RecentWindowNext)
    let spawn = KeyBindingConfig(key: "t", command: "spawn foot")
    check spawn.resolvedCommandId() == some(CommandId.Spawn)

  test "Triad msg help and catalog are generated from command registry":
    let help = renderMsgHelp()
    check help.contains("triad msg validate <command...>")
    check help.contains("focus-next")
    check help.contains("triad msg state")
    check help.contains("triad msg capabilities")
    check help.contains("triad msg captures")
    check help.contains("triad msg workspaces")
    check help.contains("triad msg dispatch-binding")
    check help.contains("triad msg mem-status")

    let topHelp = renderTriadHelp()
    check topHelp.contains("validate-config")
    check topHelp.contains("triad msg --help")

    let focusHelp = renderMsgHelp("focus-workspace")
    check focusHelp.contains("Usage: triad msg focus-workspace <workspace-idx>")
    check focusHelp.contains("required-workspace-idx")

    let newWorkspaceHelp = renderMsgHelp("new-workspace")
    check newWorkspaceHelp.contains("Usage: triad msg new-workspace")
    check newWorkspaceHelp.contains("none")

    let keyboardLayoutHelp = renderMsgHelp("switch-keyboard-layout")
    check keyboardLayoutHelp.contains(
      "Usage: triad msg switch-keyboard-layout [next|prev|index]"
    )

    let aliasHelp = renderMsgHelp("toggle-fullscreen")
    check aliasHelp.contains("fullscreen-window [window-id]")
    check aliasHelp.contains("toggle-fullscreen")

    let catalog = commandCatalogJson()
    check catalog["commands"].len == CommandId.high.ord + 1
    check catalog["commands"].getElems().anyIt(
      it["name"].getStr() == "focus-next" and it["arg_shape"].getStr() == "none"
    )
    check catalog["commands"].getElems().anyIt(
      it["name"].getStr() == "new-workspace" and it["arg_shape"].getStr() == "none"
    )
    check catalog["special_requests"].getElems().anyIt(
      it["name"].getStr() == "state" and it["usage"].getStr() == "triad msg state"
    )
    check catalog["special_requests"].getElems().anyIt(
      it["name"].getStr() == "capabilities" and
        it["usage"].getStr() == "triad msg capabilities"
    )
    check catalog["special_requests"].getElems().anyIt(
      it["name"].getStr() == "captures" and it["usage"].getStr() == "triad msg captures"
    )
    check catalog["special_requests"].getElems().anyIt(
      it["name"].getStr() == "workspaces" and
        it["usage"].getStr() == "triad msg workspaces"
    )
    check catalog["special_requests"].getElems().anyIt(
      it["name"].getStr() == "mem-status" and
        it["usage"].getStr() == "triad msg mem-status"
    )

    check triadMsgRequestPayload("state").isSome
    check triadMsgRequestPayload("capabilities").isSome
    check triadMsgRequestPayload("captures").isSome
    check triadMsgRequestPayload("workspaces").isSome
    check triadMsgRequestPayload("outputs").isSome
    check triadMsgRequestPayload("windows").isSome
    check triadMsgRequestPayload("focused-window").isSome
    check triadMsgRequestPayload("overview-state").isSome
    check triadMsgRequestPayload("keyboard-layouts").isSome
    let dispatchPayload =
      triadMsgRequestPayload("dispatch-binding axis Super+wheel-up 2")
    check dispatchPayload.isSome
    check parseJson(dispatchPayload.get())["triad"]["request"].getStr() ==
      "dispatch-binding"
    check parseBindingDispatchText("dispatch-binding gesture Super+swipe-left 3")
      .get().fingers == 3'u32
    let stream = parseJson(nativeEventStreamPayload(@["layout"]))
    check stream["triad"]["request"].getStr() == "event-stream"
    check stream["triad"]["events"][0].getStr() == "layout"
    let spawn = handleNiriRequest(
      spawnRequestPayload(["sh", "-lc", "command -v x && x"]), ShellSnapshot()
    )
    check spawn.handled
    require spawn.messages.len == 1
    check spawn.messages[0].spawnCommand == @["sh", "-lc", "command -v x && x"]
    let windowStream = parseJson(nativeEventStreamPayload(@["window"]))
    check windowStream["triad"]["events"][0].getStr() == "window"
    let captureStream = parseJson(nativeEventStreamPayload(@["capture"]))
    check captureStream["triad"]["events"][0].getStr() == "capture"

    let docs =
      readFile("docs/ipc.md") & "\n" & readFile("docs/comp/config-command-matrix.md")
    let commandList = renderCommandList()
    for id in CommandId:
      let spec = commandSpec(id)
      check commandList.contains(spec.name) or docs.contains(spec.name)

  test "Triad native actions mirror text IPC commands":
    for id in CommandId:
      let spec = commandSpec(id)
      let sample = sampleCommand(spec)
      checkTriadActionMatchesText(sample.action, sample.textCommand, sample.payload)
      for alias in spec.aliasesFor():
        checkTriadActionMatchesText(alias, sample.textCommand, sample.payload)

    let badAction = handleTriadAction("spawn", %*{"argv": []})
    check not parseJson(badAction.reply)["ok"].getBool()
    check badAction.messages.len == 0

    let badWindowId = handleTriadAction("focus-window", %*{"id": "bad"})
    check not parseJson(badWindowId.reply)["ok"].getBool()
    check badWindowId.messages.len == 0

    let keyboardNext = handleTriadAction("switch-keyboard-layout", %*{"layout": "next"})
    check parseJson(keyboardNext.reply)["ok"].getBool()
    check keyboardNext.messages[0].kind == MsgKind.CmdSwitchKeyboardLayout
    check keyboardNext.messages[0].keyboardLayoutDelta == 1
    check keyboardNext.messages[0].keyboardLayoutIndex == -1

    let keyboardIndex = handleTriadAction("switch-keyboard-layout", %*{"layout": 1})
    check parseJson(keyboardIndex.reply)["ok"].getBool()
    check keyboardIndex.messages[0].kind == MsgKind.CmdSwitchKeyboardLayout
    check keyboardIndex.messages[0].keyboardLayoutIndex == 1
    check keyboardIndex.messages[0].keyboardLayoutDelta == 0

    let badScreenshot = handleTriadAction(
      "screenshot", %*{"write_to_disk": false, "copy_to_clipboard": false}
    )
    check not parseJson(badScreenshot.reply)["ok"].getBool()
    check badScreenshot.messages.len == 0

  test "event streams start with current snapshot state":
    let niri = handleNiriRequest("\"EventStream\"", snapshotForShell())
    check niri.handled
    check niri.subscribe
    check niri.reply == """{"Ok":"Handled"}"""
    check niri.initialEvents.len > 0
    let niriWorkspaces = parseJson(niri.initialEvents[0])
    check niriWorkspaces.hasKey("WorkspacesChanged")
    check niriWorkspaces["WorkspacesChanged"]["workspaces"].len > 0

    let triad = handleTriadRequest(
      """{"triad":{"version":1,"request":"event-stream","events":["layout","state"]}}""",
      snapshotForShell(),
    )
    check triad.subscribeLayout
    check triad.subscribeState
    check triad.initialEvents.len == 2

    let windowTriad = handleTriadRequest(
      """{"triad":{"version":1,"request":"event-stream","events":["window"]}}""",
      snapshotForShell(),
    )
    check windowTriad.subscribeWindow
    check not windowTriad.subscribeLayout
    check not windowTriad.subscribeState
    check not windowTriad.subscribeCapture
    check windowTriad.initialEvents.len == 0

    let captureTriad = handleTriadRequest(
      """{"triad":{"version":1,"request":"event-stream","events":["capture"]}}""",
      snapshotForShell(),
      %*{
        "active": true,
        "window_total": 1,
        "output_total": 0,
        "windows": [{"id": 10, "count": 1}],
        "outputs": [],
      },
    )
    check captureTriad.subscribeCapture
    check not captureTriad.subscribeLayout
    check not captureTriad.subscribeState
    check not captureTriad.subscribeWindow
    check captureTriad.initialEvents.len == 1
    let captureEvent = parseJson(captureTriad.initialEvents[0])["triad"]
    check captureEvent["event"].getStr() == "capture-sessions-changed"
    check captureEvent["capture_sessions"]["active"].getBool()

    var windowCaptureSessions: Table[uint32, uint32]
    var outputCaptureSessions: Table[uint32, uint32]
    var captureSnapshot = snapshotForShell()
    captureSnapshot.outputs[0].id = 1
    windowCaptureSessions[10'u32] = 2'u32
    windowCaptureSessions[99'u32] = 1'u32
    outputCaptureSessions[1'u32] = 1'u32
    let enrichedCaptureSessions = triadCaptureSessionsJson(
      windowCaptureSessions, outputCaptureSessions, captureSnapshot
    )
    check enrichedCaptureSessions["windows"][0]["known"].getBool()
    check enrichedCaptureSessions["windows"][0]["app_id"].getStr() == "Alacritty"
    check enrichedCaptureSessions["windows"][0]["title"].getStr() == "Terminal"
    check enrichedCaptureSessions["windows"][0]["workspace_idx"].getInt() == 1
    check enrichedCaptureSessions["windows"][1]["id"].getInt() == 99
    check not enrichedCaptureSessions["windows"][1]["known"].getBool()
    check enrichedCaptureSessions["outputs"][0]["known"].getBool()
    check enrichedCaptureSessions["outputs"][0]["name"].getStr() == "triad-0"

    let stateEvent = parseJson(
      triadStatePayloadWithCaptureSessions(
        triadStateChangedEvent(snapshotForShell()),
        %*{
          "active": true,
          "window_total": 1,
          "output_total": 0,
          "windows": [{"id": 10, "count": 1}],
          "outputs": [],
        },
        captureSessionsSupported = false,
      )
    )["triad"]
    check stateEvent["state"]["capture_sessions"]["active"].getBool()
    check not stateEvent["state"]["capabilities"]["capture_sessions"].getBool()

  test "native state exposes urgency capability and stable workspace urgency":
    let capabilitiesReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"capabilities"}}""", snapshotForShell()
    )
    let capabilities = parseJson(capabilitiesReply.reply)["triad"]["capabilities"]
    check capabilities["workspace_urgency"].getBool() == false

    let stateReply = handleTriadRequest(
      """{"triad":{"version":1,"request":"state"}}""", snapshotForShell()
    )
    let workspaces =
      parseJson(stateReply.reply)["triad"]["state"]["layout"]["workspaces"]
    check workspaces.len > 0
    check workspaces[0]["is_urgent"].getBool() == false

  test "triad_niri shim parses shell commands":
    let action = buildNiriCliRequest(@["msg", "action", "focus-workspace", "2"])
    check action.kind == NiriCliKind.NckRequest
    let forwarded = handleNiriRequest(action.socketPayload, snapshotForShell())
    check forwarded.messages.len == 1
    check forwarded.messages[0].kind == MsgKind.CmdFocusWorkspaceIndex
    check forwarded.messages[0].workspaceIndex == 2

    let focusMonitor =
      buildNiriCliRequest(@["msg", "action", "focus-monitor", "triad-0"])
    check focusMonitor.kind == NiriCliKind.NckRequest
    let focusMonitorForwarded =
      handleNiriRequest(focusMonitor.socketPayload, snapshotForShell())
    check focusMonitorForwarded.messages.len == 1
    check focusMonitorForwarded.messages[0].kind == MsgKind.CmdFocusOutput

    let fullscreen =
      buildNiriCliRequest(@["msg", "action", "fullscreen-window", "--id", "10"])
    check fullscreen.kind == NiriCliKind.NckRequest
    let fullscreenForwarded =
      handleNiriRequest(fullscreen.socketPayload, snapshotForShell())
    check fullscreenForwarded.messages.len == 1
    check fullscreenForwarded.messages[0].kind == MsgKind.CmdToggleFullscreenById

    let reorder = buildNiriCliRequest(
      @["msg", "action", "move-workspace-to-index", "2", "--reference", "1"]
    )
    check reorder.kind == NiriCliKind.NckRequest
    let reorderForwarded = handleNiriRequest(reorder.socketPayload, snapshotForShell())
    check reorderForwarded.messages.len == 1
    check reorderForwarded.messages[0].kind == MsgKind.CmdReorderWorkspaceIndex

    let maximizeColumn = buildNiriCliRequest(@["msg", "action", "maximize-column"])
    check maximizeColumn.kind == NiriCliKind.NckRequest
    check handleNiriRequest(maximizeColumn.socketPayload, snapshotForShell()).messages[
      0
    ].kind == MsgKind.CmdMaximizeColumn

    let screenshotScreen = buildNiriCliRequest(
      @[
        "msg", "action", "screenshot-screen", "--path", "/tmp/triad-screen.png",
        "--show-pointer",
      ]
    )
    check screenshotScreen.kind == NiriCliKind.NckRequest
    let screenshotForwarded =
      handleNiriRequest(screenshotScreen.socketPayload, snapshotForShell())
    check screenshotForwarded.messages[0].kind == MsgKind.CmdScreenshot
    check screenshotForwarded.messages[0].screenshotKind == ScreenshotKind.ShotScreen
    check screenshotForwarded.messages[0].screenshotPointerMode ==
      ScreenshotPointerMode.PointerShow
    check screenshotForwarded.messages[0].screenshotWriteToDisk

    let quit = buildNiriCliRequest(@["msg", "action", "quit", "--skip-confirmation"])
    check quit.kind == NiriCliKind.NckRequest
    let quitForwarded = handleNiriRequest(quit.socketPayload, snapshotForShell())
    check quitForwarded.messages.len == 1
    check quitForwarded.messages[0].kind == MsgKind.CmdExitSessionImmediate

    let spawn =
      buildNiriCliRequest(@["msg", "action", "spawn", "--", "foot", "-e", "htop"])
    check spawn.kind == NiriCliKind.NckRequest
    let spawnForwarded = handleNiriRequest(spawn.socketPayload, snapshotForShell())
    check spawnForwarded.messages.len == 1
    check spawnForwarded.messages[0].kind == MsgKind.CmdSpawn
    check spawnForwarded.messages[0].spawnCommand == @["foot", "-e", "htop"]

    let casts = buildNiriCliRequest(@["msg", "-j", "casts"])
    check casts.kind == NiriCliKind.NckRequest
    let castsForwarded = handleNiriRequest(casts.socketPayload, snapshotForShell())
    check parseJson(castsForwarded.reply)["Ok"]["Casts"].len == 0

    let eventStream = buildNiriCliRequest(@["msg", "--json", "event-stream"])
    check eventStream.kind == NiriCliKind.NckRequest
    check eventStream.stream
    check eventStream.socketPayload == "\"EventStream\""

    let outputMutation =
      buildNiriCliRequest(@["msg", "output", "DP-1", "scale", "1.25"])
    check outputMutation.kind == NiriCliKind.NckInvalid
    check outputMutation.error.contains("output mutation")

  test "Niri shell compatibility environment is private":
    let tmp = getTempDir() / ("triad-compat-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fakeTriadNiri = tmp / "triad_niri"
    writeFile(fakeTriadNiri, "#!/bin/sh\nexit 0\n")
    setFilePermissions(fakeTriadNiri, {fpUserRead, fpUserWrite, fpUserExec})

    let oldDataDirs = getEnv("XDG_DATA_DIRS", "")
    putEnv("XDG_DATA_DIRS", "/custom/share:/usr/share")
    defer:
      putEnv("XDG_DATA_DIRS", oldDataDirs)

    let compat = prepareNiriShellCompatEnv(tmp / "niri.sock", tmp, fakeTriadNiri)
    check compat.env["NIRI_SOCKET"] == tmp / "niri.sock"
    check compat.env["TRIAD_SOCKET"] == tmp / "triad.sock"
    check compat.env["XDG_CURRENT_DESKTOP"] == "triad"
    check compat.shimReady
    check compat.overlayReady
    check compat.env["PATH"].startsWith(tmp / "triad-compat-bin")
    check compat.env["XDG_DATA_DIRS"].contains("/custom/share")

  test "Niri shell compatibility environment starts from configured env":
    let tmp = getTempDir() / ("triad-compat-config-env-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fakeTriadNiri = tmp / "triad_niri"
    writeFile(fakeTriadNiri, "#!/bin/sh\nexit 0\n")
    setFilePermissions(fakeTriadNiri, {fpUserRead, fpUserWrite, fpUserExec})

    let base = newStringTable(modeCaseSensitive)
    base["PATH"] = "/configured/bin"
    base["XDG_DATA_DIRS"] = "/configured/share"
    base["XDG_CURRENT_DESKTOP"] = "wrong"
    base["CUSTOM_TRIAD_ENV"] = "kept"

    let compat =
      prepareNiriShellCompatEnv(tmp / "niri.sock", tmp, fakeTriadNiri, baseEnv = base)
    check compat.env["CUSTOM_TRIAD_ENV"] == "kept"
    check compat.env["XDG_CURRENT_DESKTOP"] == "triad"
    check compat.env["PATH"].startsWith(tmp / "triad-compat-bin")
    check compat.env["PATH"].contains("/configured/bin")
    check compat.env["XDG_DATA_DIRS"].startsWith(compat.xdgSharePath)
    check compat.env["XDG_DATA_DIRS"].contains("/configured/share")

  test "Shell switching runs the old stop hook and launches the new profile":
    let tmp = getTempDir() / ("triad-shell-switch-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fake = tmp / "fake-shell"
    let logPath = tmp / "calls.log"
    writeFile(
      fake,
      """
#!/bin/sh
printf '%s\n' "$*" >> "$TRIAD_FAKE_SHELL_LOG"
exit 0
""",
    )
    setFilePermissions(fake, {fpUserRead, fpUserWrite, fpUserExec})

    let oldLog = getEnv("TRIAD_FAKE_SHELL_LOG", "")
    putEnv("TRIAD_FAKE_SHELL_LOG", logPath)
    defer:
      putEnv("TRIAD_FAKE_SHELL_LOG", oldLog)

    let previous = Model(
      shells: ShellsConfig(
        configured: true,
        enabled: true,
        active: "old",
        profiles: @[
          ShellProfileConfig(
            name: "old", launch: @[fake, "launch-old"], stop: @[fake, "stop-old"]
          ),
          ShellProfileConfig(
            name: "new", launch: @[fake, "launch-new"], stop: @[fake, "stop-new"]
          ),
        ],
      )
    )
    let current = Model(
      shells: ShellsConfig(
        configured: true,
        enabled: true,
        active: "new",
        profiles: previous.shells.profiles,
      )
    )

    var runner = ShellRunner()
    runner.switchShell(previous, current, tmp / "niri.sock", "test switch")
    runner.settleShellLifecycle(current, tmp / "niri.sock")
    let calls = readFile(logPath).splitLines().filterIt(it.len > 0)
    check calls.contains("stop-old")
    check calls.count("launch-new") >= 1

  test "Shell switch waits for the old stop hook before launching":
    let tmp = getTempDir() / ("triad-shell-stop-hook-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fake = tmp / "fake-shell"
    let logPath = tmp / "calls.log"
    writeFile(
      fake,
      """
#!/bin/sh
printf 'start %s\n' "$*" >> "$TRIAD_FAKE_SHELL_LOG"
if [ "$1" = "stop-old" ]; then
  sleep 0.2
fi
printf 'end %s\n' "$*" >> "$TRIAD_FAKE_SHELL_LOG"
exit 0
""",
    )
    setFilePermissions(fake, {fpUserRead, fpUserWrite, fpUserExec})

    let oldLog = getEnv("TRIAD_FAKE_SHELL_LOG", "")
    putEnv("TRIAD_FAKE_SHELL_LOG", logPath)
    defer:
      putEnv("TRIAD_FAKE_SHELL_LOG", oldLog)

    let previous = Model(
      shells: ShellsConfig(
        configured: true,
        enabled: true,
        active: "old",
        profiles: @[
          ShellProfileConfig(
            name: "old", launch: @[fake, "launch-old"], stop: @[fake, "stop-old"]
          ),
          ShellProfileConfig(
            name: "new", launch: @[fake, "launch-new"], stop: @[fake, "stop-new"]
          ),
        ],
      )
    )
    let current = Model(
      shells: ShellsConfig(
        configured: true,
        enabled: true,
        active: "new",
        profiles: previous.shells.profiles,
      )
    )

    var runner = ShellRunner()
    runner.switchShell(previous, current, tmp / "niri.sock", "test switch")
    check runner.pendingSwitch.active
    let hookStartDeadline = monotonicMs() + 500'i64
    while not fileExists(logPath) and monotonicMs() < hookStartDeadline:
      sleep(10)
    check fileExists(logPath)
    check not readFile(logPath).contains("start launch-new")

    let deadline = monotonicMs() + 2000'i64
    while runner.pendingSwitch.active and monotonicMs() < deadline:
      runner.advanceStopCommands()
      sleep(10)
    check not runner.pendingSwitch.active
    runner.settleShellLifecycle(current, tmp / "niri.sock")
    runner.stopTrackedShell("test cleanup")

    let calls = readFile(logPath).splitLines()
    let stopEnd = calls.find("end stop-old")
    let launchStart = calls.find("start launch-new")
    check stopEnd >= 0
    check launchStart > stopEnd

  test "Shell profiles receive native Triad environment":
    let tmp = getTempDir() / ("triad-shell-native-env-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fake = tmp / "fake-shell"
    let logPath = tmp / "env.log"
    writeFile(
      fake,
      """
#!/bin/sh
printf '%s|%s|%s|%s|%s\n' "$TRIAD_SOCKET" "$NIRI_SOCKET" "$XDG_CURRENT_DESKTOP" "$XDG_SESSION_DESKTOP" "$DESKTOP_SESSION" > "$TRIAD_FAKE_SHELL_LOG"
exit 0
""",
    )
    setFilePermissions(fake, {fpUserRead, fpUserWrite, fpUserExec})

    let oldLog = getEnv("TRIAD_FAKE_SHELL_LOG", "")
    let oldRuntimeDir = getEnv("XDG_RUNTIME_DIR", "")
    putEnv("TRIAD_FAKE_SHELL_LOG", logPath)
    putEnv("XDG_RUNTIME_DIR", tmp)
    defer:
      putEnv("TRIAD_FAKE_SHELL_LOG", oldLog)
      putEnv("XDG_RUNTIME_DIR", oldRuntimeDir)

    let model = Model(
      shells: ShellsConfig(
        configured: true,
        enabled: true,
        active: "dank",
        profiles: @[ShellProfileConfig(name: "dank", launch: @[fake])],
      )
    )
    var runner = ShellRunner()

    runner.switchShell(Model(), model, tmp / "niri.sock", "test native env")
    runner.settleShellLifecycle(model, tmp / "niri.sock")
    check readFile(logPath).strip() == tmp / "triad.sock" & "||triad|triad|triad"

  test "Shell profile Niri compatibility logs shim readiness":
    let tmp = getTempDir() / ("triad-shell-niri-log-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fakeShell = tmp / "fake-shell"
    let envLogPath = tmp / "env.log"
    writeFile(
      fakeShell,
      """
#!/bin/sh
printf '%s|%s|%s|%s|%s\n' "$TRIAD_SOCKET" "$NIRI_SOCKET" "$XDG_CURRENT_DESKTOP" "$XDG_SESSION_DESKTOP" "$DESKTOP_SESSION" > "$TRIAD_FAKE_SHELL_LOG"
sleep 5
""",
    )
    setFilePermissions(fakeShell, {fpUserRead, fpUserWrite, fpUserExec})

    let fakeTriadNiri = tmp / "triad_niri"
    writeFile(fakeTriadNiri, "#!/bin/sh\nexit 0\n")
    setFilePermissions(fakeTriadNiri, {fpUserRead, fpUserWrite, fpUserExec})

    let oldEnabled = getEnv("TRIAD_BEHAVIOR_LOG", "")
    let oldDir = getEnv("TRIAD_BEHAVIOR_LOG_DIR", "")
    let oldPath = getEnv("PATH", "")
    let oldRuntimeDir = getEnv("XDG_RUNTIME_DIR", "")
    let oldShellLog = getEnv("TRIAD_FAKE_SHELL_LOG", "")
    putEnv("TRIAD_BEHAVIOR_LOG", "1")
    putEnv("TRIAD_BEHAVIOR_LOG_DIR", tmp / "behavior")
    putEnv("PATH", tmp & $PathSep & oldPath)
    putEnv("XDG_RUNTIME_DIR", tmp)
    putEnv("TRIAD_FAKE_SHELL_LOG", envLogPath)
    defer:
      putEnv("TRIAD_BEHAVIOR_LOG", oldEnabled)
      putEnv("TRIAD_BEHAVIOR_LOG_DIR", oldDir)
      putEnv("PATH", oldPath)
      putEnv("XDG_RUNTIME_DIR", oldRuntimeDir)
      putEnv("TRIAD_FAKE_SHELL_LOG", oldShellLog)

    let model = Model(
      shells: ShellsConfig(
        configured: true,
        enabled: true,
        active: "noctalia",
        profiles: @[
          ShellProfileConfig(name: "noctalia", launch: @[fakeShell], niriCompat: true)
        ],
      )
    )
    var runner = ShellRunner()
    defer:
      runner.stopTrackedShell("test cleanup")

    runner.switchShell(Model(), model, tmp / "niri.sock", "test spawn")
    runner.settleShellLifecycle(model, tmp / "niri.sock")

    let lines = readFile(behaviorLogPath()).strip().splitLines()
    let spawned =
      lines.mapIt(parseJson(it)).filterIt(it["event"].getStr() == "shell_spawned")
    check spawned.len == 1
    check spawned[0]["profile"].getStr() == "noctalia"
    check spawned[0]["niri_socket"].getStr() == tmp / "niri.sock"
    check spawned[0]["shim_ready"].getBool()
    check spawned[0]["overlay_ready"].getBool()
    check spawned[0]["compat_bin"].getStr() == tmp / "triad-compat-bin"
    check spawned[0]["niri_shim"].getStr() == tmp / "triad-compat-bin" / "niri"
    check readFile(envLogPath).strip() ==
      tmp / "triad.sock" & "|" & tmp / "niri.sock" & "|triad|triad|triad"

  test "Shell watchdog falls back when active tracked shell exits":
    let tmp = getTempDir() / ("triad-shell-watchdog-exit-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fake = tmp / "fake-shell"
    writeFile(
      fake,
      """
#!/bin/sh
if [ "$1" = "launch-dank" ]; then
  sleep 1
  exit 7
fi
sleep 5
""",
    )
    setFilePermissions(fake, {fpUserRead, fpUserWrite, fpUserExec})

    let model = Model(
      shells: ShellsConfig(
        configured: true,
        enabled: true,
        active: "dank",
        cycle: @["waybar", "dank"],
        watchdog: ShellWatchdogConfig(
          enabled: true, fallback: "waybar", exclusiveFocusTimeoutMs: 30000
        ),
        profiles: @[
          ShellProfileConfig(
            name: "dank", launch: @[fake, "launch-dank"], stop: @[fake, "stop-dank"]
          ),
          ShellProfileConfig(name: "waybar", launch: @[fake, "launch-waybar"]),
        ],
      )
    )
    var runner = ShellRunner()
    runner.switchShell(Model(), model, tmp / "niri.sock", "test spawn")
    runner.settleShellLifecycle(model, tmp / "niri.sock")
    check runner.trackedShellRunning()

    sleep(1200)
    let fallback = runner.pollShellWatchdog(model, 2000)
    check fallback.isSome
    check fallback.get() == "waybar"
    check runner.trackedProcess == nil

  test "Shell watchdog falls back when the active shell never starts":
    let tmp = getTempDir() / ("triad-shell-launch-fail-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)
    let broken = tmp / "broken-shell"
    writeFile(broken, "#!/bin/sh\nexit 127\n")
    setFilePermissions(broken, {fpUserRead, fpUserWrite, fpUserExec})

    let model = Model(
      shells: ShellsConfig(
        configured: true,
        enabled: true,
        active: "broken",
        cycle: @["broken", "good"],
        watchdog: ShellWatchdogConfig(
          enabled: true, fallback: "good", exclusiveFocusTimeoutMs: 30000
        ),
        profiles: @[
          ShellProfileConfig(name: "broken", launch: @[broken]),
          ShellProfileConfig(name: "good", launch: @[broken]),
        ],
      )
    )
    var runner = ShellRunner()
    runner.switchShell(Model(), model, tmp / "niri.sock", "test spawn")
    runner.settleShellLifecycle(model, tmp / "niri.sock")

    var fallback = none(string)
    for _ in 0 ..< 3 * (MaxShellRecoveryAttempts + 2):
      fallback = runner.pollShellWatchdog(model, 0)
      if fallback.isSome:
        break
      runner.nextRecoveryMs = 0
      discard runner.pollShellRecovery(model, tmp / "niri.sock", 0)
      runner.settleShellLifecycle(model, tmp / "niri.sock")
    check fallback == some("good")

  test "Shell watchdog falls back after exclusive layer focus timeout":
    let model = Model(
      layerFocusExclusive: true,
      shells: ShellsConfig(
        configured: true,
        enabled: true,
        active: "dank",
        watchdog: ShellWatchdogConfig(
          enabled: true, fallback: "waybar", exclusiveFocusTimeoutMs: 10
        ),
        profiles: @[
          ShellProfileConfig(name: "dank", launch: @["dms", "run"]),
          ShellProfileConfig(name: "waybar", launch: @["waybar"]),
        ],
      ),
    )
    var runner = ShellRunner()
    check runner.pollShellWatchdog(model, 1000).isNone
    let fallback = runner.pollShellWatchdog(model, 1011)
    check fallback.isSome
    check fallback.get() == "waybar"

  test "Shell startup leaves stale configured profiles untouched":
    let tmp = getTempDir() / ("triad-shell-startup-cleanup-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fake = tmp / "fake-shell"
    let logPath = tmp / "calls.log"
    writeFile(
      fake,
      """
#!/bin/sh
printf '%s\n' "$*" >> "$TRIAD_FAKE_SHELL_LOG"
if [ "$1" = "launch-noctalia" ]; then
  sleep 5
fi
exit 0
""",
    )
    setFilePermissions(fake, {fpUserRead, fpUserWrite, fpUserExec})

    let oldLog = getEnv("TRIAD_FAKE_SHELL_LOG", "")
    putEnv("TRIAD_FAKE_SHELL_LOG", logPath)
    defer:
      putEnv("TRIAD_FAKE_SHELL_LOG", oldLog)

    let model = Model(
      shells: ShellsConfig(
        configured: true,
        enabled: true,
        active: "noctalia",
        profiles: @[
          ShellProfileConfig(
            name: "noctalia",
            launch: @[fake, "launch-noctalia"],
            stop: @[fake, "stop-noctalia"],
          ),
          ShellProfileConfig(
            name: "waybar", launch: @[fake], stop: @[fake, "stop-waybar"]
          ),
          ShellProfileConfig(name: "dank", launch: @[fake], stop: @[fake, "stop-dank"]),
        ],
      )
    )
    var runner = ShellRunner(spawnPending: true)
    defer:
      runner.stopTrackedShell("test cleanup")

    runner.spawnPendingShell(model, tmp / "niri.sock", "initial manage")
    runner.settleShellLifecycle(model, tmp / "niri.sock")

    let calls = readFile(logPath).splitLines().filterIt(it.len > 0)
    check calls == @["launch-noctalia"]

  test "Shell unchanged reload can recover untracked active profile":
    var runner = ShellRunner()
    check runner.needsShellRecovery(singleShellModel(@["missing-shell"]))
    check not runner.needsShellRecovery(
      singleShellModel(@["missing-shell"], enabled = false)
    )

  test "Shell spawn handoff refreshes configured profile":
    let tmp = getTempDir() / ("triad-shell-handoff-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fakeShell = tmp / "fake-shell"
    let logPath = tmp / "calls.log"
    writeFile(
      fakeShell,
      """
#!/bin/sh
printf '%s\n' "$*" >> "$TRIAD_FAKE_SHELL_LOG"
exit "${TRIAD_FAKE_SHELL_EXIT:-0}"
""",
    )
    setFilePermissions(fakeShell, {fpUserRead, fpUserWrite, fpUserExec})

    let oldLog = getEnv("TRIAD_FAKE_SHELL_LOG", "")
    let oldExit = getEnv("TRIAD_FAKE_SHELL_EXIT", "")
    putEnv("TRIAD_FAKE_SHELL_LOG", logPath)
    putEnv("TRIAD_FAKE_SHELL_EXIT", "0")
    defer:
      putEnv("TRIAD_FAKE_SHELL_LOG", oldLog)
      putEnv("TRIAD_FAKE_SHELL_EXIT", oldExit)

    var runner = ShellRunner(spawnPending: true)
    let model = singleShellModel(@[fakeShell, "launch"], @[fakeShell, "stop"])

    runner.spawnPendingShell(model, tmp / "niri.sock", "test")
    runner.settleShellLifecycle(model, tmp / "niri.sock")

    let calls = readFile(logPath)
    check calls.count("launch") >= 2
    check calls.count("stop") == 0

  test "Shell double handoff schedules recovery until tracked":
    let tmp = getTempDir() / ("triad-shell-recovery-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fake = writeFakeRecoveringShell(tmp)

    let oldLog = getEnv("TRIAD_FAKE_SHELL_LOG", "")
    let oldState = getEnv("TRIAD_FAKE_SHELL_STATE", "")
    let oldHandoffs = getEnv("TRIAD_FAKE_SHELL_HANDOFFS", "")
    putEnv("TRIAD_FAKE_SHELL_LOG", fake.logPath)
    putEnv("TRIAD_FAKE_SHELL_STATE", fake.statePath)
    putEnv("TRIAD_FAKE_SHELL_HANDOFFS", "2")
    defer:
      putEnv("TRIAD_FAKE_SHELL_LOG", oldLog)
      putEnv("TRIAD_FAKE_SHELL_STATE", oldState)
      putEnv("TRIAD_FAKE_SHELL_HANDOFFS", oldHandoffs)

    var runner = ShellRunner(spawnPending: true)
    let model = singleShellModel(@[fake.fakeShell, "launch"], @[fake.fakeShell, "stop"])
    defer:
      runner.stopTrackedShell("test cleanup")

    runner.spawnPendingShell(model, tmp / "niri.sock", "test")
    runner.settleShellLifecycle(model, tmp / "niri.sock")

    check runner.recoveryPending
    check runner.recoveryAttempts == 0
    check readFile(fake.statePath).strip() == "2"

    var recoveryLoops = 0
    while runner.recoveryPending and recoveryLoops < 4:
      runner.nextRecoveryMs = 0
      discard runner.pollShellRecovery(model, tmp / "niri.sock", 0)
      runner.settleShellLifecycle(model, tmp / "niri.sock")
      inc recoveryLoops
    check not runner.recoveryPending
    check runner.trackedShellRunning()
    check parseInt(readFile(fake.statePath).strip()) >= 3

    let calls = readFile(fake.logPath)
    check calls.count("stop") == 0

  test "Shell recovery cleans up a stale instance once after repeated handoffs":
    let tmp = getTempDir() / ("triad-shell-recovery-exhaust-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fake = writeFakeRecoveringShell(tmp)

    let oldLog = getEnv("TRIAD_FAKE_SHELL_LOG", "")
    let oldState = getEnv("TRIAD_FAKE_SHELL_STATE", "")
    let oldHandoffs = getEnv("TRIAD_FAKE_SHELL_HANDOFFS", "")
    putEnv("TRIAD_FAKE_SHELL_LOG", fake.logPath)
    putEnv("TRIAD_FAKE_SHELL_STATE", fake.statePath)
    putEnv("TRIAD_FAKE_SHELL_HANDOFFS", "99")
    defer:
      putEnv("TRIAD_FAKE_SHELL_LOG", oldLog)
      putEnv("TRIAD_FAKE_SHELL_STATE", oldState)
      putEnv("TRIAD_FAKE_SHELL_HANDOFFS", oldHandoffs)

    var runner = ShellRunner(spawnPending: true)
    let model = singleShellModel(@[fake.fakeShell, "launch"], @[fake.fakeShell, "stop"])

    runner.spawnPendingShell(model, tmp / "niri.sock", "test")
    runner.settleShellLifecycle(model, tmp / "niri.sock")
    check runner.recoveryPending

    var recoveryLoops = 0
    while runner.recoveryPending and recoveryLoops < MaxShellRecoveryAttempts + 2:
      runner.nextRecoveryMs = 0
      discard runner.pollShellRecovery(model, tmp / "niri.sock", 0)
      runner.settleShellLifecycle(model, tmp / "niri.sock")
      inc recoveryLoops
    check runner.recoveryPending
    let calls = readFile(fake.logPath)
    check calls.count("stop") == 1

  test "Final recovery attempt keeps a healthy shell tracked":
    let tmp = getTempDir() / ("triad-shell-recovery-final-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fake = writeFakeRecoveringShell(tmp)
    let oldLog = getEnv("TRIAD_FAKE_SHELL_LOG", "")
    let oldState = getEnv("TRIAD_FAKE_SHELL_STATE", "")
    let oldHandoffs = getEnv("TRIAD_FAKE_SHELL_HANDOFFS", "")
    putEnv("TRIAD_FAKE_SHELL_LOG", fake.logPath)
    putEnv("TRIAD_FAKE_SHELL_STATE", fake.statePath)
    putEnv("TRIAD_FAKE_SHELL_HANDOFFS", "0")
    defer:
      putEnv("TRIAD_FAKE_SHELL_LOG", oldLog)
      putEnv("TRIAD_FAKE_SHELL_STATE", oldState)
      putEnv("TRIAD_FAKE_SHELL_HANDOFFS", oldHandoffs)

    var runner = ShellRunner(spawnPending: true)
    let model = singleShellModel(@[fake.fakeShell, "launch"], @[fake.fakeShell, "stop"])
    defer:
      runner.stopTrackedShell("test cleanup")
      if runner.pendingLaunchActive:
        runner.pendingLaunch.process.closeProcessHandle()
        runner.pendingLaunchActive = false

    runner.recoveryPending = true
    runner.recoveryAttempts = MaxShellRecoveryAttempts - 1
    runner.recoveryReason = "test"
    runner.nextRecoveryMs = 0

    discard runner.pollShellRecovery(model, tmp / "niri.sock", 0)
    check runner.pendingLaunchActive
    runner.settleShellLifecycle(model, tmp / "niri.sock")
    check runner.trackedShellRunning()

  test "Shell config reload handoff schedules recovery":
    let tmp = getTempDir() / ("triad-shell-config-recovery-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fake = writeFakeRecoveringShell(tmp)

    let oldLog = getEnv("TRIAD_FAKE_SHELL_LOG", "")
    let oldState = getEnv("TRIAD_FAKE_SHELL_STATE", "")
    let oldHandoffs = getEnv("TRIAD_FAKE_SHELL_HANDOFFS", "")
    putEnv("TRIAD_FAKE_SHELL_LOG", fake.logPath)
    putEnv("TRIAD_FAKE_SHELL_STATE", fake.statePath)
    putEnv("TRIAD_FAKE_SHELL_HANDOFFS", "1")
    defer:
      putEnv("TRIAD_FAKE_SHELL_LOG", oldLog)
      putEnv("TRIAD_FAKE_SHELL_STATE", oldState)
      putEnv("TRIAD_FAKE_SHELL_HANDOFFS", oldHandoffs)

    var runner = ShellRunner()
    let model = singleShellModel(@[fake.fakeShell, "launch"], @[fake.fakeShell, "stop"])
    defer:
      runner.stopTrackedShell("test cleanup")

    runner.switchShell(Model(), model, tmp / "niri.sock", "config reload recovery")
    runner.settleShellLifecycle(model, tmp / "niri.sock")
    check not runner.recoveryPending
    check runner.trackedShellRunning()
    check readFile(fake.statePath).strip() == "2"

  test "Shell failed spawn preserves stale configured profile":
    let tmp = getTempDir() / ("triad-shell-failed-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let fakeShell = tmp / "fake-shell"
    let logPath = tmp / "calls.log"
    writeFile(
      fakeShell,
      """
#!/bin/sh
printf '%s\n' "$*" >> "$TRIAD_FAKE_SHELL_LOG"
if [ "$1" = "stop" ]; then
  exit 0
fi
exit "${TRIAD_FAKE_SHELL_EXIT:-9}"
""",
    )
    setFilePermissions(fakeShell, {fpUserRead, fpUserWrite, fpUserExec})

    let oldLog = getEnv("TRIAD_FAKE_SHELL_LOG", "")
    let oldExit = getEnv("TRIAD_FAKE_SHELL_EXIT", "")
    putEnv("TRIAD_FAKE_SHELL_LOG", logPath)
    putEnv("TRIAD_FAKE_SHELL_EXIT", "9")
    defer:
      putEnv("TRIAD_FAKE_SHELL_LOG", oldLog)
      putEnv("TRIAD_FAKE_SHELL_EXIT", oldExit)

    var runner = ShellRunner(spawnPending: true)
    let model = singleShellModel(@[fakeShell, "launch"], @[fakeShell, "stop"])

    runner.spawnPendingShell(model, tmp / "niri.sock", "test")
    runner.settleShellLifecycle(model, tmp / "niri.sock")

    let calls = readFile(logPath)
    check calls.contains("launch")
    check not calls.contains("stop")

  test "shell overlay is generated from terminal desktop metadata":
    let tmp = getTempDir() / ("triad-shell-overlay-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let appRoot = tmp / "apps"
    createDir(appRoot)
    writeFile(
      appRoot / "DemoTerm.desktop",
      """
[Desktop Entry]
Type=Application
Name=Demo Term
Exec=demo-term --new-window
Icon=demo-term
StartupWMClass=DemoTerm
Categories=System;TerminalEmulator;
""",
    )
    let iconRoot = tmp / "iconsrc"
    createDir(iconRoot / "icons" / "hicolor" / "scalable" / "apps")
    writeFile(
      iconRoot / "icons" / "hicolor" / "scalable" / "apps" / "demo-term.svg",
      """<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48"/>""",
    )

    let oldDataHome = getEnv("XDG_DATA_HOME", "")
    let oldDataDirs = getEnv("XDG_DATA_DIRS", "")
    putEnv("XDG_DATA_HOME", iconRoot)
    putEnv("XDG_DATA_DIRS", "")
    defer:
      putEnv("XDG_DATA_HOME", oldDataHome)
      putEnv("XDG_DATA_DIRS", oldDataDirs)

    let binDir = tmp / "bin"
    createDir(binDir)
    let fakeRsvg = binDir / "rsvg-convert"
    writeFile(fakeRsvg, "#!/bin/sh\nsleep 30\n")
    setFilePermissions(fakeRsvg, {fpUserRead, fpUserWrite, fpUserExec})
    let oldPath = getEnv("PATH", "")
    putEnv("PATH", binDir & PathSep & oldPath)
    var overlayProcesses: seq[Process] = @[]
    defer:
      putEnv("PATH", oldPath)
      for process in overlayProcesses:
        process.kill()
        process.close()

    let index = buildAppIdentityIndex([appRoot])
    let overlayStart = monotonicMs()
    let overlay = installShellOverlay(tmp / "runtime", index)
    check monotonicMs() - overlayStart < 500'i64
    check overlay.ok
    check overlay.pendingProcesses.len >= 1
    overlayProcesses = overlay.pendingProcesses
    let generatedApp = overlay.sharePath / "applications" / "triad-demoterm.desktop"
    check fileExists(generatedApp)
    check readFile(generatedApp).contains("Exec=demo-term --new-window")

  test "text IPC remains Triad-native":
    let msg = parseTextCommand("focus-workspace 2")
    check msg.isSome
    check msg.get().kind == MsgKind.CmdFocusWorkspaceIndex
    check msg.get().workspaceIndex == 2
    check parseTextCommand("power-off-monitors").get().kind ==
      MsgKind.CmdPowerOffMonitors
    check parseTextCommand("power-on-monitors").get().kind == MsgKind.CmdPowerOnMonitors
    let powerOffMonitor = parseTextCommand("power-off-monitor DP-3").get()
    check powerOffMonitor.kind == MsgKind.CmdPowerOffMonitor
    check powerOffMonitor.outputTarget == "DP-3"
    let powerOnMonitor = parseTextCommand("power-on-monitor DP-3").get()
    check powerOnMonitor.kind == MsgKind.CmdPowerOnMonitor
    check powerOnMonitor.outputTarget == "DP-3"
    check parseTextCommand("mmsg -g -A").isNone

  test "Niri compat shell launch does not wait for a stale socket":
    let tmp = getTempDir() / ("triad-niri-ready-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let staleSocket = tmp / "niri.sock"
    writeFile(staleSocket, "stale")
    let fake = writeFakeRecoveringShell(tmp)

    let oldRuntimeDir = getEnv("XDG_RUNTIME_DIR", "")
    let oldLog = getEnv("TRIAD_FAKE_SHELL_LOG", "")
    let oldState = getEnv("TRIAD_FAKE_SHELL_STATE", "")
    let oldHandoffs = getEnv("TRIAD_FAKE_SHELL_HANDOFFS", "")
    putEnv("XDG_RUNTIME_DIR", tmp)
    putEnv("TRIAD_FAKE_SHELL_LOG", fake.logPath)
    putEnv("TRIAD_FAKE_SHELL_STATE", fake.statePath)
    putEnv("TRIAD_FAKE_SHELL_HANDOFFS", "0")
    defer:
      putEnv("TRIAD_FAKE_SHELL_LOG", oldLog)
      putEnv("TRIAD_FAKE_SHELL_STATE", oldState)
      putEnv("TRIAD_FAKE_SHELL_HANDOFFS", oldHandoffs)
      putEnv("XDG_RUNTIME_DIR", oldRuntimeDir)

    var runner = ShellRunner(spawnPending: true)
    let model = singleShellModel(
      @[fake.fakeShell, "launch"], @[fake.fakeShell, "stop"], niriCompat = true
    )
    defer:
      runner.stopTrackedShell("test cleanup")

    let started = monotonicMs()
    runner.spawnPendingShell(model, staleSocket, "test")
    runner.settleShellLifecycle(model, staleSocket)
    let elapsedMs = monotonicMs() - started

    check elapsedMs < 1000'i64
    check runner.trackedShellRunning()

suite "injectable shell lifecycle":
  test "tracked shell stops are reaped with an injectable handle":
    var runner = ShellRunner()
    runner.setTrackedProcessHandle(newFakeProcessHandle(999), "test-shell")
    check runner.trackedShellRunning()

    runner.stopTrackedShell("test cleanup")
    check runner.trackedProcess == nil
    check runner.terminatingShells.len == 1
    runner.terminatingShells[0].process.setFakeExitCode(0)
    runner.advanceTerminatingShells(1'i64)
    check runner.terminatingShells.len == 0

  test "released shell pid is reaped":
    var runner = ShellRunner()
    let process = startProcess("/bin/true", options = {poParentStreams})
    runner.setTrackedProcessHandle(newProcessHandle(process), "test-shell")
    runner.releaseTrackedShell("test cleanup")
    check runner.releasedPids.len == 1
    sleep(50)
    runner.advanceReleasedShells()
    check runner.releasedPids.len == 0

  test "fake launch promotes to tracked shell at deadline":
    var runner = ShellRunner()
    let model = singleShellModel(@["fake-shell", "launch"], @[])
    let handle = newFakeProcessHandle(1001)
    runner.queueFakeShellLaunch(
      handle, model.shells.profiles[0], model.shells, "niri.sock", "test", nowMs = 0'i64
    )
    runner.advanceShellLifecycle(model, "niri.sock", 300'i64)
    check runner.trackedProcess == handle
    check runner.trackedShellName == "test-shell"

  test "fake launch exit schedules recovery":
    var runner = ShellRunner()
    let model = singleShellModel(@["fake-shell", "launch"], @[])
    let handle = newFakeProcessHandle(1002)
    handle.setFakeExitCode(7)
    runner.queueFakeShellLaunch(
      handle, model.shells.profiles[0], model.shells, "niri.sock", "test", nowMs = 0'i64
    )
    runner.advanceShellLifecycle(model, "niri.sock", 1'i64)
    check runner.recoveryPending
    check not runner.pendingLaunchActive

  test "failed immediate restart keeps bounded recovery":
    let tmp = getTempDir() / ("triad-shell-restart-recovery-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)

    let launcher = tmp / "fake-shell"
    let model = singleShellModel(@[launcher], @[])
    var runner = ShellRunner()
    let handle = newFakeProcessHandle(1005)
    handle.setFakeExitCode(7)
    runner.queueFakeShellLaunch(
      handle,
      model.shells.profiles[0],
      model.shells,
      "niri.sock",
      "test",
      nowMs = 0'i64,
      retryAllowed = true,
    )
    runner.recoveryAttempts = 2

    runner.advanceShellLifecycle(model, "niri.sock", 1'i64)
    check not runner.pendingLaunchActive
    check runner.recoveryPending
    check runner.recoveryAttempts == 2
    check runner.nextRecoveryMs > 1'i64

    writeFile(launcher, "#!/bin/sh\nexec /bin/sleep 2\n")
    setFilePermissions(launcher, {fpUserRead, fpUserWrite, fpUserExec})
    runner.nextRecoveryMs = 0
    check runner.pollShellRecovery(model, "niri.sock", 0)
    runner.settleShellLifecycle(model, "niri.sock")
    check runner.trackedShellRunning()
    runner.stopTrackedShell("test cleanup")

  test "stopping a profile cancels its pending launch":
    var runner = ShellRunner()
    let model = singleShellModel(@["fake-shell", "launch"], @[])
    let handle = newFakeProcessHandle(1003)
    runner.queueFakeShellLaunch(
      handle, model.shells.profiles[0], model.shells, "niri.sock", "test", nowMs = 0'i64
    )
    var disabled = model
    disabled.shells.enabled = false
    runner.switchShell(model, disabled, "niri.sock", "disable shell")
    check not runner.pendingLaunchActive
    check runner.terminatingShells.len == 1
    check runner.terminatingShells[0].process == handle
    runner.advanceShellLifecycle(model, "niri.sock", 300'i64)
    check runner.trackedProcess == nil

  test "shell manager shutdown cancels a launch that is still pending":
    var runner = ShellRunner()
    let model = singleShellModel(@["fake-shell", "launch"], @[])
    let handle = newFakeProcessHandle(1004)
    runner.queueFakeShellLaunch(
      handle, model.shells.profiles[0], model.shells, "niri.sock", "test", nowMs = 0'i64
    )

    runner.stopShellsForShutdown()

    check not runner.pendingLaunchActive
    check runner.terminatingShells.len == 1
    check runner.terminatingShells[0].process == handle
    check runner.trackedProcess == nil

  test "recovery poll leaves a pending final launch for lifecycle advance":
    var runner = ShellRunner()
    let model = singleShellModel(@["fake-shell", "launch"], @[])
    let handle = newFakeProcessHandle(1004)
    runner.queueFakeShellLaunch(
      handle, model.shells.profiles[0], model.shells, "niri.sock", "test", nowMs = 0'i64
    )
    runner.recoveryPending = true
    runner.recoveryAttempts = MaxShellRecoveryAttempts
    runner.nextRecoveryMs = 0
    check not runner.pollShellRecovery(model, "niri.sock", 0)
    check runner.pendingLaunchActive
    check runner.recoveryPending
    check runner.recoveryAttempts == MaxShellRecoveryAttempts
    handle.setFakeExitCode(7)
    runner.advanceShellLifecycle(model, "niri.sock", 1'i64)
    check runner.staleLaunchDetected
    check runner.recoveryPending
    check runner.recoveryAttempts == MaxShellRecoveryAttempts
    runner.nextRecoveryMs = 0
    discard runner.pollShellRecovery(model, "niri.sock", 2'i64)
    check runner.staleCleanupAttempted
    check runner.recoveryAttempts == 0

  test "shell stop commands are reaped without blocking":
    let tmp = getTempDir() / ("triad-stop-command-" & $getCurrentProcessId())
    if dirExists(tmp):
      removeDir(tmp)
    createDir(tmp)
    defer:
      if dirExists(tmp):
        removeDir(tmp)
    let stopCommand = tmp / "slow-stop"
    writeFile(stopCommand, "#!/bin/sh\nsleep 30\n")
    setFilePermissions(stopCommand, {fpUserRead, fpUserWrite, fpUserExec})

    let previous = singleShellModel(@["/bin/true", "launch"], @[stopCommand, "stop"])
    var disabled = previous
    disabled.shells.enabled = false
    var runner = ShellRunner()
    let started = monotonicMs()
    runner.switchShell(previous, disabled, "niri.sock", "test stop")
    check monotonicMs() - started < 200'i64
    check runner.stopCommands.len == 1

    let deadline = monotonicMs() + 1000'i64
    while runner.stopCommands.len > 0 and monotonicMs() < deadline:
      runner.advanceStopCommands(monotonicMs())
      sleep(5)
    check runner.stopCommands.len == 0
