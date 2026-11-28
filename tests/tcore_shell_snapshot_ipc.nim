import tcore_support
import ../src/core/native_layout_codec
import ../src/core/niri_state
import ../src/ipc/niri_compat

suite "Core Runtime Logic: shell snapshot ipc":
  test "Shell snapshot exposes active workspace focus globally":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 2))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "browser", title: "Two")
    )

    var snapshot = model.shellSnapshot()
    let focused = snapshot.windows.filterIt(it.isFocused)
    check snapshot.activeWorkspaceIdx == 2
    check focused.len == 1
    check focused[0].id == 2
    check focused[0].workspaceIdx == 2
    check snapshot.workspaces[0].focusedWindow == 1
    check snapshot.workspaces[1].focusedWindow == 2

    let tag2 = model.tagForSlot(2)
    let col2 = model.columnAt(tag2, 0)
    model.placeWindow(tag2, col2, WindowId(1))
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWindowById, focusWindowId: 1))

    snapshot = model.shellSnapshot()
    let activeFocused = snapshot.windows.filterIt(it.isFocused)
    check activeFocused.len == 1
    check activeFocused[0].id == 1
    check activeFocused[0].workspaceIdx == 2
    check activeFocused[0].tagId.isSome
    check activeFocused[0].tagId.get() == 2
    model.requireTagShellSemantics("active workspace focus scenario")

  test "Window focus broadcasts active window change":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "term", title: "Two")
    )

    let effects =
      model.updateModel(Msg(kind: MsgKind.CmdFocusWindowById, focusWindowId: 1))
    let activeWindowEvent = effects.filterIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WorkspaceActiveWindowChanged")
    )
    check activeWindowEvent.len == 1
    let payload = parseJson(activeWindowEvent[0].jsonPayload)
    check payload["WorkspaceActiveWindowChanged"]["workspace_id"].getInt() == 1
    check payload["WorkspaceActiveWindowChanged"]["active_window_id"].getInt() == 1
    check effects.anyIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WindowFocusChanged")
    )
    check not effects.anyIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WorkspacesChanged")
    )

  test "Minimize changes broadcast targeted window state":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "browser", title: "Two")
    )

    let minimizeEffects = model.updateModel(Msg(kind: MsgKind.CmdMinimize))
    let minimizeUpdates = minimizeEffects.filterIt(
      it.kind == EffectKind.EffBroadcastWindowChanged and it.broadcastWindowId == 2
    )
    check minimizeUpdates.len == 1
    check minimizeUpdates[0].broadcastNiriWindowChanged
    check not minimizeEffects.anyIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WindowsChanged")
    )

    let restoreEffects =
      model.updateModel(Msg(kind: MsgKind.CmdFocusWindowById, focusWindowId: 2))
    let restoreUpdates = restoreEffects.filterIt(
      it.kind == EffectKind.EffBroadcastWindowChanged and it.broadcastWindowId == 2
    )
    check restoreUpdates.len == 1
    check restoreUpdates[0].broadcastNiriWindowChanged
    check restoreEffects.hasFocusEffect(2)
    check not restoreEffects.anyIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WindowsChanged")
    )

  test "Niri FocusWindow restores minimized target incrementally":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "browser", title: "Two")
    )
    discard model.updateModel(Msg(kind: MsgKind.CmdMinimize))

    let request = handleNiriRequest(
      """{"Action":{"FocusWindow":{"id":2}}}""", model.shellSnapshot()
    )
    check request.handled
    check request.messages.len == 1
    check request.messages[0].kind == MsgKind.CmdFocusWindowById
    check request.messages[0].focusWindowId == 2

    let effects = model.updateModel(request.messages[0])
    check not model.snapshotWindow(2).isMinimized
    check model.snapshotWindow(2).isFocused
    check effects.hasFocusEffect(2)
    check effects.anyIt(
      it.kind == EffectKind.EffBroadcastWindowChanged and it.broadcastWindowId == 2 and
        it.broadcastNiriWindowChanged
    )

  test "Shell snapshot exposes output refresh rate":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlOutputDimensions, outputId: 1, width: 1920, height: 1080)
    )
    model.applyMsg(
      Msg(
        kind: MsgKind.WlOutputRefreshRate, refreshOutputId: 1, outputRefreshRate: 144000
      )
    )
    model.applyMsg(
      Msg(
        kind: MsgKind.WlOutputPhysicalMetadata,
        metadataOutputId: 1,
        outputPhysicalWidth: 600,
        outputPhysicalHeight: 340,
        outputTransform: 1,
      )
    )
    model.applyMsg(Msg(kind: MsgKind.WlOutputScale, scaleOutputId: 1, outputScale: 2.0))

    let snapshot = model.shellSnapshot()
    check snapshot.outputs.len == 1
    check snapshot.outputs[0].refreshRate == 144000
    check snapshot.outputs[0].physicalWidth == 600
    check snapshot.outputs[0].physicalHeight == 340
    check snapshot.outputs[0].scale == 2.0'f32
    check snapshot.outputs[0].transform == 1

    let output = triadOutputsJson(snapshot)[0]
    check output["physical_width"].getInt() == 600
    check output["physical_height"].getInt() == 340
    check output["scale"].getFloat() == 2.0
    check output["transform"].getStr() == "90"

  test "Native Triad layout state exposes shell workspace fields":
    var model = configuredModel()
    model.applyMsg(Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term"))

    let snapshot = model.shellSnapshot()
    let layout = triadLayoutStateJson(snapshot)
    let workspace = layout["workspaces"][0]

    check workspace["output"].getStr() == snapshot.workspaces[0].outputName
    check workspace["is_output_visible"].getBool() ==
      snapshot.workspaces[0].isOutputVisible
    check workspace["occupied"].getBool() == snapshot.workspaces[0].occupied

  test "Native Triad state exposes keyboard layout fields":
    var model = initRuntimeStateFromConfig(
      Config(
        input: InputConfig(
          keyboard:
            InputKeyboardConfig(xkb: InputXkbConfig(layoutSet: true, layout: "us,de"))
        )
      )
    ).model

    let state = triadStateJson(model.shellSnapshot())

    check state["keyboard_layouts"].len == 2
    check state["keyboard_layouts"][0].getStr() == "us"
    check state["keyboard_layouts"][1].getStr() == "de"
    check state["current_keyboard_layout_idx"].getInt() == 0

  test "Workspace focus broadcasts activation with workspace snapshot":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 2))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "browser", title: "Two")
    )

    let effects =
      model.updateModel(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 1))
    let activationEvents = effects.filterIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WorkspaceActivated")
    )
    check activationEvents.len == 1
    let activation = parseJson(activationEvents[0].jsonPayload)["WorkspaceActivated"]
    check activation["id"].getInt() == 1
    check activation["focused"].getBool()
    let workspaceEvents = effects.filterIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WorkspacesChanged")
    )
    check workspaceEvents.len == 1
    let workspaces =
      parseJson(workspaceEvents[0].jsonPayload)["WorkspacesChanged"]["workspaces"]
    check workspaces[0]["id"].getInt() == 1
    check workspaces[0]["is_active"].getBool()
    check workspaces[0]["is_focused"].getBool()
    check workspaces[1]["id"].getInt() == 2
    check not workspaces[1]["is_active"].getBool()
    check not workspaces[1]["is_focused"].getBool()
    check not effects.anyIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WindowsChanged")
    )
    model.requireTagShellSemantics("workspace focus broadcast scenario")

  test "Niri workspace JSON separates output-visible from globally focused":
    var model = initRuntimeStateFromConfig(
      Config(workspaces: WorkspaceConfig(defaultCount: 3))
    ).model
    model.applyMsg(
      Msg(kind: MsgKind.WlOutputDimensions, outputId: 1, width: 1000, height: 700)
    )
    model.applyMsg(Msg(kind: MsgKind.WlOutputName, nameOutputId: 1, outputName: "DP-1"))
    model.applyMsg(
      Msg(kind: MsgKind.WlOutputDimensions, outputId: 2, width: 1000, height: 700)
    )
    model.applyMsg(Msg(kind: MsgKind.WlOutputName, nameOutputId: 2, outputName: "DP-2"))
    model.applyMsg(
      Msg(
        kind: MsgKind.WlOutputPosition, positionOutputId: 2, outputX: 1000, outputY: 0
      )
    )
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 2))
    model.applyMsg(Msg(kind: MsgKind.CmdMoveWorkspaceToOutput, outputTarget: "DP-2"))

    let workspaces = niriWorkspacesJson(model.shellSnapshot())
    let visible = workspaces.getElems().filterIt(it["is_active"].getBool())
    let focused = workspaces.getElems().filterIt(it["is_focused"].getBool())

    check visible.len == 2
    check focused.len == 1
    check focused[0]["idx"].getInt() == 2
    check visible.anyIt(it["output"].getStr() == "DP-1")
    check visible.anyIt(it["output"].getStr() == "DP-2")

  test "Workspace output move broadcasts shell workspace and native state changes":
    var model = initRuntimeStateFromConfig(
      Config(workspaces: WorkspaceConfig(defaultCount: 2))
    ).model
    model.applyMsg(
      Msg(kind: MsgKind.WlOutputDimensions, outputId: 1, width: 1000, height: 700)
    )
    model.applyMsg(Msg(kind: MsgKind.WlOutputName, nameOutputId: 1, outputName: "DP-3"))
    model.applyMsg(
      Msg(kind: MsgKind.WlOutputDimensions, outputId: 2, width: 1000, height: 700)
    )
    model.applyMsg(Msg(kind: MsgKind.WlOutputName, nameOutputId: 2, outputName: "DP-2"))
    model.applyMsg(
      Msg(
        kind: MsgKind.WlOutputPosition, positionOutputId: 2, outputX: 1000, outputY: 0
      )
    )
    model.applyMsg(Msg(kind: MsgKind.WlWindowCreated, windowId: 10, appId: "source"))

    let effects = model.updateModel(
      Msg(kind: MsgKind.CmdMoveWorkspaceToOutput, outputTarget: "DP-2")
    )

    check effects.anyIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WorkspacesChanged")
    )
    check effects.anyIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WindowsChanged")
    )
    check effects.anyIt(
      it.kind == EffectKind.EffBroadcastTriadJson and it.triadEventName == "layout"
    )
    check effects.anyIt(
      it.kind == EffectKind.EffBroadcastTriadJson and it.triadEventName == "state"
    )

    let workspaces = niriWorkspacesJson(model.shellSnapshot()).getElems()
    check workspaces.anyIt(
      it["id"].getInt() == 1 and it["output"].getStr() == "DP-2" and
        it["is_active"].getBool()
    )
    check workspaces.anyIt(
      it["output"].getStr() == "DP-3" and it["is_active"].getBool()
    )

  test "Niri workspace JSON keeps empty configured workspaces visible":
    var model = initRuntimeStateFromConfig(
      Config(
        workspaces: WorkspaceConfig(defaultCount: 3),
        tagRules: @[TagRule(tagId: 4, name: "chat"), TagRule(tagId: 5, name: "media")],
      )
    ).model

    let workspaces = niriWorkspacesJson(model.shellSnapshot()).getElems()

    check workspaces.anyIt(
      it["id"].getInt() == 4 and it["name"].getStr() == "chat" and
        it["is_configured"].getBool()
    )
    check workspaces.anyIt(
      it["id"].getInt() == 5 and it["name"].getStr() == "media" and
        it["is_configured"].getBool()
    )

  test "Shell snapshot keeps output-visible empty dynamic workspace":
    var model = initRuntimeStateFromConfig(
      Config(workspaces: WorkspaceConfig(defaultCount: 3))
    ).model
    model.applyMsg(
      Msg(kind: MsgKind.WlOutputDimensions, outputId: 1, width: 1000, height: 700)
    )
    model.applyMsg(Msg(kind: MsgKind.WlOutputName, nameOutputId: 1, outputName: "DP-1"))
    model.applyMsg(
      Msg(kind: MsgKind.WlOutputDimensions, outputId: 2, width: 1000, height: 700)
    )
    model.applyMsg(Msg(kind: MsgKind.WlOutputName, nameOutputId: 2, outputName: "DP-2"))

    let second = model.outputForExternal(ExternalOutputId(2))
    let dynamicTag = model.ensureWorkspaceSlot(4)
    discard model.setOutputTag(second, dynamicTag)
    model.refreshVisibleWorkspaceSlots()

    let snapshot = model.shellSnapshot()
    check snapshot.workspaces.anyIt(
      it.tagId == 4 and it.outputName == "DP-2" and it.isOutputVisible and
        not it.occupied
    )
    model.requireTagShellSemantics("output-visible empty dynamic workspace scenario")

  test "Shell snapshot hides trailing empty dynamic workspace":
    var model = configuredModel()
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 3))
    model.applyMsg(Msg(kind: MsgKind.CmdFocusTagRight))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "Slot4")
    )
    model.refreshVisibleWorkspaceSlots()

    check model.visibleWorkspaceSlots().find(5'u32) != -1

    let snapshot = model.shellSnapshot()
    check snapshot.workspaces.anyIt(it.tagId == 4 and it.occupied)
    check not snapshot.workspaces.anyIt(it.tagId == 5)
    check not snapshot.workspaces.anyIt(it.outputName == "triad-0")
    model.requireTagShellSemantics("hidden trailing dynamic workspace scenario")

  test "Empty dynamic workspaces prune after focus leaves":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 3))
    model.applyMsg(Msg(kind: MsgKind.CmdFocusTagRight))

    var snapshot = model.shellSnapshot()
    check snapshot.activeTag == 4
    check snapshot.workspaces.anyIt(it.tagId == 4)
    model.requireTagShellSemantics("empty dynamic active scenario")

    let pruneEffects =
      model.updateModel(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 2))
    snapshot = model.shellSnapshot()
    check snapshot.activeTag == 2
    check not snapshot.workspaces.anyIt(it.tagId == 4)
    check pruneEffects.anyIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WorkspacesChanged")
    )
    model.requireTagShellSemantics("empty dynamic pruned scenario")

  test "Niri workspace down action opens dynamic workspace":
    var model = configuredModel()
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 3))

    let action = handleNiriRequest(
      """{"Action":{"FocusWorkspaceDown":null}}""", model.shellSnapshot()
    )
    check action.handled
    check action.messages.len == 1
    check action.messages[0].kind == MsgKind.CmdFocusTagRight

    let effects = model.updateModel(action.messages[0])
    let snapshot = model.shellSnapshot()
    check snapshot.activeTag == 4
    check snapshot.workspaces.anyIt(it.tagId == 4 and it.isActive)
    let workspaceEvents = effects.filterIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WorkspacesChanged")
    )
    check workspaceEvents.len == 1
    let workspaces =
      parseJson(workspaceEvents[0].jsonPayload)["WorkspacesChanged"]["workspaces"]
    check workspaces.getElems().anyIt(
      it["id"].getInt() == 4 and it["is_active"].getBool()
    )
    model.requireTagShellSemantics("niri dynamic workspace action scenario")

  test "Scratchpad restore returns window to previous workspace":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdMoveToScratchpad))
    model.requireTagShellSemantics("scratchpad hidden scenario")

    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 2))
    model.applyMsg(Msg(kind: MsgKind.CmdRestoreScratchpad))

    let snapshot = model.shellSnapshot()
    let focused = snapshot.windows.filterIt(it.isFocused)
    check focused.len == 1
    check focused[0].id == 1
    check focused[0].workspaceIdx == 1
    check snapshot.activeWorkspaceIdx == 1
    check model.placementForWindowOnTag(model.tagForSlot(1), WindowId(1)).isSome
    check model.placementForWindowOnTag(model.tagForSlot(2), WindowId(1)).isNone
    model.requireTagShellSemantics("scratchpad restored scenario")

  test "Scratchpad toggle cycles standard windows in send order":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "term", title: "Two")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdMoveToScratchpad))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 3, appId: "term", title: "Three")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdMoveToScratchpad))

    var effects = model.updateModel(Msg(kind: MsgKind.CmdToggleScratchpad))
    check model.scratchpadVisible()
    check model.focusedWindowId() == 2
    check effects.hasFocusEffect(2)

    effects = model.updateModel(Msg(kind: MsgKind.CmdToggleScratchpad))
    check not model.scratchpadVisible()
    check model.focusedWindowId() == 1
    check effects.hasFocusEffect(1)

    effects = model.updateModel(Msg(kind: MsgKind.CmdToggleScratchpad))
    check model.scratchpadVisible()
    check model.focusedWindowId() == 3
    check effects.hasFocusEffect(3)

    discard model.updateModel(Msg(kind: MsgKind.CmdToggleScratchpad))
    effects = model.updateModel(Msg(kind: MsgKind.CmdToggleScratchpad))
    check model.scratchpadVisible()
    check model.focusedWindowId() == 2
    check effects.hasFocusEffect(2)
    model.requireTagShellSemantics("scratchpad cycle scenario")

  test "Scratchpad toggle focuses shown window and restores workspace focus":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "term", title: "Two")
    )

    discard model.updateModel(Msg(kind: MsgKind.CmdMoveToScratchpad))
    check model.activeWorkspaceFocusId() == 1

    var effects = model.updateModel(Msg(kind: MsgKind.CmdToggleScratchpad))
    check model.scratchpadVisible()
    check model.focusedWindowId() == 2
    check effects.hasFocusEffect(2)

    effects = model.updateModel(Msg(kind: MsgKind.CmdToggleScratchpad))
    check not model.scratchpadVisible()
    check model.focusedWindowId() == 1
    check effects.hasFocusEffect(1)

  test "Move to scratchpad focuses last workspace-local focus":
    var model = configuredModel()
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 2))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "term", title: "Two")
    )
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 3, appId: "term", title: "Three")
    )
    discard model.updateModel(Msg(kind: MsgKind.CmdFocusWindowById, focusWindowId: 1))
    discard model.updateModel(Msg(kind: MsgKind.CmdFocusWindowById, focusWindowId: 2))
    discard model.updateModel(Msg(kind: MsgKind.CmdFocusWindowById, focusWindowId: 3))

    let effects = model.updateModel(Msg(kind: MsgKind.CmdMoveToScratchpad))

    check not model.scratchpadVisible()
    check model.focusedWindowId() == 2
    check model.activeWorkspaceFocusId() == 2
    check effects.hasFocusEffect(2)
    check model.placementForWindowOnTag(model.tagForSlot(2), WindowId(3)).isNone
    model.requireTagShellSemantics("scratchpad move fallback focus scenario")

  test "Standard scratchpad toggle skips hidden named scratchpads":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "term", title: "Two")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdMoveToScratchpad))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 3, appId: "files", title: "Files")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdMoveToNamedScratchpad, scratchpadName: "files"))

    let effects = model.updateModel(Msg(kind: MsgKind.CmdToggleScratchpad))
    check model.scratchpadVisible()
    check model.focusedWindowId() == 2
    check effects.hasFocusEffect(2)
    model.requireTagShellSemantics("hidden named scratchpad skipped scenario")

  test "Standard scratchpad toggle hides visible named scratchpad first":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "term", title: "Two")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdMoveToScratchpad))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 3, appId: "files", title: "Files")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdMoveToNamedScratchpad, scratchpadName: "files"))
    model.applyMsg(Msg(kind: MsgKind.CmdToggleNamedScratchpad, scratchpadName: "files"))
    check model.scratchpadVisible()
    check model.focusedWindowId() == 3

    let effects = model.updateModel(Msg(kind: MsgKind.CmdToggleScratchpad))
    check model.scratchpadVisible()
    check model.focusedWindowId() == 2
    check effects.hasFocusEffect(2)
    model.requireTagShellSemantics("visible named scratchpad hidden scenario")

  test "Scratchpad restore with no visible window restores next standard candidate":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "term", title: "Two")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdMoveToScratchpad))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 3, appId: "term", title: "Three")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdMoveToScratchpad))

    let effects = model.updateModel(Msg(kind: MsgKind.CmdRestoreScratchpad))
    check not model.scratchpadVisible()
    check model.focusedWindowId() == 2
    check model.scratchpadWindowCount() == 1
    check model.placementForWindowOnTag(model.tagForSlot(1), WindowId(2)).isSome
    check model.placementForWindowOnTag(model.tagForSlot(1), WindowId(3)).isNone
    check effects.hasFocusEffect(2)
    model.requireTagShellSemantics("hidden scratchpad restore candidate scenario")

  test "Manage start keeps compositor focus on visible scratchpad":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "term", title: "Two")
    )

    discard model.updateModel(Msg(kind: MsgKind.CmdMoveToScratchpad))
    discard model.updateModel(Msg(kind: MsgKind.CmdToggleScratchpad))

    let effects = model.updateModel(Msg(kind: MsgKind.WlManageStart))
    check model.scratchpadVisible()
    check model.focusedWindowId() == 2
    check effects.hasFocusEffect(2)
    check not effects.hasFocusEffect(1)
    model.requireTagShellSemantics("scratchpad manage focus scenario")

  test "Manage start with unchanged normal focus is a no-op":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )

    let effects = model.updateModel(Msg(kind: MsgKind.WlManageStart))

    check effects.len == 0
    check model.focusedWindowId() == 1
    model.requireTagShellSemantics("normal manage no-op scenario")

  test "Clicking visible scratchpad reasserts compositor focus":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "term", title: "Two")
    )

    discard model.updateModel(Msg(kind: MsgKind.CmdMoveToScratchpad))
    discard model.updateModel(Msg(kind: MsgKind.CmdToggleScratchpad))

    let effects =
      model.updateModel(Msg(kind: MsgKind.CmdFocusWindowById, focusWindowId: 2))
    check model.scratchpadVisible()
    check model.focusedWindowId() == 2
    check effects.hasFocusEffect(2)
    model.requireTagShellSemantics("scratchpad click focus scenario")

  test "Window rule opens named scratchpad hidden until toggled":
    var model = initRuntimeStateFromConfig(
      Config(
        workspaces: WorkspaceConfig(defaultCount: 3),
        windowRules: @[
          WindowRule(
            appIdMatch: "st-yazi",
            defaultWorkspaces: @[2'u32, 3'u32],
            openNamedScratchpad: "files",
          )
        ],
      )
    ).model
    model.applyMsg(
      Msg(kind: MsgKind.WlOutputDimensions, outputId: 0, width: 1000, height: 700)
    )

    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 10, appId: "st-yazi", title: "Files")
    )

    let winId = model.windowForExternal(ExternalWindowId(10))
    check winId != NullWindowId
    check model.scratchpadWindowCount() == 1
    check model.namedScratchpadWindow("files") == winId
    check not model.scratchpadVisible()
    check not model.firstWindowPosition(winId).found
    check model.placementForWindowOnTag(model.tagForSlot(2), winId).isNone
    check model.placementForWindowOnTag(model.tagForSlot(3), winId).isNone
    check model.shellSnapshot().windows.anyIt(uint32(it.id) == 10 and it.tagId.isNone)

    let effects = model.updateModel(
      Msg(kind: MsgKind.CmdToggleNamedScratchpad, scratchpadName: "files")
    )

    check model.scratchpadVisible()
    check model.activeScratchpadWindow() == winId
    check effects.hasFocusEffect(10)
    check model.instructionGeom(10).w > 0
    model.requireTagShellSemantics("named scratchpad rule scenario")

  test "Closing transient window keeps focus on active workspace":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "brave", title: "Browser")
    )
    model.applyMsg(
      Msg(
        kind: MsgKind.WlWindowCreated, windowId: 2, appId: "thunar", title: "Pictures"
      )
    )
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 2))
    model.applyMsg(
      Msg(
        kind: MsgKind.WlWindowCreated, windowId: 3, appId: "kitty", title: "Terminal A"
      )
    )
    model.applyMsg(
      Msg(
        kind: MsgKind.WlWindowCreated, windowId: 4, appId: "kitty", title: "Terminal B"
      )
    )

    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 1))
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWindowById, focusWindowId: 2))
    model.applyMsg(
      Msg(
        kind: MsgKind.WlWindowCreated,
        windowId: 5,
        appId: "image-viewer",
        title: "Screenshot",
      )
    )

    let effects =
      model.updateModel(Msg(kind: MsgKind.WlWindowDestroyed, destroyedId: 5))

    check model.shellSnapshot().activeTag == 1
    check model.activeWorkspaceFocusId() == 2
    check model.focusedWindowId() == 2
    check effects.hasFocusEffect(2)
    check not effects.hasFocusEffect(3)
    check not effects.hasFocusEffect(4)
    model.requireTagShellSemantics("transient close local focus scenario")

  test "Closing last dynamic workspace window still collapses workspace":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "One")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 3))
    model.applyMsg(Msg(kind: MsgKind.CmdFocusTagRight))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "term", title: "Dynamic")
    )

    let effects =
      model.updateModel(Msg(kind: MsgKind.WlWindowDestroyed, destroyedId: 2))
    let snapshot = model.shellSnapshot()

    check snapshot.activeTag == 3
    check not snapshot.workspaces.anyIt(it.tagId == 4)
    check not effects.hasFocusEffect(1)
    model.requireTagShellSemantics("dynamic close collapse scenario")

  test "Occupied dynamic workspace keeps number after earlier empty slot prunes":
    var model = configuredModel()
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 3))
    model.applyMsg(Msg(kind: MsgKind.CmdFocusTagRight))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "Slot4")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdFocusTagRight))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "term", title: "Slot5")
    )
    # Active = slot 5, window 1 on slot 4, window 2 on slot 5
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 4))
    discard model.updateModel(Msg(kind: MsgKind.WlWindowDestroyed, destroyedId: 1))

    let snapshot = model.shellSnapshot()
    # Slot 4 pruned; occupied slot 5 keeps its number.
    check snapshot.activeTag == 3
    let occupied = snapshot.workspaces.filterIt(it.occupied)
    check occupied.len == 1
    check occupied[0].tagId == 5
    check not snapshot.workspaces.anyIt(it.tagId == 4)
    check not snapshot.workspaces.anyIt(it.tagId >= 6)
    model.requireTagShellSemantics("dynamic slot roll single scenario")

  test "Middle dynamic workspace prune preserves later slot numbers":
    var model = configuredModel()
    model.applyMsg(Msg(kind: MsgKind.CmdFocusWorkspaceIndex, workspaceIndex: 3))
    model.applyMsg(Msg(kind: MsgKind.CmdFocusTagRight))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "term", title: "Slot4")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdFocusTagRight))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 2, appId: "term", title: "Slot5")
    )
    model.applyMsg(Msg(kind: MsgKind.CmdFocusTagRight))
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 3, appId: "term", title: "Slot6")
    )
    # Active = slot 6, windows on 4, 5, 6; close window on slot 5 (middle gap)
    discard model.updateModel(Msg(kind: MsgKind.WlWindowDestroyed, destroyedId: 2))

    let snapshot = model.shellSnapshot()
    # Slot 5 pruned; occupied slot 6 keeps its number.
    check snapshot.activeTag == 6
    let occupied = snapshot.workspaces.filterIt(it.occupied)
    check occupied.len == 2
    check occupied.anyIt(it.tagId == 4)
    check occupied.anyIt(it.tagId == 6)
    check not snapshot.workspaces.anyIt(it.tagId == 5)
    check not snapshot.workspaces.anyIt(it.tagId >= 7)
    model.requireTagShellSemantics("dynamic slot roll gap scenario")

  test "Overview order deduplicates multi-tag windows":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 1, appId: "app", title: "One")
    )
    let tag2 = model.tagForSlot(2)
    let col2 = model.addColumn(tag2)
    model.placeWindow(tag2, col2, WindowId(1))

    model.applyMsg(Msg(kind: MsgKind.CmdOpenOverview))

    check model.overviewWindowIds() == @[WindowId(1)]
    check model.selectedOverviewWindow() == WindowId(1)

  test "Configured defaults place floating windows":
    var model = configuredModel()
    let (nextModel, _) = model.update(
      Msg(
        kind: MsgKind.WlWindowCreated, windowId: 130, appId: "float-me", title: "Tool"
      )
    )
    let snapshot = nextModel.shellSnapshot()

    check snapshot.windows.len == 1
    check snapshot.windows[0].widthProportion == 0.8'f32
    check snapshot.windows[0].heightProportion == 0.6'f32
    check snapshot.windows[0].isFloating
    check snapshot.workspaces[0].masterCount == 2
    check snapshot.workspaces[0].masterSplitRatio == 0.65'f32
    check snapshot.workspaces[0].columns.len == 0

  test "Window rule fixed floating size overrides ratio size":
    var model = initRuntimeStateFromConfig(
      Config(
        workspaces: WorkspaceConfig(defaultCount: 3),
        windowRules: @[
          WindowRule(
            appIdMatch: "fixed-float",
            openFloating: true,
            floating: WindowRuleFloatingConfig(
              widthRatioSet: true,
              widthRatio: 0.25,
              widthSet: true,
              width: 900,
              heightRatioSet: true,
              heightRatio: 0.5,
            ),
          )
        ],
      )
    ).model
    model.applyMsg(
      Msg(kind: MsgKind.WlOutputDimensions, outputId: 0, width: 1000, height: 700)
    )
    model.applyMsg(
      Msg(
        kind: MsgKind.WlWindowCreated,
        windowId: 131,
        appId: "fixed-float",
        title: "Tool",
      )
    )
    let win = model.windowData(model.windowForExternal(ExternalWindowId(131))).get()

    check win.isFloating
    check win.floatingGeom.w == 900
    check win.floatingGeom.h == 350

  test "Window rule fixed floating size respects rule bounds":
    var model = initRuntimeStateFromConfig(
      Config(
        workspaces: WorkspaceConfig(defaultCount: 3),
        windowRules: @[
          WindowRule(
            appIdMatch: "bounded-float",
            openFloating: true,
            maxWidthSet: true,
            maxWidth: 700,
            minHeightSet: true,
            minHeight: 500,
            floating: WindowRuleFloatingConfig(
              widthSet: true, width: 900, heightSet: true, height: 420
            ),
          )
        ],
      )
    ).model
    model.applyMsg(
      Msg(
        kind: MsgKind.WlWindowCreated,
        windowId: 132,
        appId: "bounded-float",
        title: "Tool",
      )
    )
    let win = model.windowData(model.windowForExternal(ExternalWindowId(132))).get()

    check win.isFloating
    check win.floatingGeom.w == 700
    check win.floatingGeom.h == 500

  test "Window rule marks matching windows as shortcut-inhibiting":
    var model = configuredModel()
    let (nextModel, _) = model.update(
      Msg(
        kind: MsgKind.WlWindowCreated,
        windowId: 140,
        appId: "qemu-system-x86_64",
        title: "Void",
      )
    )
    let snapshot = nextModel.shellSnapshot()

    check snapshot.windows.len == 1
    check snapshot.windows[0].keyboardShortcutsInhibit

  test "Live restore parser accepts native schema only":
    let native = parseLiveRestoreJson(
      """
{
  "schema": "triad-live-restore-v2",
  "active_tag": 2,
  "focused_window": 10,
  "tags": [
    {"id": 2, "layout_mode": "Deck", "columns": [
      {"windows": [10], "width_proportion": 0.6, "scroller_single_proportion": 0.7, "is_full_width": true}
    ], "split_nodes": [
      {"id": 1, "kind": 1, "parent": 0, "children": [2, 3], "mode": "split-v", "last_split_mode": "split-v", "weight": 1.0, "window": 0},
      {"id": 2, "kind": 0, "parent": 1, "children": [], "mode": 0, "last_split_mode": 0, "weight": 0.5, "window": 10}
    ]}
  ],
  "windows": [
    {"id": 10, "tag_id": 2, "app_id": "term", "manual_floating_position": true, "return_to_floating": true},
    {"id": 11, "tag_id": 2, "app_id": "old-term"}
  ]
}
"""
    )
    check native.isSome
    check native.get().activeTag == 2
    check native.get().tags[2].layoutMode == LayoutMode.Deck
    check native.get().tags[2].columns[0].isFullWidth
    check native.get().tags[2].columns[0].scrollerSingleProportion == 0.7'f32
    check native.get().tags[2].splitNodes.len == 2
    check native.get().tags[2].splitNodes[0].mode == SplitTreeNodeMode.SplitV
    check native.get().tags[2].splitNodes[0].children == @[2'u32, 3'u32]
    check native.get().windows[10].appId == "term"
    check native.get().windows[10].manualFloatingPosition
    check not native.get().windows[11].manualFloatingPosition
    check native.get().windows[10].returnToFloating
    check not native.get().windows[11].returnToFloating

    let invalid = parseLiveRestoreJson("""{"workspaces":[{"id":1}]}""")
    check invalid.isNone

  test "Live restore JSON preserves split-tree nodes":
    var model = configuredModel()
    model.applyMsg(Msg(kind: MsgKind.WlWindowCreated, windowId: 10))
    model.applyMsg(
      Msg(kind: MsgKind.CmdSetNativeLayout, nativeLayout: nativeLayoutId("i3"))
    )
    model.applyMsg(Msg(kind: MsgKind.CmdSplitTreeSplitVertical))
    model.applyMsg(Msg(kind: MsgKind.WlWindowCreated, windowId: 11))

    let parsed = parseLiveRestoreJson(model.liveRestoreJson())
    check parsed.isSome
    check parsed.get().tags[1].splitNodes.len == 3
    check parsed.get().tags[1].splitNodes.anyIt(it.mode == SplitTreeNodeMode.SplitV)

    let layout = triadLayoutStateJson(model.shellSnapshot())
    let workspace = layout["workspaces"][0]
    check workspace["split_nodes"].len == 3
    check workspace["split_nodes"].getElems().anyIt(it["mode"].getStr() == "split-v")

  test "Niri window event includes focused workspace state":
    var model = configuredModel()
    let (_, effects) = model.update(
      Msg(
        kind: MsgKind.WlWindowCreated,
        windowId: 120,
        appId: "alacritty",
        title: "Alacritty",
      )
    )
    let event = effects.filterIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WindowOpenedOrChanged")
    )[0]
    let win = parseJson(event.jsonPayload)["WindowOpenedOrChanged"]["window"]

    check win["id"].getInt() == 120
    check win["workspace_id"].getInt() == 1
    check win["is_focused"].getBool()

  test "Renaming a workspace updates the native state stream":
    var model = configuredModel()
    let effects = model.updateModel(Msg(kind: MsgKind.CmdRenameTag, newName: "Web"))
    let updates = effects.filterIt(
      it.kind == EffectKind.EffBroadcastTriadJson and
        it.jsonPayload.contains("\"event\":\"state-changed\"")
    )
    check updates.len == 1
    let state = parseJson(updates[0].jsonPayload)["triad"]["state"]
    check state["layout"]["workspaces"][0]["name"].getStr() == "Web"

  test "Niri window title update stays incremental":
    var model = configuredModel()
    model.applyMsg(
      Msg(kind: MsgKind.WlWindowCreated, windowId: 120, appId: "alacritty", title: "A")
    )

    let effects = model.updateModel(
      Msg(kind: MsgKind.WlWindowTitle, titleWindowId: 120, updatedTitle: "B")
    )

    check effects.anyIt(
      it.kind == EffectKind.EffBroadcastWindowChanged and it.broadcastWindowId == 120
    )
    check effects.anyIt(
      it.kind == EffectKind.EffBroadcastWindowChanged and it.broadcastNiriWindowChanged
    )
    check not effects.anyIt(
      it.kind == EffectKind.EffBroadcastTriadJson and
        it.jsonPayload.contains("\"event\":\"state-changed\"")
    )
    check not effects.anyIt(it.kind == EffectKind.EffBroadcastJson)
    check not effects.anyIt(
      it.kind == EffectKind.EffBroadcastJson and
        it.jsonPayload.contains("WindowsChanged")
    )
