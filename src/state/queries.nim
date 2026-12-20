import std/[algorithm, options, sets, tables]
import entity_manager, id_gen, iterators
import ../core/defaults
from ../core/native_layout_codec import
  BspTreeLayoutId, FrameTreeLayoutId, SplitTreeLayoutId, nativeLayoutIdString
import ../types/[core, model]
from ../types/runtime_values import FrameNodeKind, LayoutMode, SplitTreeNodeMode

proc tagForSlot*(model: Model, slot: uint32): TagId =
  model.tagBySlot.getOrDefault(slot, NullTagId)

proc windowForExternal*(model: Model, externalId: ExternalWindowId): WindowId =
  model.externalWindowIds.getOrDefault(externalId, NullWindowId)

proc outputForExternal*(model: Model, externalId: ExternalOutputId): OutputId =
  model.externalOutputIds.getOrDefault(externalId, NullOutputId)

proc tagData*(model: Model, tagId: TagId): Option[TagData] =
  model.tags.entity(tagId)

proc windowData*(model: Model, winId: WindowId): Option[WindowData] =
  model.windows.entity(winId)

proc windowAdmitted*(win: WindowData): bool =
  win.admissionState == WindowAdmissionState.Admitted

proc effectiveTileWeight*(win: WindowData): float32 =
  ## A window with no tile weight set takes an equal share of its group.
  if win.tileWeight > 0.0'f32: win.tileWeight else: 1.0'f32

proc windowAdmitted*(model: Model, winId: WindowId): bool =
  let winOpt = model.windowData(winId)
  winOpt.isSome and winOpt.get().windowAdmitted()

proc pendingAdmissionExternalIds*(model: Model): seq[ExternalWindowId] =
  for _, win in model.windowsWithId():
    if win.admissionState == WindowAdmissionState.PendingAdmission:
      result.add(win.externalId)

proc hasPendingAdmissionWindow*(model: Model): bool =
  for _, win in model.windowsWithId():
    if win.admissionState == WindowAdmissionState.PendingAdmission:
      return true
  false

proc columnData*(model: Model, columnId: ColumnId): Option[ColumnData] =
  model.columns.entity(columnId)

proc frameData*(model: Model, frameId: FrameId): Option[FrameData] =
  model.frames.entity(frameId)

proc bspNodeData*(model: Model, nodeId: BspNodeId): Option[BspNodeData] =
  model.bspNodes.entity(nodeId)

proc splitNodeData*(model: Model, nodeId: SplitNodeId): Option[SplitNodeData] =
  model.splitNodes.entity(nodeId)

proc outputData*(model: Model, outputId: OutputId): Option[OutputData] =
  model.outputs.entity(outputId)

proc groupData*(model: Model, groupId: GroupId): Option[GroupData] =
  model.groups.entity(groupId)

proc groupForWindow*(model: Model, winId: WindowId): GroupId =
  model.groupByWindow.getOrDefault(winId, NullGroupId)

proc swallowedByWindow*(model: Model, winId: WindowId): WindowId =
  model.swallowedBy.getOrDefault(winId, NullWindowId)

proc swallowingWindow*(model: Model, winId: WindowId): WindowId =
  model.swallowing.getOrDefault(winId, NullWindowId)

proc windowHiddenBySwallow*(model: Model, winId: WindowId): bool =
  model.swallowingWindow(winId) != NullWindowId

proc windowHiddenByGroup*(model: Model, winId: WindowId): bool =
  let groupId = model.groupForWindow(winId)
  if groupId == NullGroupId:
    return false
  let groupOpt = model.groupData(groupId)
  groupOpt.isSome and groupOpt.get().activeWindow != winId

proc outputCount*(model: Model): int =
  for _ in model.outputsWithId():
    inc result

proc sortedSlots*(model: Model): seq[uint32] =
  for slot in model.tagSlots():
    result.add(slot)
  result.sort()

proc tagHasLiveWindows*(model: Model, tagId: TagId): bool =
  for _, win in model.windowsOnTagWithId(tagId):
    if not win.isUnmanagedGlobal and win.windowAdmitted():
      return true
  false

proc tagHasNonStickyLiveWindows*(model: Model, tagId: TagId): bool =
  for _, win in model.windowsOnTagWithId(tagId):
    if not win.isSticky and not win.isUnmanagedGlobal and win.windowAdmitted():
      return true
  false

proc restoreDefaultMasterCount(model: Model): int =
  if model.defaultMasterCount > 0:
    max(1, model.defaultMasterCount)
  else:
    DefaultMasterCount

proc restoreDefaultMasterRatio(model: Model): float32 =
  if model.defaultMasterRatio > 0:
    clamp(model.defaultMasterRatio, 0.05'f32, 0.95'f32)
  else:
    DefaultMasterRatio

proc hasDurableTagState*(model: Model, tag: TagData): bool =
  if tag.explicitlyCreated or tag.name.len > 0 or tag.layoutMode != LayoutMode.Scroller or
      string(tag.customLayoutId).len > 0 or
      tag.nativeLayoutId.nativeLayoutIdString().len > 0:
    return true
  if tag.focusedWindow != NullWindowId and model.tagHasNonStickyLiveWindows(tag.id):
    return true
  if tag.targetViewportXOffset != 0 or tag.currentViewportXOffset != 0 or
      tag.targetViewportYOffset != 0 or tag.currentViewportYOffset != 0:
    return true
  tag.masterCount != model.restoreDefaultMasterCount() or
    tag.masterSplitRatio != model.restoreDefaultMasterRatio()

proc configuredDefaultWorkspaceCount*(model: Model): uint32 =
  if model.defaultWorkspaceCount == 0:
    DefaultWorkspaceCount
  else:
    min(model.defaultWorkspaceCount, MaxTagBits)

proc effectiveDefaultWorkspaceCount*(model: Model): uint32 =
  let configured = model.configuredDefaultWorkspaceCount()
  let connectedOutputs = min(uint32(model.outputCount()), MaxTagBits)
  max(configured, connectedOutputs)

proc workspaceSlotConfigured*(model: Model, slot: uint32): bool =
  if slot == 0 or slot > MaxTagBits:
    return false
  if slot <= model.effectiveDefaultWorkspaceCount():
    return true
  for rule in model.tagRules:
    if rule.slot == slot:
      return true
  for rule in model.outputRules:
    if rule.workspaceSlots.find(slot) != -1:
      return true
  false

proc configuredWorkspaceSlotLimit*(model: Model): uint32 =
  result = model.effectiveDefaultWorkspaceCount()
  for rule in model.tagRules:
    if rule.slot <= MaxTagBits:
      result = max(result, rule.slot)
  for rule in model.outputRules:
    for slot in rule.workspaceSlots:
      if slot <= MaxTagBits:
        result = max(result, slot)

proc resolvedActiveWorkspaceSlot(model: Model): uint32 =
  let tagOpt = model.tagData(model.activeTag)
  if tagOpt.isSome:
    return tagOpt.get().slot
  if model.activeSlot != 0:
    return model.activeSlot
  0

proc tagVisibleOnAnyOutput(model: Model, tagId: TagId): bool =
  if tagId == NullTagId:
    return false
  for _, outputTag in model.outputTagsWithId():
    if outputTag == tagId:
      return true
  false

proc tagVisibleOnOutput*(model: Model, tagId: TagId): bool =
  model.tagVisibleOnAnyOutput(tagId)

proc workspaceOutput*(model: Model, tagId: TagId): OutputId =
  for outputId, outputTag in model.outputTagsWithId():
    if outputTag == tagId:
      return outputId
  let mappedOutput = model.tagOutputs.getOrDefault(tagId, NullOutputId)
  if mappedOutput != NullOutputId and model.outputData(mappedOutput).isSome:
    return mappedOutput
  if model.outputCount() > 1:
    return NullOutputId
  result =
    if model.activeOutput != NullOutputId and model.outputData(model.activeOutput).isSome:
      model.activeOutput
    else:
      model.primaryOutput

proc outputForWorkspaceSlotPolicy(model: Model, outputId: OutputId): OutputId =
  if outputId != NullOutputId and model.outputData(outputId).isSome:
    return outputId
  if model.activeOutput != NullOutputId and model.outputData(model.activeOutput).isSome:
    return model.activeOutput
  let workspaceOutput = model.workspaceOutput(model.activeTag)
  if workspaceOutput != NullOutputId:
    return workspaceOutput
  model.primaryOutput

proc workspaceBelongsToOutput(model: Model, tagId: TagId, outputId: OutputId): bool =
  let workspaceOutput = model.workspaceOutput(tagId)
  if outputId == NullOutputId:
    return workspaceOutput == NullOutputId
  workspaceOutput == NullOutputId or workspaceOutput == outputId

proc computedVisibleWorkspaceSlots*(model: Model): seq[uint32] =
  let defaultCount = model.effectiveDefaultWorkspaceCount()
  for slot in 1'u32 .. defaultCount:
    result.add(slot)

  let activeSlot = model.resolvedActiveWorkspaceSlot()
  for slot in model.sortedSlots():
    let tagId = model.tagForSlot(slot)
    let tagOpt = model.tagData(tagId)
    if slot > defaultCount and (
      slot == activeSlot or model.tagHasNonStickyLiveWindows(tagId) or
      model.tagVisibleOnOutput(tagId) or model.workspaceSlotConfigured(slot) or
      (tagOpt.isSome and model.hasDurableTagState(tagOpt.get()))
    ):
      result.add(slot)

  result.sort()
  var i = 1
  while i < result.len:
    if result[i] == result[i - 1]:
      result.delete(i)
    else:
      inc i

proc reusableEmptyWorkspaceSlot*(
    model: Model, outputId: OutputId, beforeSlot = 0'u32
): uint32 =
  let configuredLimit = model.configuredWorkspaceSlotLimit()
  let targetOutput = model.outputForWorkspaceSlotPolicy(outputId)
  for slot in model.sortedSlots():
    if slot <= configuredLimit or (beforeSlot != 0 and slot >= beforeSlot):
      continue
    let tagId = model.tagForSlot(slot)
    if tagId == NullTagId:
      continue
    let tagOpt = model.tagData(tagId)
    if tagOpt.isNone or tagOpt.get().explicitlyCreated or
        not model.hasDurableTagState(tagOpt.get()):
      continue
    if model.tagHasNonStickyLiveWindows(tagId) or model.tagVisibleOnOutput(tagId):
      continue
    if model.workspaceBelongsToOutput(tagId, targetOutput):
      return slot

proc trailingWorkspaceSlot*(model: Model, outputId = NullOutputId): uint32 =
  let slots = model.computedVisibleWorkspaceSlots()
  if slots.len == 0:
    return 0
  let last = slots[^1]
  let tagId = model.tagForSlot(last)
  if model.reusableEmptyWorkspaceSlot(outputId, beforeSlot = last) != 0:
    return 0
  if last < MaxTagBits and tagId != NullTagId and model.tagHasNonStickyLiveWindows(
    tagId
  ):
    return last + 1
  0

proc projectedVisibleWorkspaceSlots*(
    model: Model, outputId = NullOutputId
): seq[uint32] =
  result = model.computedVisibleWorkspaceSlots()
  let trailing = model.trailingWorkspaceSlot(outputId)
  if trailing != 0 and result.find(trailing) == -1:
    result.add(trailing)
    result.sort()

proc visibleWorkspaceSlots*(model: Model): seq[uint32] =
  if model.visibleSlots.len > 0:
    return model.visibleSlots

  model.projectedVisibleWorkspaceSlots()

proc shellWorkspaceSlotVisible*(model: Model, slot: uint32): bool =
  if slot == 0 or slot > MaxTagBits:
    return false
  if model.workspaceSlotConfigured(slot):
    return true
  let tagId = model.tagForSlot(slot)
  if tagId == NullTagId:
    return false
  if slot == model.resolvedActiveWorkspaceSlot() or model.tagVisibleOnOutput(tagId) or
      model.tagHasNonStickyLiveWindows(tagId):
    return true
  let tagOpt = model.tagData(tagId)
  tagOpt.isSome and model.hasDurableTagState(tagOpt.get())

proc shellVisibleWorkspaceSlots*(model: Model): seq[uint32] =
  for slot in model.visibleWorkspaceSlots():
    if model.shellWorkspaceSlotVisible(slot):
      result.add(slot)

proc workspaceIndexForSlot*(model: Model, slot: uint32): uint32 =
  for idx, candidate in model.shellVisibleWorkspaceSlots():
    if candidate == slot:
      return uint32(idx + 1)
  0

proc columnsForTag*(model: Model, tagId: TagId): seq[ColumnId] =
  for columnId, _ in model.columnsOnTagWithId(tagId):
    result.add(columnId)

proc windowsForColumn*(model: Model, columnId: ColumnId): seq[WindowId] =
  for winId, _ in model.windowsOnColumnWithId(columnId):
    result.add(winId)

proc windowsForFrame*(model: Model, frameId: FrameId): seq[WindowId] =
  model.windowsByFrame.getOrDefault(frameId, @[])

proc windowsForTag*(model: Model, tagId: TagId): seq[WindowId] =
  for winId, _ in model.windowsOnTagWithId(tagId):
    result.add(winId)

proc frameRootForTag*(model: Model, tagId: TagId): FrameId =
  model.frameRootsByTag.getOrDefault(tagId, NullFrameId)

proc frameForWindowOnTag*(model: Model, tagId: TagId, winId: WindowId): FrameId =
  model.frameByTagWindow.getOrDefault((tagId, winId), NullFrameId)

proc bspRootForTag*(model: Model, tagId: TagId): BspNodeId =
  model.bspRootsByTag.getOrDefault(tagId, NullBspNodeId)

proc bspNodeForWindowOnTag*(model: Model, tagId: TagId, winId: WindowId): BspNodeId =
  model.bspNodeByTagWindow.getOrDefault((tagId, winId), NullBspNodeId)

proc splitRootForTag*(model: Model, tagId: TagId): SplitNodeId =
  model.splitRootsByTag.getOrDefault(tagId, NullSplitNodeId)

proc splitNodeForWindowOnTag*(
    model: Model, tagId: TagId, winId: WindowId
): SplitNodeId =
  model.splitNodeByTagWindow.getOrDefault((tagId, winId), NullSplitNodeId)

proc tagUsesAggregateOverview*(tag: TagData): bool =
  string(tag.customLayoutId).len > 0 or string(tag.nativeLayoutId).len > 0 or
    tag.layoutMode notin {LayoutMode.Scroller, LayoutMode.VerticalScroller}

proc tagUsesAggregateOverview*(model: Model, tagId: TagId): bool =
  let tagOpt = model.tagData(tagId)
  tagOpt.isSome and tagOpt.get().tagUsesAggregateOverview()

proc tagUsesFrameOverview*(tag: TagData): bool =
  tag.nativeLayoutId.nativeLayoutIdString() == FrameTreeLayoutId

proc tagUsesBspOverview*(tag: TagData): bool =
  tag.nativeLayoutId.nativeLayoutIdString() == BspTreeLayoutId

proc tagUsesSplitTreeOverview*(tag: TagData): bool =
  tag.nativeLayoutId.nativeLayoutIdString() == SplitTreeLayoutId

proc tagUsesFrameOverview*(model: Model, tagId: TagId): bool =
  let tagOpt = model.tagData(tagId)
  tagOpt.isSome and tagOpt.get().tagUsesFrameOverview()

proc tagUsesBspOverview*(model: Model, tagId: TagId): bool =
  let tagOpt = model.tagData(tagId)
  tagOpt.isSome and tagOpt.get().tagUsesBspOverview()

proc tagUsesSplitTreeOverview*(model: Model, tagId: TagId): bool =
  let tagOpt = model.tagData(tagId)
  tagOpt.isSome and tagOpt.get().tagUsesSplitTreeOverview()

proc overviewFrameWindowIds*(model: Model, tagId: TagId): seq[WindowId] =
  for _, frame in model.framesOnTagWithId(tagId):
    if frame.kind != FrameNodeKind.Leaf or frame.activeWindow == NullWindowId:
      continue
    let winId = frame.activeWindow
    let winOpt = model.windowData(winId)
    if winOpt.isSome:
      let win = winOpt.get()
      if not win.isFloating and not win.isUnmanagedGlobal and not win.isMinimized and
          win.windowAdmitted() and not model.windowHiddenByGroup(winId):
        result.add(winId)
  for winId, win in model.windowsOnTagWithId(tagId):
    if win.isFloating and not win.isUnmanagedGlobal and not win.isMinimized and
        win.windowAdmitted() and not model.windowHiddenByGroup(winId):
      result.add(winId)

proc overviewBspWindowIds*(model: Model, tagId: TagId): seq[WindowId] =
  for _, node in model.bspNodesOnTagWithId(tagId):
    if node.kind != FrameNodeKind.Leaf or node.window == NullWindowId:
      continue
    let winId = node.window
    let winOpt = model.windowData(winId)
    if winOpt.isSome:
      let win = winOpt.get()
      if not win.isFloating and not win.isUnmanagedGlobal and not win.isMinimized and
          win.windowAdmitted() and not model.windowHiddenByGroup(winId):
        result.add(winId)
  for winId, win in model.windowsOnTagWithId(tagId):
    if win.isFloating and not win.isUnmanagedGlobal and not win.isMinimized and
        win.windowAdmitted() and not model.windowHiddenByGroup(winId):
      result.add(winId)

proc overviewTreeWindowVisible(model: Model, winId: WindowId): bool =
  if winId == NullWindowId:
    return false
  let winOpt = model.windowData(winId)
  if winOpt.isNone:
    return false
  let win = winOpt.get()
  not win.isFloating and not win.isUnmanagedGlobal and not win.isMinimized and
    win.windowAdmitted() and not model.windowHiddenByGroup(winId)

proc overviewFindableWindow*(model: Model, win: WindowData): bool =
  win.windowAdmitted() and not win.isUnmanagedGlobal and not win.isMinimized

proc overviewFindableWindowIds*(model: Model, tagId: TagId): seq[WindowId] =
  for winId, win in model.windowsOnTagWithId(tagId):
    if model.overviewFindableWindow(win):
      result.add(winId)

proc splitTreeOverviewWindowInSubtree(
    model: Model, tagId: TagId, nodeId: SplitNodeId, target: WindowId
): WindowId =
  let nodeOpt = model.splitNodes.entity(nodeId)
  if nodeOpt.isNone or nodeOpt.get().tagId != tagId:
    return NullWindowId
  let node = nodeOpt.get()
  if node.kind == FrameNodeKind.Leaf:
    if node.window == target and model.overviewTreeWindowVisible(node.window):
      return node.window
    return NullWindowId
  for child in node.children:
    result = model.splitTreeOverviewWindowInSubtree(tagId, child, target)
    if result != NullWindowId:
      return

proc splitTreeOverviewFirstWindow(
  model: Model, tagId: TagId, nodeId: SplitNodeId
): WindowId

proc splitTreeOverviewActiveChild(
    model: Model, tagId: TagId, node: SplitNodeData
): SplitNodeId =
  let tagOpt = model.tagData(tagId)
  let focused =
    if tagOpt.isSome:
      tagOpt.get().focusedWindow
    else:
      NullWindowId
  if focused != NullWindowId:
    for child in node.children:
      if model.splitTreeOverviewWindowInSubtree(tagId, child, focused) != NullWindowId:
        return child
  for child in node.children:
    if model.splitTreeOverviewFirstWindow(tagId, child) != NullWindowId:
      return child
  NullSplitNodeId

proc splitTreeOverviewFirstWindow(
    model: Model, tagId: TagId, nodeId: SplitNodeId
): WindowId =
  let nodeOpt = model.splitNodes.entity(nodeId)
  if nodeOpt.isNone or nodeOpt.get().tagId != tagId:
    return NullWindowId
  let node = nodeOpt.get()
  if node.kind == FrameNodeKind.Leaf:
    if model.overviewTreeWindowVisible(node.window):
      return node.window
    return NullWindowId
  if node.mode in {SplitTreeNodeMode.Stacking, SplitTreeNodeMode.Tabbed}:
    let activeChild = model.splitTreeOverviewActiveChild(tagId, node)
    if activeChild != NullSplitNodeId:
      return model.splitTreeOverviewFirstWindow(tagId, activeChild)
    return NullWindowId
  for child in node.children:
    result = model.splitTreeOverviewFirstWindow(tagId, child)
    if result != NullWindowId:
      return

proc collectSplitTreeOverviewWindows(
    model: Model, tagId: TagId, nodeId: SplitNodeId, outWindows: var seq[WindowId]
) =
  let nodeOpt = model.splitNodes.entity(nodeId)
  if nodeOpt.isNone or nodeOpt.get().tagId != tagId:
    return
  let node = nodeOpt.get()
  if node.kind == FrameNodeKind.Leaf:
    if model.overviewTreeWindowVisible(node.window):
      outWindows.add(node.window)
    return
  if node.mode in {SplitTreeNodeMode.Stacking, SplitTreeNodeMode.Tabbed}:
    let activeChild = model.splitTreeOverviewActiveChild(tagId, node)
    if activeChild != NullSplitNodeId:
      model.collectSplitTreeOverviewWindows(tagId, activeChild, outWindows)
    return
  for child in node.children:
    model.collectSplitTreeOverviewWindows(tagId, child, outWindows)

proc overviewSplitTreeWindowIds*(model: Model, tagId: TagId): seq[WindowId] =
  model.collectSplitTreeOverviewWindows(tagId, model.splitRootForTag(tagId), result)
  for winId, win in model.windowsOnTagWithId(tagId):
    if win.isFloating and not win.isUnmanagedGlobal and not win.isMinimized and
        win.windowAdmitted() and not model.windowHiddenByGroup(winId):
      result.add(winId)

proc overviewRepresentativeWindow*(model: Model, tagId: TagId): WindowId =
  for columnId, _ in model.columnsOnTagWithId(tagId):
    for winId, win in model.windowsOnColumnWithId(columnId):
      if not win.isFloating and not win.isUnmanagedGlobal and not win.isMinimized and
          win.windowAdmitted() and not model.windowHiddenByGroup(winId):
        return winId
  for winId, win in model.windowsOnTagWithId(tagId):
    if win.isFloating and not win.isUnmanagedGlobal and not win.isMinimized and
        win.windowAdmitted() and not model.windowHiddenByGroup(winId):
      return winId
  NullWindowId

proc overviewWindowIds*(model: Model): seq[WindowId] =
  for slot in model.sortedSlots():
    let tagId = model.tagForSlot(slot)
    if tagId == NullTagId:
      continue
    for winId in model.overviewFindableWindowIds(tagId):
      if result.find(winId) == -1:
        result.add(winId)

proc initialOverviewWindow*(model: Model): WindowId =
  let windows = model.overviewWindowIds()
  if windows.len == 0:
    return NullWindowId

  let activeTag = model.tagData(model.activeTag)
  if activeTag.isSome:
    let focused = activeTag.get().focusedWindow
    if windows.find(focused) != -1:
      return focused

  for winId in model.focusHistoryIdsReverse():
    if windows.find(winId) != -1:
      return winId

  windows[0]

proc overviewWindowOnTag(model: Model, tagId: TagId, winId: WindowId): bool =
  for candidate, win in model.windowsOnTagWithId(tagId):
    if candidate == winId:
      return model.overviewFindableWindow(win)
  false

proc activeOverviewWindow(model: Model): WindowId =
  let tagOpt = model.tagData(model.activeTag)
  if tagOpt.isNone:
    return NullWindowId

  let focused = tagOpt.get().focusedWindow
  if model.overviewWindowOnTag(model.activeTag, focused):
    return focused

  let windows = model.overviewFindableWindowIds(model.activeTag)
  if windows.len > 0:
    return windows[0]
  NullWindowId

proc selectedOverviewWindow*(model: Model): WindowId =
  if model.overviewWindowOnTag(model.activeTag, model.overviewSelectedWindow):
    return model.overviewSelectedWindow
  model.activeOverviewWindow()

proc columnCountForTag*(model: Model, tagId: TagId): int =
  if model.columnsByTag.hasKey(tagId):
    model.columnsByTag[tagId].len
  else:
    0

proc windowCountForColumn*(model: Model, columnId: ColumnId): int =
  if model.windowsByColumn.hasKey(columnId):
    model.windowsByColumn[columnId].len
  else:
    0

proc windowCountForTag*(model: Model, tagId: TagId): int =
  if model.windowsByTag.hasKey(tagId):
    model.windowsByTag[tagId].len
  else:
    0

proc modelDiagnosticCounts*(model: Model): ModelDiagnosticCounts =
  result.windows = model.windows.len
  result.tags = model.tags.len
  result.columns = model.columns.len
  result.frames = model.frames.len
  result.bspNodes = model.bspNodes.len
  result.splitNodes = model.splitNodes.len
  result.outputs = model.outputs.len
  result.groups = model.groups.len
  result.windowTags = model.windowTags.len
  result.externalWindowIds = model.externalWindowIds.len
  result.externalOutputIds = model.externalOutputIds.len
  result.tagBySlot = model.tagBySlot.len
  result.columnsByTag = model.columnsByTag.len
  for _, columns in model.columnsByTag.pairs:
    result.columnsByTagItems += columns.len
  result.windowsByTag = model.windowsByTag.len
  for _, windows in model.windowsByTag.pairs:
    result.windowsByTagItems += windows.len
  result.windowsByColumn = model.windowsByColumn.len
  for _, windows in model.windowsByColumn.pairs:
    result.windowsByColumnItems += windows.len
  result.placementByTagWindow = model.placementByTagWindow.len
  result.frameRootsByTag = model.frameRootsByTag.len
  result.windowsByFrame = model.windowsByFrame.len
  for _, windows in model.windowsByFrame.pairs:
    result.windowsByFrameItems += windows.len
  result.frameByTagWindow = model.frameByTagWindow.len
  result.bspRootsByTag = model.bspRootsByTag.len
  result.bspNodeByTagWindow = model.bspNodeByTagWindow.len
  result.splitRootsByTag = model.splitRootsByTag.len
  result.splitNodeByTagWindow = model.splitNodeByTagWindow.len
  result.outputTags = model.outputTags.len
  result.tagOutputs = model.tagOutputs.len
  result.manualWorkspaceOutputs = model.manualWorkspaceOutputs.len
  result.manualWorkspaceOutputTargets = model.manualWorkspaceOutputTargets.len
  result.tagHomeOutputTargets = model.tagHomeOutputTargets.len
  result.tagHomeOutputPinned = model.tagHomeOutputPinned.len
  result.outputLastActiveSlots = model.outputLastActiveSlots.len
  result.groupByWindow = model.groupByWindow.len
  result.scratchpadWindows = model.scratchpadWindows.len
  result.namedScratchpads = model.namedScratchpads.len
  result.scratchpadRestoreTags = model.scratchpadRestoreTags.len
  result.swallowedBy = model.swallowedBy.len
  result.swallowing = model.swallowing.len

proc columnAt*(model: Model, tagId: TagId, idx: int): ColumnId =
  if idx < 0 or not model.columnsByTag.hasKey(tagId) or
      idx >= model.columnsByTag[tagId].len:
    return NullColumnId
  model.columnsByTag[tagId][idx]

proc windowAt*(model: Model, columnId: ColumnId, idx: int): WindowId =
  if idx < 0 or not model.windowsByColumn.hasKey(columnId) or
      idx >= model.windowsByColumn[columnId].len:
    return NullWindowId
  model.windowsByColumn[columnId][idx]

proc columnIndexForTag*(model: Model, tagId: TagId, columnId: ColumnId): uint32 =
  if not model.columnsByTag.hasKey(tagId):
    return 0
  for idx, candidate in model.columnsByTag[tagId]:
    if candidate == columnId:
      return uint32(idx + 1)
  0

proc placementForWindowOnTag*(
    model: Model, tagId: TagId, winId: WindowId
): Option[WindowPlacement] =
  let key = (tagId, winId)
  let placement = model.placementByTagWindow.getOrDefault(
    key,
    WindowPlacement(tagId: NullTagId, windowId: NullWindowId, columnId: NullColumnId),
  )
  if placement.windowId == NullWindowId:
    return none(WindowPlacement)
  some(placement)

proc tagFocusWindowValid*(
    model: Model, tagId: TagId, winId: WindowId, allowFloating = true
): bool =
  if winId == NullWindowId or model.placementForWindowOnTag(tagId, winId).isNone:
    return false
  let winOpt = model.windowData(winId)
  if winOpt.isNone:
    return false
  let win = winOpt.get()
  win.windowAdmitted() and not win.isMinimized and not win.isUnmanagedGlobal and
    (allowFloating or not win.isFloating)

proc frameFocusCandidate(model: Model, tagId: TagId, frameId: FrameId): WindowId =
  let frameOpt = model.frameData(frameId)
  if frameOpt.isNone or frameOpt.get().kind != FrameNodeKind.Leaf or
      frameOpt.get().tagId != tagId:
    return NullWindowId
  let active = frameOpt.get().activeWindow
  if model.tagFocusWindowValid(tagId, active, allowFloating = false):
    return active
  for winId in model.windowsForFrame(frameId):
    if model.tagFocusWindowValid(tagId, winId, allowFloating = false):
      return winId
  NullWindowId

proc firstTagFocusCandidate(model: Model, tagId: TagId): WindowId =
  for winId, _ in model.windowsOnTagWithId(tagId):
    if model.tagFocusWindowValid(tagId, winId) and
        not model.windowData(winId).get().isSticky:
      return winId
  for winId, _ in model.windowsOnTagWithId(tagId):
    if model.tagFocusWindowValid(tagId, winId):
      return winId
  NullWindowId

proc effectiveTagFocusedWindow*(model: Model, tagId: TagId): WindowId =
  let tagOpt = model.tagData(tagId)
  if tagOpt.isNone:
    return NullWindowId
  let tag = tagOpt.get()
  if model.tagFocusWindowValid(tagId, tag.focusedWindow):
    return tag.focusedWindow
  let focusedFrame = model.frameFocusCandidate(tagId, tag.focusedFrame)
  if focusedFrame != NullWindowId:
    return focusedFrame
  let rootFrame = model.frameFocusCandidate(tagId, model.frameRootForTag(tagId))
  if rootFrame != NullWindowId:
    return rootFrame
  model.firstTagFocusCandidate(tagId)

proc columnFullWidthForWindowOnTag*(model: Model, tagId: TagId, winId: WindowId): bool =
  let placementOpt = model.placementForWindowOnTag(tagId, winId)
  if placementOpt.isNone:
    return false
  let columnOpt = model.columnData(placementOpt.get().columnId)
  columnOpt.isSome and columnOpt.get().isFullWidth

proc windowTagMask*(model: Model, winId: WindowId): TagMask =
  model.windowTags.getOrDefault(winId, EmptyTagMask)

proc latestScratchpadWindow*(model: Model): WindowId =
  if model.scratchpadWindows.len == 0:
    return NullWindowId
  model.scratchpadWindows[^1]

proc scratchpadVisible*(model: Model): bool =
  model.isScratchpadVisible

proc visibleScratchpadWindow*(model: Model): WindowId =
  model.visibleScratchpad

proc recentFullscreenWindow*(model: Model, tagId: TagId): WindowId =
  ## The tiled fullscreen window on a tag that had focus most recently, or the
  ## first one when none of them has had focus.
  var candidates: seq[WindowId] = @[]
  for winId, win in model.windowsOnTagWithId(tagId):
    if win.windowAdmitted() and win.isFullscreen and not win.isFloating and
        not win.isMinimized:
      candidates.add(winId)
  if candidates.len == 0:
    return NullWindowId
  for winId in model.focusHistoryIdsReverse():
    if candidates.find(winId) != -1:
      return winId
  candidates[0]

proc activeScratchpadWindow*(model: Model): WindowId =
  if not model.isScratchpadVisible:
    return NullWindowId
  if model.visibleScratchpad != NullWindowId:
    return model.visibleScratchpad
  model.latestScratchpadWindow()

proc scratchpadWindowCount*(model: Model): int =
  model.scratchpadWindows.len

proc namedScratchpadWindow*(model: Model, name: string): WindowId =
  model.namedScratchpads.getOrDefault(name, NullWindowId)

proc isNamedScratchpadWindow*(model: Model, winId: WindowId): bool =
  if winId == NullWindowId:
    return false
  for _, namedWin in model.namedScratchpads.pairs:
    if namedWin == winId:
      return true
  false

proc nextStandardScratchpadWindow*(model: Model): WindowId =
  for winId in model.scratchpadWindows:
    if model.windows.entity(winId).isSome and not model.isNamedScratchpadWindow(winId):
      return winId
  NullWindowId

proc scratchpadRestoreTagMask*(model: Model, winId: WindowId): TagMask =
  model.scratchpadRestoreTags.getOrDefault(winId, EmptyTagMask)

proc scratchpadRestoreSlots*(model: Model, winId: WindowId): seq[uint32] =
  let mask = model.scratchpadRestoreTagMask(winId)
  if mask.isEmpty:
    return @[]
  for slot in 1'u32 .. MaxTagBits:
    if mask.contains(tagBit(slot)):
      result.add(slot)

proc restoredScratchpadSlots*(model: Model, externalId: ExternalWindowId): seq[uint32] =
  model.restoreScratchpadSlots.getOrDefault(externalId, @[])

proc restoreFocusedWindowId*(model: Model): ExternalWindowId =
  model.restoreFocusedWindow

proc restoreFocusedWindowPending*(model: Model): bool =
  model.restoreFocusedWindow != NullExternalWindowId

proc restoreWindowCount*(model: Model): int =
  model.restoreWindows.len

proc restoreTag*(model: Model, slot: uint32): Option[RestoredTagData] =
  if not model.restoreTags.hasKey(slot):
    return none(RestoredTagData)
  some(model.restoreTags[slot])

proc restoreSlotHasPendingWindow*(model: Model, slot: uint32): bool =
  for _, restoredSlot in model.restoreTagByWindow.pairs:
    if restoredSlot == slot:
      return true
  for _, restoreSlots in model.restoreScratchpadSlots.pairs:
    if restoreSlots.find(slot) != -1:
      return true
  false

proc workspaceCanRemove*(model: Model, tagId: TagId): bool =
  let tag = model.tagData(tagId)
  if tag.isNone or tagId == model.activeTag or
      model.workspaceSlotConfigured(tag.get().slot) or model.tagVisibleOnOutput(tagId) or
      model.restoreSlotHasPendingWindow(tag.get().slot):
    return false
  for _ in model.windowsOnTagWithId(tagId):
    return false
  for mask in model.scratchpadRestoreTags.values:
    if mask.contains(tag.get().bit):
      return false
  true

proc restoreWindow*(
    model: Model, externalId: ExternalWindowId
): Option[RestoredWindowData] =
  if not model.restoreWindows.hasKey(externalId):
    return none(RestoredWindowData)
  some(model.restoreWindows[externalId])

proc restoredScratchpadContains*(model: Model, externalId: ExternalWindowId): bool =
  if model.restoreScratchpadWindows.find(externalId) != -1:
    return true
  for _, scratchpadWin in model.restoreNamedScratchpadsWithId():
    if scratchpadWin == externalId:
      return true
  false

proc restoreVisibleScratchpadId*(model: Model): ExternalWindowId =
  model.restoreVisibleScratchpad

proc restoreScratchpadVisible*(model: Model): bool =
  model.restoreIsScratchpadVisible

proc findRestoredWindowByIdentity*(
    model: Model, appId, title, identifier: string
): ExternalWindowId =
  if identifier.len > 0:
    for externalId, restored in model.restoreWindowsWithId():
      if restored.identifier.len > 0 and restored.identifier == identifier:
        return externalId

  var matched = NullExternalWindowId
  var matches = 0
  if appId.len > 0 and title.len > 0:
    for externalId, restored in model.restoreWindowsWithId():
      if restored.appId.len > 0 and restored.title.len > 0 and restored.appId == appId and
          restored.title == title:
        matched = externalId
        inc matches
    if matches == 1:
      return matched

  matched = NullExternalWindowId
  matches = 0
  if appId.len > 0:
    for externalId, restored in model.restoreWindowsWithId():
      if restored.appId.len > 0 and restored.appId == appId:
        matched = externalId
        inc matches
    if matches == 1:
      return matched
  NullExternalWindowId

proc sortedWindowIdsByExternal*(model: Model): seq[WindowId] =
  var externalByWindow: Table[WindowId, ExternalWindowId]
  for winId, win in model.windowsWithId():
    result.add(winId)
    externalByWindow[winId] = win.externalId
  result.sort(
    proc(a, b: WindowId): int =
      cmp(uint32(externalByWindow[a]), uint32(externalByWindow[b]))
  )

proc sortedOutputIdsByExternal*(model: Model): seq[OutputId] =
  var externalByOutput: Table[OutputId, ExternalOutputId]
  for outputId, output in model.outputsWithId():
    result.add(outputId)
    externalByOutput[outputId] = output.externalId
  result.sort(
    proc(a, b: OutputId): int =
      cmp(uint32(externalByOutput[a]), uint32(externalByOutput[b]))
  )

proc shellOutputName*(model: Model, outputId: OutputId): string =
  if outputId != NullOutputId:
    let outputOpt = model.outputData(outputId)
    if outputOpt.isNone:
      return "triad-0"
    let output = outputOpt.get()
    if output.name.len > 0:
      return output.name
    if output.externalId != NullExternalOutputId:
      return "river-" & $uint32(output.externalId)
  "triad-0"

proc outputActiveTag*(model: Model, outputId: OutputId): TagId =
  let outputOpt = model.outputData(outputId)
  if outputOpt.isSome:
    return outputOpt.get().currentTag
  NullTagId

proc tagHasOutput*(model: Model, tagId: TagId): bool =
  model.tagOutputs.getOrDefault(tagId, NullOutputId) != NullOutputId

proc shellWorkspaceOutputName*(model: Model, tagId: TagId): string =
  let outputId = model.workspaceOutput(tagId)
  if outputId == NullOutputId:
    return ""
  model.shellOutputName(outputId)

proc viewportRetargetRequested*(model: Model, tagId: TagId): bool =
  model.viewportRetargetTags.contains(tagId)

proc viewportSnapRequested*(model: Model, tagId: TagId): bool =
  model.viewportSnapTags.contains(tagId)

proc windowPositionOnTag*(
    model: Model, tagId: TagId, winId: WindowId
): tuple[found: bool, tagId: TagId, slot, colIdx, winIdx: uint32] =
  if tagId == NullTagId:
    return (false, NullTagId, 0'u32, 0'u32, 0'u32)
  let tagOpt = model.tagData(tagId)
  if tagOpt.isNone:
    return (false, NullTagId, 0'u32, 0'u32, 0'u32)
  let placementOpt = model.placementForWindowOnTag(tagId, winId)
  if placementOpt.isNone:
    return (false, NullTagId, 0'u32, 0'u32, 0'u32)
  let placement = placementOpt.get()
  if placement.columnId == NullColumnId:
    return (false, NullTagId, 0'u32, 0'u32, 0'u32)
  (
    true,
    tagId,
    tagOpt.get().slot,
    model.columnIndexForTag(tagId, placement.columnId),
    placement.windowIdx,
  )

proc firstWindowPosition*(
    model: Model, winId: WindowId
): tuple[found: bool, tagId: TagId, slot, colIdx, winIdx: uint32] =
  let activePosition = model.windowPositionOnTag(model.activeTag, winId)
  if activePosition.found:
    return activePosition

  for slot in model.visibleWorkspaceSlots():
    let tagId = model.tagForSlot(slot)
    let position = model.windowPositionOnTag(tagId, winId)
    if position.found:
      return position
  (false, NullTagId, 0'u32, 0'u32, 0'u32)
