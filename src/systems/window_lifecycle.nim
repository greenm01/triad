import std/[json, options, tables]
import
  focus, outputs, placement, popup_tree, sticky_windows, window_policy, scratchpad,
  window_rules, window_state, workspaces
import ../core/layout_selection_codec
import ../core/native_layout_codec
import ../state/engine
import ../utils/behavior_log
from ../types/runtime_values import LayoutMode, ParentedRole, WindowRuleIdleInhibitMode

proc supportsOpenColumnMaximize(model: Model, tagId: TagId): bool =
  let tagOpt = model.tagData(tagId)
  tagOpt.isSome and tagOpt.get().customLayoutId.layoutIdString().len == 0 and
    tagOpt.get().nativeLayoutId.nativeLayoutIdString().len == 0 and
    tagOpt.get().layoutMode in {LayoutMode.Scroller, LayoutMode.VerticalScroller}

proc tagUsesSplitTree(model: Model, tagId: TagId): bool =
  let tagOpt = model.tagData(tagId)
  tagOpt.isSome and
    tagOpt.get().nativeLayoutId.nativeLayoutIdString() == SplitTreeLayoutId

proc applyOpenColumnMaximize(model: var Model, tagId: TagId, columnId: ColumnId): bool =
  if columnId == NullColumnId or not model.supportsOpenColumnMaximize(tagId):
    return false
  result = model.setColumnFullWidth(columnId, true)
  if result and tagId == model.activeTag:
    discard model.requestTagViewportRetarget(tagId)

proc placeSecondaryRuleTarget(
    model: var Model,
    slot: uint32,
    winId: WindowId,
    forcedLayout: int,
    columnWidthProportion, columnScrollerSingleProportion: float32,
    openColumnMaximized, pendingAdmission: bool,
): bool =
  let targetTag = model.ensureWorkspaceSlot(slot, forcedLayout)
  if targetTag == NullTagId or model.placementForWindowOnTag(targetTag, winId).isSome:
    return false
  if forcedLayout != 0:
    discard model.setTagLayout(
      targetTag, safeLayoutMode(forcedLayout, model.tag(targetTag).get().layoutMode)
    )
  let placedColumn = model.addPlacedWindowColumn(
    targetTag,
    winId,
    widthProportion = columnWidthProportion,
    scrollerSingleProportion = columnScrollerSingleProportion,
  )
  if openColumnMaximized:
    discard model.applyOpenColumnMaximize(targetTag, placedColumn)
  if not pendingAdmission and targetTag != model.activeTag:
    discard model.setTagFocus(targetTag, winId)
  true

proc visibleSlotForOutputId(model: Model, outputId: OutputId): uint32 =
  if outputId == NullOutputId or not model.hasOutput(outputId):
    return 0
  for mappedOutputId, tagId in model.outputTagsWithId():
    if mappedOutputId == outputId:
      let tagOpt = model.tagData(tagId)
      if tagOpt.isSome:
        return tagOpt.get().slot
  0

proc visibleSlotForOutputRule(model: Model, name: string): uint32 =
  let outputId = model.outputForTarget(name)
  if outputId == NullOutputId:
    return 0
  model.visibleSlotForOutputId(outputId)

proc selectedOutputWorkspaceSlot(model: Model): uint32 =
  let outputId =
    if model.activeOutput != NullOutputId and model.hasOutput(model.activeOutput):
      model.activeOutput
    elif model.primaryOutput != NullOutputId and model.hasOutput(model.primaryOutput):
      model.primaryOutput
    else:
      NullOutputId
  result = model.visibleSlotForOutputId(outputId)
  if result == 0:
    result = model.activeWorkspaceSlot()
  if result == 0:
    result = 1'u32

proc spawnContextWorkspaceSlot(model: Model, outputId: uint32, slot: uint32): uint32 =
  if slot != 0:
    return slot
  if outputId != 0:
    return model.visibleSlotForOutputId(OutputId(outputId))
  0'u32

proc remapWindowRuleOutput(
    model: var Model,
    targetTag: TagId,
    outputName: string,
    parentKnown, hasRestoredTag, hasRestoredWindow: bool,
): bool =
  if outputName.len == 0 or targetTag == NullTagId or targetTag == model.activeTag:
    return false
  if parentKnown or hasRestoredTag or hasRestoredWindow:
    return false

  let outputId = model.outputForTarget(outputName)
  if outputId == NullOutputId or outputId == model.primaryOutput:
    return false

  var duplicateOutputs: seq[OutputId] = @[]
  for mappedOutputId, mappedTagId in model.outputTagsWithId():
    if mappedOutputId != outputId and mappedOutputId != model.primaryOutput and
        mappedTagId == targetTag:
      duplicateOutputs.add(mappedOutputId)
  for mappedOutputId in duplicateOutputs:
    discard model.clearOutputTag(mappedOutputId)

  result = model.setOutputTag(outputId, targetTag)
  result = model.setTagOutput(targetTag, outputId) or result

proc restoredWindowId(model: Model, externalId: ExternalWindowId): WindowId =
  result = model.restoredWindowRef(externalId)
  if result != NullWindowId:
    return
  if model.restoreWindow(externalId).isSome:
    return NullWindowId
  result = model.windowForExternal(externalId)

proc restoredIdentityConflicts(
    restored: RestoredWindowData, appId, title, identifier: string
): bool =
  if restored.identifier.len > 0 and identifier.len > 0 and
      restored.identifier != identifier:
    return true
  if restored.appId.len > 0 and appId.len > 0 and restored.appId != appId:
    return true
  if restored.title.len > 0 and title.len > 0 and restored.title != title:
    return true
  false

proc directRestoreCompatible(
    restored: RestoredWindowData, appId, title, identifier: string
): bool =
  not restored.restoredIdentityConflicts(appId, title, identifier)

proc resolveRestoreHistories(model: var Model) =
  var focusHistory: seq[WindowId] = @[]
  for externalId in model.restoreFocusHistoryIds():
    let winId = model.restoredWindowId(externalId)
    if winId != NullWindowId:
      focusHistory.add(winId)
  if focusHistory.len > 0:
    discard model.replaceFocusHistory(focusHistory)

  var workspaceHistory: seq[TagId] = @[]
  for slot in model.restoreWorkspaceHistorySlots():
    let tagId = model.tagForSlot(slot)
    if tagId != NullTagId:
      workspaceHistory.add(tagId)
  if workspaceHistory.len > 0:
    discard model.replaceWorkspaceHistory(workspaceHistory)

proc syncRestoreOutputTags(model: var Model) =
  for slot, outputExt in model.restoreTagOutputsWithId():
    let outputId = model.outputForExternal(outputExt)
    let tagId = model.tagForSlot(slot)
    if outputId != NullOutputId and tagId != NullTagId:
      discard model.setTagOutput(tagId, outputId)

  for slot, target in model.restoreManualWorkspaceOutputTargets.pairs:
    let tagId = model.tagForSlot(slot)
    if tagId == NullTagId or target.len == 0:
      continue
    discard model.setManualWorkspaceOutputTarget(tagId, target)
    let outputId = model.outputForTarget(target)
    if outputId != NullOutputId:
      discard model.setTagOutput(tagId, outputId)

  for outputExt, slot in model.restoreOutputTagsWithId():
    let outputId = model.outputForExternal(outputExt)
    let tagId = model.tagForSlot(slot)
    if outputId != NullOutputId and tagId != NullTagId:
      discard model.setOutputTag(outputId, tagId)

proc materializeRestoredTarget(model: var Model, slot: uint32): TagId =
  if slot == 0:
    return NullTagId

  let existing = model.tagForSlot(slot)
  let restoredTag = model.restoreTag(slot)
  if existing != NullTagId:
    result = existing
  elif restoredTag.isSome:
    let restored = restoredTag.get()
    let focused = model.restoredWindowId(restored.focusedWindow)
    result = model.addTag(
      slot = slot,
      name = restored.name,
      layoutMode = restored.layoutMode,
      focusedWindow = focused,
      targetViewportXOffset = restored.targetViewportXOffset,
      currentViewportXOffset = restored.currentViewportXOffset,
      targetViewportYOffset = restored.targetViewportYOffset,
      currentViewportYOffset = restored.currentViewportYOffset,
      masterCount = restored.masterCount,
      masterSplitRatio = restored.masterSplitRatio,
    )
    for col in restored.columns:
      discard model.addColumn(
        result, col.widthProportion, col.isFullWidth, col.scrollerSingleProportion
      )
  else:
    result = model.ensureWorkspaceSlot(slot)

  if result != NullTagId and restoredTag.isSome:
    let restored = restoredTag.get()
    if restored.explicitlyCreated:
      model.markWorkspaceCreated(result)
    discard model.setTagRestoredState(
      result, restored.name, restored.layoutMode, restored.customLayoutId,
      restored.nativeLayoutId, restored.targetViewportXOffset,
      restored.currentViewportXOffset, restored.targetViewportYOffset,
      restored.currentViewportYOffset, restored.masterCount, restored.masterSplitRatio,
    )
    discard model.restoreTagFrames(result, restored)
    discard model.restoreTagBspNodes(result, restored)
    discard model.restoreTagSplitNodes(result, restored)
  if result != NullTagId:
    discard model.syncStickyWindowsForWorkspace(result)

proc ensureRestoredColumn(
    model: var Model, tagId: TagId, restoredTag: RestoredTagData, colIdx: int
): ColumnId =
  ## Restored columns are created only when a window comes back to them, in
  ## their saved order, so a column whose windows never return leaves no
  ## empty column behind.
  let known = model.restoreColumnIds.getOrDefault((tagId, colIdx), NullColumnId)
  if known != NullColumnId and model.columnIndexForTag(tagId, known) != 0:
    return known
  # Go before the first restored column that was saved after this one.
  var index = model.columnCountForTag(tagId)
  for key, columnId in model.restoreColumnIds.pairs:
    if key[0] == tagId and key[1] > colIdx:
      let position = int(model.columnIndexForTag(tagId, columnId))
      if position != 0:
        index = min(index, position - 1)
  result =
    if colIdx < restoredTag.columns.len:
      let saved = restoredTag.columns[colIdx]
      model.insertColumn(
        tagId, index, saved.widthProportion, saved.isFullWidth,
        saved.scrollerSingleProportion,
      )
    else:
      model.insertColumn(tagId, index, model.defaultColumnWidth())
  model.restoreColumnIds[(tagId, colIdx)] = result

proc placeRestoredWindow(
    model: var Model,
    targetSlot: uint32,
    restoredExternalId, externalId: ExternalWindowId,
    winId: WindowId,
): bool =
  let tagId = model.materializeRestoredTarget(targetSlot)
  if tagId == NullTagId:
    return false
  if model.placementForWindowOnTag(tagId, winId).isSome:
    return true

  let restoredTagOpt = model.restoreTag(targetSlot)
  if restoredTagOpt.isSome:
    let restoredTag = restoredTagOpt.get()
    var inserted = false
    for colIdx, restoredCol in restoredTag.columns:
      if restoredCol.windows.find(restoredExternalId) != -1:
        let columnId = model.ensureRestoredColumn(tagId, restoredTag, colIdx)
        discard model.moveWindowToColumn(
          tagId, winId, columnId, model.windowCountForColumn(columnId)
        )
        inserted = true
        break
    if not inserted:
      # A window that was in none of the saved columns (a floating window)
      # gets a column of its own after all of them.
      var colIdx = restoredTag.columns.len
      while model.restoreColumnIds.hasKey((tagId, colIdx)):
        inc colIdx
      let columnId = model.ensureRestoredColumn(tagId, restoredTag, colIdx)
      discard model.moveWindowToColumn(tagId, winId, columnId, 0)
    discard
      model.restoreWindowFramePlacement(tagId, restoredTag, restoredExternalId, winId)
    discard
      model.restoreWindowBspPlacement(tagId, restoredTag, restoredExternalId, winId)
    discard model.restoreWindowSplitTreePlacement(
      tagId, restoredTag, restoredExternalId, winId
    )
    let restoredFocused = model.restoredWindowId(restoredTag.focusedWindow)
    if restoredFocused != NullWindowId:
      discard model.setTagFocus(tagId, restoredFocused)
    elif restoredTag.focusedWindow == restoredExternalId:
      discard model.setTagFocus(tagId, winId)
    else:
      let tagOpt = model.tag(tagId)
      if tagOpt.isSome and tagOpt.get().focusedWindow == NullWindowId and
          restoredTag.focusedWindow == NullExternalWindowId:
        discard model.setTagFocus(tagId, winId)
  else:
    discard model.addPlacedWindowColumn(tagId, winId)
  true

proc applyRestoredWindowState(
    model: var Model, winId: WindowId, restored: RestoredWindowData
) =
  discard model.setWindowRestoredState(winId, restored)

proc syncRestoredSwallowRelations(model: var Model)

proc applyPendingRestore(
    model: var Model,
    externalId, restoredExternalId: ExternalWindowId,
    restored: RestoredWindowData,
): bool =
  let winId = model.windowForExternal(externalId)
  if winId == NullWindowId or restoredExternalId == NullExternalWindowId:
    return false

  var targetSlot = restored.slot
  if restoredExternalId == externalId:
    let externalSlot = model.consumeRestoreTagSlot(externalId)
    if externalSlot.found:
      targetSlot = externalSlot.slot
  else:
    let restoredSlot = model.consumeRestoreTagSlot(restoredExternalId)
    if restoredSlot.found:
      targetSlot = restoredSlot.slot

  discard model.consumeRestoreWindow(restoredExternalId)
  model.applyRestoredWindowState(winId, restored)
  discard model.recordRestoreWindowRef(restoredExternalId, winId)
  model.recordRestoredScratchpad(restoredExternalId, winId)

  let restoresFocusedWindow =
    model.restoreFocusedWindowPending() and
    restoredExternalId == model.restoreFocusedWindowId()
  let restoredScratchpad =
    restored.slot == 0 and model.restoredScratchpadContains(restoredExternalId)
  if restored.isUnmanagedGlobal:
    discard model.removeWindowFromAllTagsAndRefreshFocus(winId)
  elif not restoredScratchpad and targetSlot != 0:
    discard model.removeWindowFromAllTagsAndRefreshFocus(winId)
    discard model.placeRestoredWindow(targetSlot, restoredExternalId, externalId, winId)
    if restored.isSticky:
      discard model.syncStickyWindow(winId, model.tagForSlot(targetSlot))
    if restoresFocusedWindow:
      let tagId = model.tagForSlot(targetSlot)
      if tagId != NullTagId:
        discard model.setTagFocus(tagId, winId)
  elif restoredScratchpad:
    discard model.setWindowSticky(winId, false)

  if restoresFocusedWindow and targetSlot == model.activeWorkspaceSlot():
    let tagId = model.tagForSlot(targetSlot)
    if tagId != NullTagId and model.tag(tagId).isSome and
        model.tag(tagId).get().focusedWindow == winId:
      discard model.recordFocus(winId)
      discard model.clearRestoreFocusedWindow(restoredExternalId)

  model.resolveRestoreHistories()
  model.syncRestoreOutputTags()
  model.syncRestoredSwallowRelations()
  true

proc applyRestoredFallbackScreen(model: var Model, state: PendingRestoreState) =
  if model.outputsCount() > 0 or model.screenWidth > 0 or model.screenHeight > 0:
    return

  var fallbackW = 0'i32
  var fallbackH = 0'i32
  for _, win in state.windows.pairs:
    if win.actualW > fallbackW:
      fallbackW = win.actualW
    if win.actualH > fallbackH:
      fallbackH = win.actualH

  if fallbackW > 0 and fallbackH > 0:
    discard model.setScreenSize(fallbackW, fallbackH)

proc applyLiveRestore*(model: var Model, state: PendingRestoreState) =
  model.outputStartupFocusResolved = true
  discard model.loadRestoreState(state)
  model.applyRestoredFallbackScreen(state)
  for slot, _ in state.tags.pairs:
    discard model.materializeRestoredTarget(slot)
  var targetSlot = state.activeSlot
  if targetSlot != 0:
    var activeHasRestoredWindow = false
    for _, slot in state.tagByWindow.pairs:
      if slot == targetSlot:
        activeHasRestoredWindow = true
        break
    if not activeHasRestoredWindow and not state.tags.hasKey(targetSlot) and
        targetSlot > model.defaultWorkspaceCount():
      let fallback = model.lowerWorkspaceFallback(targetSlot)
      if fallback != 0 and fallback != targetSlot:
        targetSlot = fallback
    let tagId = model.materializeRestoredTarget(targetSlot)
    if tagId != NullTagId:
      discard model.setActiveWorkspace(tagId)
      if model.primaryOutput != NullOutputId:
        discard model.syncPrimaryOutputTag()
  model.resolveRestoreHistories()
  model.syncRestoreOutputTags()
  model.syncRestoredSwallowRelations()
  if model.outputsCount() > 0:
    discard model.clearSettledRestoreState()
  discard model.syncPrimaryOutputTag()
  model.refreshVisibleWorkspaceSlots()

proc newWindowColumnIndex(model: Model, tagId: TagId, isFloating: bool): int =
  result = high(int)
  if isFloating or tagId == NullTagId or tagId != model.activeTag:
    return

  let tagOpt = model.tagData(tagId)
  if tagOpt.isNone or tagOpt.get().layoutMode != LayoutMode.Scroller:
    return

  let focused = tagOpt.get().focusedWindow
  let focusedOpt = model.windowData(focused)
  if focused == NullWindowId or focusedOpt.isNone or focusedOpt.get().isFloating:
    return

  let placementOpt = model.placementForWindowOnTag(tagId, focused)
  if placementOpt.isNone:
    return

  let colIdx = model.columnIndexForTag(tagId, placementOpt.get().columnId)
  if colIdx == 0:
    return
  result = int(colIdx)

proc windowCanSwallow*(model: Model, host, child: WindowId): bool =
  if host == NullWindowId or child == NullWindowId or host == child:
    return false
  let hostOpt = model.windowData(host)
  let childOpt = model.windowData(child)
  if hostOpt.isNone or childOpt.isNone:
    return false
  let hostWin = hostOpt.get()
  let childWin = childOpt.get()
  if not hostWin.windowAdmitted() or not childWin.windowAdmitted():
    return false
  if not hostWin.isTerminal or hostWin.isFloating or hostWin.isSticky or
      hostWin.isMinimized or model.swallowingWindow(host) != NullWindowId:
    return false
  if childWin.pid <= 0 or hostWin.pid <= 0 or childWin.isTerminal or
      not childWin.allowSwallow or childWin.isFloating or childWin.isSticky or
      childWin.parentExternalId != NullExternalWindowId:
    return false
  model.firstWindowPosition(host).found

proc applySwallow*(model: var Model, host, child: WindowId): bool =
  if not model.windowCanSwallow(host, child):
    return false

  var hostTags: seq[TagId] = @[]
  for tagId, winId, _ in model.placementsWithId():
    if winId == host:
      hostTags.add(tagId)
  if hostTags.len == 0:
    return false

  for tagId in hostTags:
    discard model.replacePlacedWindow(tagId, host, child)
  discard model.setSwallowRelation(host, child)
  if model.activeTag != NullTagId and
      model.placementForWindowOnTag(model.activeTag, child).isSome:
    discard model.setTagFocus(model.activeTag, child)
    discard model.recordFocus(child)
  true

proc restoreSwallowedHost*(model: var Model, child: WindowId): bool =
  let host = model.swallowedByWindow(child)
  if host == NullWindowId:
    return false
  if model.windowData(host).isNone or model.windowData(child).isNone:
    discard model.clearSwallowRelationForChild(child)
    return false

  var childTags: seq[TagId] = @[]
  for tagId, winId, _ in model.placementsWithId():
    if winId == child:
      childTags.add(tagId)
  for tagId in childTags:
    discard model.replacePlacedWindow(tagId, child, host)

  discard model.clearSwallowRelationForChild(child)
  if model.activeTag != NullTagId and
      model.placementForWindowOnTag(model.activeTag, host).isSome:
    discard model.setTagFocus(model.activeTag, host)
    discard model.recordFocus(host)
  true

proc syncRestoredSwallowRelations(model: var Model) =
  for hostExternalId, childExternalId in model.restoreSwallowingWithId():
    let host = model.windowForExternal(hostExternalId)
    let child = model.windowForExternal(childExternalId)
    if host == NullWindowId or child == NullWindowId:
      continue
    if model.windowData(host).isNone or model.windowData(child).isNone:
      continue
    if model.swallowedByWindow(child) == host:
      continue
    let currentChild = model.swallowingWindow(host)
    if currentChild != NullWindowId and currentChild != child:
      continue

    var hostTags: seq[TagId] = @[]
    for tagId, winId, _ in model.placementsWithId():
      if winId == host:
        hostTags.add(tagId)
    for tagId in hostTags:
      if model.placementForWindowOnTag(tagId, child).isSome:
        discard model.removeWindowFromTag(tagId, host)
      else:
        discard model.replacePlacedWindow(tagId, host, child)
    if hostTags.len > 0 or model.firstWindowPosition(child).found:
      discard model.setSwallowRelation(host, child)
      if model.activeTag != NullTagId and
          model.placementForWindowOnTag(model.activeTag, child).isSome:
        discard model.setTagFocus(model.activeTag, child)
        discard model.recordFocus(child)

proc createWindowForExternal*(
    model: var Model,
    externalId: ExternalWindowId,
    appId, title: string,
    identifier = "",
    pid = 0'i32,
    parentExternalId = NullExternalWindowId,
    swallowHostExternalId = NullExternalWindowId,
    deferAdmission = false,
    spawnContextOutputId = 0'u32,
    spawnContextSlot = 0'u32,
): WindowId =
  if externalId == NullExternalWindowId:
    return NullWindowId

  var hasRestoredTag = false
  var hasRestoredWindow = false
  var restoredExternalId = externalId
  var restored = RestoredWindowData()
  discard model.clearSettledRestoreState()
  let restoreFocusPending =
    model.restoreFocusedWindowPending() or model.restoreWindowCount() > 0
  var targetSlot = model.selectedOutputWorkspaceSlot()

  if model.restoreWindowCount() > 0:
    let matched = model.findRestoredWindowByIdentity(appId, title, identifier)
    if matched != NullExternalWindowId:
      let matchedRestore = model.consumeRestoreWindow(matched)
      if matchedRestore.isNone:
        return NullWindowId
      restored = matchedRestore.get()
      restoredExternalId = matched
      hasRestoredWindow = true
      if restored.slot != 0:
        targetSlot = restored.slot
        hasRestoredTag = true
    else:
      let directRestore = model.restoreWindow(externalId)
      if directRestore.isSome and
          directRestore.get().directRestoreCompatible(appId, title, identifier):
        let consumed = model.consumeRestoreWindow(externalId)
        if consumed.isNone:
          return NullWindowId
        restored = consumed.get()
        hasRestoredWindow = true
        if restored.slot != 0:
          targetSlot = restored.slot
          hasRestoredTag = true

  if hasRestoredWindow and restoredExternalId == externalId:
    let externalSlot = model.consumeRestoreTagSlot(externalId)
    if externalSlot.found:
      targetSlot = externalSlot.slot
      hasRestoredTag = targetSlot != 0
      restoredExternalId = externalId
  elif hasRestoredWindow and restoredExternalId != externalId:
    let restoredSlot = model.consumeRestoreTagSlot(restoredExternalId)
    if restoredSlot.found:
      targetSlot = restoredSlot.slot
      hasRestoredTag = targetSlot != 0

  let ruleMatch = model.windowRuleFor(appId, title)
  let parentedRole =
    if ruleMatch.found: ruleMatch.rule.parentedRole else: ParentedRole.Dialog
  let ruleOpensUnmanagedGlobal =
    ruleMatch.found and not hasRestoredWindow and ruleMatch.rule.openUnmanagedGlobalSet and
    ruleMatch.rule.openUnmanagedGlobal
  let ruleTargetSlots =
    if ruleMatch.found and ruleMatch.rule.defaultSlots.len > 0:
      ruleMatch.rule.defaultSlots
    elif ruleMatch.found and ruleMatch.rule.defaultSlot != 0:
      @[ruleMatch.rule.defaultSlot]
    else:
      @[]
  let ruleForcesSlot = ruleTargetSlots.len > 0
  let ruleOutputSlot =
    if ruleMatch.found:
      model.visibleSlotForOutputRule(ruleMatch.rule.openOnOutput)
    else:
      0'u32
  let opensNamedScratchpad =
    ruleMatch.found and not hasRestoredWindow and not hasRestoredTag and
    not ruleOpensUnmanagedGlobal and ruleMatch.rule.openNamedScratchpad.len > 0
  if ruleForcesSlot and not hasRestoredTag:
    targetSlot = ruleTargetSlots[0]
  elif ruleOutputSlot != 0 and not hasRestoredTag:
    targetSlot = ruleOutputSlot
  let forcedLayout = if ruleMatch.found: ruleMatch.rule.forcedLayout else: 0
  let parentKnown =
    parentExternalId != NullExternalWindowId and
    model.windowForExternal(parentExternalId) != NullWindowId
  let parentOpensFloating =
    if ruleMatch.found and ruleMatch.rule.openFloatingSet:
      ruleMatch.rule.openFloating
    else:
      true
  let parentSlot = model.parentWorkspaceSlot(parentExternalId)
  let parentOverrides =
    parentSlot != 0 and not hasRestoredTag and not ruleForcesSlot and
    parentedRole != ParentedRole.Plain
  if parentOverrides:
    targetSlot = parentSlot
  let spawnSlot =
    model.spawnContextWorkspaceSlot(spawnContextOutputId, spawnContextSlot)
  let spawnContextApplies =
    spawnSlot != 0 and not hasRestoredTag and not ruleForcesSlot and ruleOutputSlot == 0 and
    not parentOverrides
  if spawnContextApplies:
    targetSlot = spawnSlot
  let openSticky =
    ruleMatch.found and ruleMatch.rule.openOnAllWorkspacesSet and
    ruleMatch.rule.openOnAllWorkspaces and not opensNamedScratchpad and
    not ruleOpensUnmanagedGlobal and
    (not parentKnown or parentedRole == ParentedRole.Plain)

  var isFullscreen = false
  var isMaximized = false
  var fullscreenOutput = NullExternalOutputId
  var openColumnMaximized = false
  if ruleMatch.found and not hasRestoredWindow:
    if ruleMatch.rule.openFullscreenSet:
      isFullscreen = ruleMatch.rule.openFullscreen
    if ruleMatch.rule.openMaximizedToEdgesSet:
      isMaximized = ruleMatch.rule.openMaximizedToEdges
    if ruleMatch.rule.openMaximizedSet:
      openColumnMaximized = ruleMatch.rule.openMaximized
  if isFullscreen:
    isMaximized = false
    openColumnMaximized = false
    fullscreenOutput = model.chooseFullscreenOutput(NullExternalOutputId)
  elif isMaximized:
    openColumnMaximized = false

  var isFloating = false
  var isSticky = false
  var isOverlay = false
  var isUnmanagedGlobal = false
  var floatingGeom = GeometryRect()
  var shortcutInhibit = false
  var idleInhibitMode = WindowRuleIdleInhibitMode.IdleInhibitNone
  var isTerminal = false
  var allowSwallow = true
  var widthProportion = model.defaultWindowWidth()
  var heightProportion = model.defaultWindowHeight()
  var columnWidthProportion = 0.0'f32
  var columnScrollerSingleProportion = 0.0'f32
  if ruleMatch.found:
    if ruleMatch.rule.openFloatingSet:
      isFloating = ruleMatch.rule.openFloating
    if isFloating:
      floatingGeom = model.defaultFloatingGeom()
    shortcutInhibit = ruleMatch.rule.keyboardShortcutsInhibit
    idleInhibitMode = ruleMatch.rule.idleInhibitMode
    isTerminal = ruleMatch.rule.terminal
    allowSwallow = ruleMatch.rule.allowSwallow
    if ruleMatch.rule.openOverlaySet:
      isOverlay = ruleMatch.rule.openOverlay
    if ruleMatch.rule.openUnmanagedGlobalSet:
      isUnmanagedGlobal = ruleMatch.rule.openUnmanagedGlobal
    if not hasRestoredWindow:
      if ruleMatch.rule.defaultWindowWidthSet:
        widthProportion = clampDefaultWindowProportion(
          ruleMatch.rule.defaultWindowWidth, widthProportion
        )
      if ruleMatch.rule.defaultWindowHeightSet:
        heightProportion = clampDefaultWindowProportion(
          ruleMatch.rule.defaultWindowHeight, heightProportion
        )
      if ruleMatch.rule.defaultColumnWidthSet:
        columnWidthProportion = clampProportion(ruleMatch.rule.defaultColumnWidth)
      if ruleMatch.rule.scrollerProportionSet:
        columnWidthProportion = clampProportion(ruleMatch.rule.scrollerProportion)
      if ruleMatch.rule.scrollerSingleProportionSet:
        columnScrollerSingleProportion = ruleMatch.rule.scrollerSingleProportion
  if hasRestoredWindow:
    isFloating = restored.isFloating
    isSticky = restored.isSticky
    isUnmanagedGlobal = restored.isUnmanagedGlobal
    floatingGeom = restored.floatingGeom
  elif openSticky:
    isSticky = true
  elif ruleOpensUnmanagedGlobal:
    isFloating = true
    isSticky = false
    isOverlay = false
    floatingGeom = model.defaultFloatingGeom()
  elif parentKnown and parentOpensFloating:
    isFloating = true
  if isFullscreen or isMaximized or openColumnMaximized:
    isFloating = false
    floatingGeom = GeometryRect()
  if isUnmanagedGlobal:
    isFloating = true
    isFullscreen = false
    isMaximized = false
    isSticky = false
    isOverlay = false
    openColumnMaximized = false
    if floatingGeom.w == 0 or floatingGeom.h == 0:
      floatingGeom = model.defaultFloatingGeom()
  let parentAutoFloating =
    parentKnown and isFloating and parentedRole == ParentedRole.Dialog and
    not hasRestoredWindow and not (ruleMatch.found and ruleMatch.rule.openFloatingSet)
  let pendingAdmission = deferAdmission and not parentKnown and not hasRestoredWindow
  var focusAfterAdmission = false

  result = model.windowForExternal(externalId)
  let existingWindow = result != NullWindowId
  if not existingWindow:
    result = model.addWindow(externalId)
  elif hasRestoredTag or hasRestoredWindow:
    discard model.removeWindowFromAllTagsAndRefreshFocus(result)

  discard model.setWindowCreatedState(
    result,
    title = title,
    appId = appId,
    identifier = identifier,
    pid = pid,
    widthProportion = widthProportion,
    heightProportion = heightProportion,
    isFloating = isFloating,
    isFullscreen = isFullscreen,
    isMaximized = isMaximized,
    isSticky = isSticky,
    isOverlay = isOverlay,
    isUnmanagedGlobal = isUnmanagedGlobal,
    fullscreenOutput = fullscreenOutput,
    floatingGeom = floatingGeom,
    parentAutoFloating = parentAutoFloating,
    admissionState =
      if pendingAdmission:
        WindowAdmissionState.PendingAdmission
      else:
        WindowAdmissionState.Admitted,
    focusAfterAdmission = false,
    parentExternalId = parentExternalId,
    keyboardShortcutsInhibit = shortcutInhibit,
    idleInhibitMode = idleInhibitMode,
    isTerminal = isTerminal,
    allowSwallow = allowSwallow,
    preserveRuntimeState = existingWindow and not hasRestoredWindow,
  )
  discard model.applyWindowRuleBounds(result)
  if not existingWindow:
    discard model.recordRecentWindowOpen(result)

  let swallowHost = model.windowForExternal(swallowHostExternalId)
  let canSwallow =
    not existingWindow and not hasRestoredWindow and not hasRestoredTag and
    not opensNamedScratchpad and parentExternalId == NullExternalWindowId and
    swallowHost != NullWindowId and model.windowCanSwallow(swallowHost, result)
  if canSwallow:
    discard model.applySwallow(swallowHost, result)
    model.resolveRestoreHistories()
    model.syncRestoreOutputTags()
    model.syncRestoredSwallowRelations()
    discard model.clearSettledRestoreState()
    discard model.pruneDynamicWorkspaces()
    return

  if existingWindow and not hasRestoredTag and not hasRestoredWindow:
    if pendingAdmission and focusAfterAdmission:
      discard model.setWindowAdmission(
        result, WindowAdmissionState.PendingAdmission, focusAfterAdmission = true
      )
    model.resolveRestoreHistories()
    model.syncRestoreOutputTags()
    model.syncRestoredSwallowRelations()
    discard model.clearSettledRestoreState()
    discard model.pruneDynamicWorkspaces()
    return

  let restoredScratchpad =
    hasRestoredWindow and restored.slot == 0 and
    model.restoredScratchpadContains(restoredExternalId)
  var placementTargetTag = NullTagId
  if not hasRestoredTag and not isUnmanagedGlobal and not opensNamedScratchpad and
      not restoredScratchpad:
    placementTargetTag = model.ensureWorkspaceSlot(targetSlot, forcedLayout)
    if placementTargetTag == NullTagId:
      return NullWindowId

  if isFloating and not hasRestoredWindow:
    discard model.ensureFloatingAt(
      result,
      model.floatingGeomForWindow(
        result, parentExternalId, placementTargetTag, OutputId(spawnContextOutputId)
      ),
      parentAutoFloating = parentAutoFloating,
    )

  if hasRestoredWindow:
    model.applyRestoredWindowState(result, restored)
    model.recordRestoredScratchpad(restoredExternalId, result)

  let restoresFocusedWindow =
    model.restoreFocusedWindowPending() and
    restoredExternalId == model.restoreFocusedWindowId()

  if isUnmanagedGlobal:
    discard model.removeWindowFromAllTagsAndRefreshFocus(result)
  elif opensNamedScratchpad:
    discard model.addScratchpadRef(result)
    discard model.setNamedScratchpadRef(ruleMatch.rule.openNamedScratchpad, result)
    discard model.hideScratchpadRef()
  elif not restoredScratchpad:
    if hasRestoredTag:
      discard
        model.placeRestoredWindow(targetSlot, restoredExternalId, externalId, result)
      if isSticky:
        discard model.syncStickyWindow(result, model.tagForSlot(targetSlot))
    else:
      let targetTag =
        if placementTargetTag != NullTagId:
          placementTargetTag
        else:
          model.ensureWorkspaceSlot(targetSlot, forcedLayout)
      if targetTag == NullTagId:
        return NullWindowId
      let placementReason =
        if ruleForcesSlot and ruleMatch.rule.openOnOutput.len > 0:
          "rule-workspace-output"
        elif ruleForcesSlot:
          "rule-workspace"
        elif ruleMatch.found and ruleMatch.rule.openOnOutput.len > 0:
          "rule-output-visible-workspace"
        elif parentSlot != 0 and targetSlot == parentSlot and
          parentedRole != ParentedRole.Plain:
          "parent-workspace"
        elif spawnContextApplies:
          "spawn-context"
        else:
          "active-workspace"
      if ruleForcesSlot and ruleMatch.rule.openOnOutput.len > 0:
        discard model.remapWindowRuleOutput(
          targetTag, ruleMatch.rule.openOnOutput, parentKnown, hasRestoredTag,
          hasRestoredWindow,
        )
      writeBehaviorEvent(
        "window_placement_decision",
        %*{
          "window_id": uint32(result),
          "external_window_id": uint32(externalId),
          "reason": placementReason,
          "target_slot": targetSlot,
          "target_tag": uint32(targetTag),
          "active_slot": model.activeWorkspaceSlot(),
          "active_tag": uint32(model.activeTag),
          "active_output": model.shellOutputName(model.activeOutput),
          "target_output": model.shellOutputName(model.workspaceOutput(targetTag)),
        },
      )
      if forcedLayout != 0:
        discard model.setTagLayout(
          targetTag, safeLayoutMode(forcedLayout, model.tag(targetTag).get().layoutMode)
        )
      var placedColumn = NullColumnId
      let leadAnchor = model.leadFloatingAnchorFor(
        targetTag, result, appId, isFloating, parentExternalId, pendingAdmission
      )
      if leadAnchor.found:
        placedColumn = leadAnchor.columnId
        discard model.moveWindowToColumn(
          targetTag,
          result,
          leadAnchor.columnId,
          model.windowCountForColumn(leadAnchor.columnId),
        )
        discard model.recenterLeadFloatingAnchor(leadAnchor, result)
      else:
        placedColumn = model.addPlacedWindowColumn(
          targetTag,
          result,
          model.newWindowColumnIndex(targetTag, isFloating),
          columnWidthProportion,
          scrollerSingleProportion = columnScrollerSingleProportion,
        )
      if openColumnMaximized:
        discard model.applyOpenColumnMaximize(targetTag, placedColumn)
      if not model.sessionLocked and not restoreFocusPending:
        if parentKnown:
          let parentOpensFocused =
            if ruleMatch.found and ruleMatch.rule.openFocusedSet:
              ruleMatch.rule.openFocused
            else:
              targetSlot == model.activeWorkspaceSlot()
          if parentOpensFocused:
            discard model.applyParentFocusPolicy(result, parentExternalId)
        elif targetSlot == model.activeWorkspaceSlot():
          if leadAnchor.found:
            discard model.recordFocus(result)
            discard model.focusWindow(leadAnchor.winId, retargetViewport = false)
          elif pendingAdmission:
            focusAfterAdmission = true
          else:
            discard model.focusWindow(result)
        else:
          if not pendingAdmission:
            discard model.setTagFocus(targetTag, result)
      if ruleTargetSlots.len > 1:
        for i in 1 ..< ruleTargetSlots.len:
          discard model.placeSecondaryRuleTarget(
            ruleTargetSlots[i],
            result,
            forcedLayout,
            columnWidthProportion,
            columnScrollerSingleProportion,
            openColumnMaximized,
            pendingAdmission,
          )
      if isSticky:
        discard model.syncStickyWindow(result, targetTag)

    if restoresFocusedWindow:
      let targetTag = model.tagForSlot(targetSlot)
      if targetTag != NullTagId:
        discard model.setTagFocus(targetTag, result)
    elif hasRestoredTag and not restoreFocusPending:
      let targetTag = model.tagForSlot(targetSlot)
      if targetTag != NullTagId:
        discard model.recomputeVisibleFocus(targetTag)
  elif restoredScratchpad:
    discard model.setWindowSticky(result, false)
  if hasRestoredWindow:
    discard model.recordRestoreWindowRef(restoredExternalId, result)
    if restoresFocusedWindow and targetSlot == model.activeWorkspaceSlot():
      let targetTag = model.tagForSlot(targetSlot)
      if targetTag != NullTagId and model.tag(targetTag).isSome and
          model.tag(targetTag).get().focusedWindow == result:
        discard model.recordFocus(result)
        discard model.clearRestoreFocusedWindow(restoredExternalId)

  model.resolveRestoreHistories()
  model.syncRestoreOutputTags()
  model.syncRestoredSwallowRelations()
  discard model.clearSettledRestoreState()
  discard model.pruneDynamicWorkspaces()
  if pendingAdmission and focusAfterAdmission:
    discard model.setWindowAdmission(
      result, WindowAdmissionState.PendingAdmission, focusAfterAdmission = true
    )

proc settleWindowAdmissionForExternal*(
    model: var Model, externalId: ExternalWindowId
): bool =
  let winId = model.windowForExternal(externalId)
  if winId == NullWindowId:
    return false
  let winOpt = model.windowData(winId)
  if winOpt.isNone or
      winOpt.get().admissionState != WindowAdmissionState.PendingAdmission:
    return false
  let focusAfterAdmission = winOpt.get().focusAfterAdmission
  result = model.setWindowAdmission(winId, WindowAdmissionState.Admitted)
  var affectedTags: seq[TagId] = @[]
  for tagId, placementWinId, _ in model.placementsWithId():
    if placementWinId == winId and affectedTags.find(tagId) == -1:
      affectedTags.add(tagId)
  for tagId in affectedTags:
    if model.tagUsesSplitTree(tagId):
      result = model.addWindowToSplitTree(tagId, winId) or result
    else:
      result = model.syncTagNativeSubstrateFromPlacement(tagId) or result
  if focusAfterAdmission and not model.sessionLocked:
    let tagId = model.tagForWindow(winId)
    if tagId != NullTagId and tagId == model.activeTag:
      discard model.focusWindow(winId)

proc updateWindowIdentifierAndRestoreForExternal*(
    model: var Model, externalId: ExternalWindowId, identifier: string
): bool =
  let winId = model.windowForExternal(externalId)
  if winId == NullWindowId:
    return false
  discard model.setWindowIdentifier(winId, identifier)
  if identifier.len == 0 or model.restoreWindowCount() == 0:
    return true

  let matchedExternalId = model.findRestoredWindowByIdentity("", "", identifier)
  if matchedExternalId != NullExternalWindowId:
    let matchedRestore = model.restoreWindow(matchedExternalId)
    if matchedRestore.isNone:
      return true
    return
      model.applyPendingRestore(externalId, matchedExternalId, matchedRestore.get())
  true

proc updateWindowPidForExternal*(
    model: var Model, externalId: ExternalWindowId, pid: int32
): bool =
  let winId = model.windowForExternal(externalId)
  winId != NullWindowId and model.setWindowPid(winId, pid)

proc destroyWindowForExternal*(model: var Model, externalId: ExternalWindowId): bool =
  let winId = model.windowForExternal(externalId)
  if winId == NullWindowId:
    return false

  if model.swallowedByWindow(winId) != NullWindowId:
    discard model.restoreSwallowedHost(winId)
  elif model.swallowingWindow(winId) != NullWindowId:
    discard model.clearSwallowRelationForHost(winId)

  let activeTag = model.activeTag
  let closedRoot = model.popupRoot(winId)
  let closedWasFocused =
    model.focusedOnActiveTag() == winId or
    (model.tag(activeTag).isSome and model.tag(activeTag).get().focusedWindow == winId)
  var affectedTags: seq[TagId] = @[]
  for tagId, placementWinId, _ in model.placementsWithId():
    if placementWinId == winId and affectedTags.find(tagId) == -1:
      affectedTags.add(tagId)
  if not model.destroyWindow(winId):
    return false
  model.pruneScratchpads()
  for tagId in affectedTags:
    if not closedWasFocused or tagId != activeTag:
      discard model.recomputeVisibleFocus(tagId)

  if closedWasFocused:
    var recoveredPopupFocus = false
    if closedRoot != NullWindowId and closedRoot != winId:
      let popupFocus = model.lastFocusedInPopupTree(closedRoot, activeTag)
      if popupFocus != NullWindowId:
        recoveredPopupFocus = model.focusWindow(popupFocus, restorePopupTree = false)
      elif model.windowData(closedRoot).isSome and
          model.placementForWindowOnTag(activeTag, closedRoot).isSome:
        recoveredPopupFocus = model.focusWindow(closedRoot, restorePopupTree = false)

    if recoveredPopupFocus:
      discard
    elif model.tagHasFocusableWindow(activeTag):
      if not model.focusMostRecentWindowOnTag(activeTag):
        let focused = model.recomputeVisibleFocus(activeTag)
        if focused != NullWindowId:
          discard model.focusWindow(focused)
    elif not model.collapseEmptyActiveDynamicWorkspace():
      discard model.focusMostRecentWorkspace()
  discard model.collapseEmptyActiveDynamicWorkspace()
  discard model.pruneDynamicWorkspaces()
  true
