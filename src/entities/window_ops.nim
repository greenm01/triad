import std/[options, tables]
import group_ops, history_ops, placement_ops, scratchpad_ops, swallow_ops
import ../state/[entity_manager, id_gen, iterators]
import ../types/core
import ../types/model
from ../types/runtime_values import WindowRuleIdleInhibitMode

const
  MinTileWeight = 0.01'f32
  MaxTileWeight = 100.0'f32

proc validWindowProportion(value: float32): bool =
  value == value

proc normalizeWindowProportion(value: float32): float32 =
  clamp(value, 0.05'f32, 1.0'f32)

proc sanitizeWindowProportion(value, fallback: float32): float32 =
  if validWindowProportion(value):
    normalizeWindowProportion(value)
  else:
    fallback

proc sanitizeTileWeight(value: float32): float32 =
  ## Zero means unset: the window takes an equal share of its tile group.
  if value == value and value > 0.0'f32:
    clamp(value, MinTileWeight, MaxTileWeight)
  else:
    0.0'f32

proc addWindow*(
    model: var Model,
    externalId: ExternalWindowId,
    pid = 0'i32,
    title = "",
    appId = "",
    widthProportion = 1.0'f32,
    heightProportion = 1.0'f32,
    isFloating = false,
    isFullscreen = false,
    isMaximized = false,
    isMinimized = false,
    isSticky = false,
    isOverlay = false,
    isUnmanagedGlobal = false,
    fullscreenOutput = NullExternalOutputId,
    parentExternalId = NullExternalWindowId,
    identifier = "",
    actualW = 0'i32,
    actualH = 0'i32,
    minWidth = 0'i32,
    minHeight = 0'i32,
    maxWidth = 0'i32,
    maxHeight = 0'i32,
    hasDecorationHint = false,
    decorationHint = 0'u32,
    hasPresentationHint = false,
    presentationHint = 0'u32,
    floatingGeom = Rect(),
    parentAutoFloating = false,
    manualFloatingPosition = false,
    admissionState = WindowAdmissionState.Admitted,
    focusAfterAdmission = false,
    keyboardShortcutsInhibit = false,
    keyboardShortcutsInhibitBypass = false,
    idleInhibitMode = WindowRuleIdleInhibitMode.IdleInhibitNone,
    isTerminal = false,
    allowSwallow = true,
): WindowId =
  if externalId != NullExternalWindowId and model.externalWindowIds.hasKey(externalId):
    return model.externalWindowIds[externalId]

  let id = model.counters.generateWindowId()
  model.windows.insert(
    WindowData(
      id: id,
      externalId: externalId,
      pid: pid,
      title: title,
      appId: appId,
      widthProportion: sanitizeWindowProportion(widthProportion, 1.0'f32),
      heightProportion: sanitizeWindowProportion(heightProportion, 1.0'f32),
      isFloating: isFloating,
      isFullscreen: isFullscreen,
      isMaximized: isMaximized,
      isMinimized: isMinimized,
      isSticky: isSticky,
      isOverlay: isOverlay,
      isUnmanagedGlobal: isUnmanagedGlobal,
      fullscreenOutput: fullscreenOutput,
      parentExternalId: parentExternalId,
      identifier: identifier,
      actualW: actualW,
      actualH: actualH,
      clientMinWidth: minWidth,
      clientMinHeight: minHeight,
      clientMaxWidth: maxWidth,
      clientMaxHeight: maxHeight,
      minWidth: minWidth,
      minHeight: minHeight,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      hasDecorationHint: hasDecorationHint,
      decorationHint: decorationHint,
      hasPresentationHint: hasPresentationHint,
      presentationHint: presentationHint,
      floatingGeom: floatingGeom,
      parentAutoFloating: parentAutoFloating,
      manualFloatingPosition: manualFloatingPosition,
      admissionState: admissionState,
      focusAfterAdmission: focusAfterAdmission,
      keyboardShortcutsInhibit: keyboardShortcutsInhibit,
      keyboardShortcutsInhibitBypass: keyboardShortcutsInhibitBypass,
      idleInhibitMode: idleInhibitMode,
      isTerminal: isTerminal,
      allowSwallow: allowSwallow,
      lastInteractiveResizeStartMs: 0'i64,
      lastInteractiveResizeEdges: 0'u32,
    )
  )
  if externalId != NullExternalWindowId:
    model.externalWindowIds[externalId] = id
  model.windowTags[id] = EmptyTagMask
  id

proc pendingDialogFocusContains*(model: Model, winId: WindowId): bool =
  for pending in model.pendingDialogFocusWindows:
    if pending == winId:
      return true
  false

proc enqueuePendingDialogFocus*(model: var Model, winId: WindowId): bool =
  if winId == NullWindowId or model.windows.entity(winId).isNone:
    return false
  if model.pendingDialogFocusContains(winId):
    return false
  model.pendingDialogFocusWindows.add(winId)
  true

proc clearPendingDialogFocus*(model: var Model, winId: WindowId): bool =
  if winId == NullWindowId or model.pendingDialogFocusWindows.len == 0:
    return false
  var kept: seq[WindowId] = @[]
  for pending in model.pendingDialogFocusWindows:
    if pending != winId:
      kept.add(pending)
  result = kept.len != model.pendingDialogFocusWindows.len
  if result:
    model.pendingDialogFocusWindows = kept

proc clearPendingDialogFocusRefs(
    model: var Model, winId: WindowId, externalId: ExternalWindowId
): bool =
  if model.pendingDialogFocusWindows.len == 0:
    return false
  var kept: seq[WindowId] = @[]
  for pending in model.pendingDialogFocusWindows:
    let pendingOpt = model.windows.entity(pending)
    if pending == winId or pendingOpt.isNone or
        pendingOpt.get().parentExternalId == externalId:
      result = true
    else:
      kept.add(pending)
  if result:
    model.pendingDialogFocusWindows = kept

proc setWindowCreatedState*(
    model: var Model,
    winId: WindowId,
    title = "",
    appId = "",
    identifier = "",
    pid = 0'i32,
    widthProportion = 1.0'f32,
    heightProportion = 1.0'f32,
    isFloating = false,
    isFullscreen = false,
    isMaximized = false,
    isSticky = false,
    isOverlay = false,
    isUnmanagedGlobal = false,
    fullscreenOutput = NullExternalOutputId,
    floatingGeom = Rect(),
    parentAutoFloating = false,
    manualFloatingPosition = false,
    admissionState = WindowAdmissionState.Admitted,
    focusAfterAdmission = false,
    parentExternalId = NullExternalWindowId,
    keyboardShortcutsInhibit = false,
    idleInhibitMode = WindowRuleIdleInhibitMode.IdleInhibitNone,
    isTerminal = false,
    allowSwallow = true,
    preserveRuntimeState = false,
): bool =
  let currentOpt = model.windows.entity(winId)
  if currentOpt.isNone:
    return false
  let current = currentOpt.get()
  model.windows.mEntity(winId) = WindowData(
    id: winId,
    externalId: current.externalId,
    pid: if preserveRuntimeState: current.pid else: pid,
    title: title,
    appId: appId,
    identifier: identifier,
    widthProportion:
      if preserveRuntimeState:
        current.widthProportion
      else:
        sanitizeWindowProportion(widthProportion, current.widthProportion),
    heightProportion:
      if preserveRuntimeState:
        current.heightProportion
      else:
        sanitizeWindowProportion(heightProportion, current.heightProportion),
    tileWeight: if preserveRuntimeState: current.tileWeight else: 0.0'f32,
    isFloating: if preserveRuntimeState: current.isFloating else: isFloating,
    isFullscreen: if preserveRuntimeState: current.isFullscreen else: isFullscreen,
    isMaximized: if preserveRuntimeState: current.isMaximized else: isMaximized,
    isMinimized: if preserveRuntimeState: current.isMinimized else: false,
    isSticky: if preserveRuntimeState: current.isSticky else: isSticky,
    isOverlay: if preserveRuntimeState: current.isOverlay else: isOverlay,
    isUnmanagedGlobal:
      if preserveRuntimeState: current.isUnmanagedGlobal else: isUnmanagedGlobal,
    fullscreenOutput:
      if preserveRuntimeState: current.fullscreenOutput else: fullscreenOutput,
    actualW: if preserveRuntimeState: current.actualW else: 0'i32,
    actualH: if preserveRuntimeState: current.actualH else: 0'i32,
    clientMinWidth: if preserveRuntimeState: current.clientMinWidth else: 0'i32,
    clientMinHeight: if preserveRuntimeState: current.clientMinHeight else: 0'i32,
    clientMaxWidth: if preserveRuntimeState: current.clientMaxWidth else: 0'i32,
    clientMaxHeight: if preserveRuntimeState: current.clientMaxHeight else: 0'i32,
    minWidth: if preserveRuntimeState: current.minWidth else: 0'i32,
    minHeight: if preserveRuntimeState: current.minHeight else: 0'i32,
    maxWidth: if preserveRuntimeState: current.maxWidth else: 0'i32,
    maxHeight: if preserveRuntimeState: current.maxHeight else: 0'i32,
    hasDecorationHint: if preserveRuntimeState: current.hasDecorationHint else: false,
    decorationHint: if preserveRuntimeState: current.decorationHint else: 0'u32,
    hasPresentationHint:
      if preserveRuntimeState: current.hasPresentationHint else: false,
    presentationHint: if preserveRuntimeState: current.presentationHint else: 0'u32,
    floatingGeom: if preserveRuntimeState: current.floatingGeom else: floatingGeom,
    parentAutoFloating:
      if preserveRuntimeState: current.parentAutoFloating else: parentAutoFloating,
    manualFloatingPosition:
      if preserveRuntimeState:
        current.manualFloatingPosition
      else:
        manualFloatingPosition,
    returnToFloating: preserveRuntimeState and current.returnToFloating,
    admissionState: admissionState,
    focusAfterAdmission: focusAfterAdmission,
    parentExternalId: parentExternalId,
    keyboardShortcutsInhibit: keyboardShortcutsInhibit,
    keyboardShortcutsInhibitBypass:
      if preserveRuntimeState: current.keyboardShortcutsInhibitBypass else: false,
    idleInhibitMode:
      if preserveRuntimeState: current.idleInhibitMode else: idleInhibitMode,
    isTerminal: if preserveRuntimeState: current.isTerminal else: isTerminal,
    allowSwallow: if preserveRuntimeState: current.allowSwallow else: allowSwallow,
    lastInteractiveResizeStartMs:
      if preserveRuntimeState: current.lastInteractiveResizeStartMs else: 0'i64,
    lastInteractiveResizeEdges:
      if preserveRuntimeState: current.lastInteractiveResizeEdges else: 0'u32,
  )
  true

proc destroyWindow*(model: var Model, winId: WindowId): bool =
  let winOpt = model.windows.entity(winId)
  if winOpt.isNone:
    return false
  discard model.clearPendingDialogFocusRefs(winId, winOpt.get().externalId)

  var tagIds: seq[TagId] = @[]
  for tagId, placementWinId, _ in model.placementsWithId():
    if placementWinId == winId:
      tagIds.add(tagId)
  for tagId in tagIds:
    discard model.removeWindowFromTag(tagId, winId)
  discard model.removeWindowFromGroups(winId)

  let externalId = winOpt.get().externalId
  if externalId != NullExternalWindowId:
    model.externalWindowIds.del(externalId)
  discard model.removeScratchpadRef(winId)
  discard model.clearSwallowRelations(winId)
  model.windowTags.del(winId)
  discard model.removeFocusHistoryRef(winId)
  for _, tag in model.tagsWithId():
    if tag.focusedWindow == winId:
      model.tags.mEntity(tag.id).focusedWindow = NullWindowId
  model.windows.delete(winId)

proc setWindowMinimized*(model: var Model, winId: WindowId, minimized: bool): bool =
  if model.windows.entity(winId).isNone:
    return false
  if minimized:
    discard model.clearPendingDialogFocus(winId)
  model.windows.mEntity(winId).isMinimized = minimized
  true

proc preserveWindowRuntimeAttributes*(
    model: var Model, winId: WindowId, source: WindowData
): bool =
  let currentOpt = model.windows.entity(winId)
  if currentOpt.isNone:
    return false
  let current = currentOpt.get()
  if current.widthProportion == source.widthProportion and current.pid == source.pid and
      current.heightProportion == source.heightProportion and
      current.tileWeight == source.tileWeight and current.isFloating == source.isFloating and
      current.isFullscreen == source.isFullscreen and
      current.isMaximized == source.isMaximized and
      current.isMinimized == source.isMinimized and current.isSticky == source.isSticky and
      current.isOverlay == source.isOverlay and
      current.isUnmanagedGlobal == source.isUnmanagedGlobal and
      current.fullscreenOutput == source.fullscreenOutput and
      current.actualW == source.actualW and current.actualH == source.actualH and
      current.clientMinWidth == source.clientMinWidth and
      current.clientMinHeight == source.clientMinHeight and
      current.clientMaxWidth == source.clientMaxWidth and
      current.clientMaxHeight == source.clientMaxHeight and
      current.minWidth == source.minWidth and current.minHeight == source.minHeight and
      current.maxWidth == source.maxWidth and current.maxHeight == source.maxHeight and
      current.hasDecorationHint == source.hasDecorationHint and
      current.decorationHint == source.decorationHint and
      current.hasPresentationHint == source.hasPresentationHint and
      current.presentationHint == source.presentationHint and
      current.floatingGeom == source.floatingGeom and
      current.parentAutoFloating == source.parentAutoFloating and
      current.manualFloatingPosition == source.manualFloatingPosition and
      current.returnToFloating == source.returnToFloating and
      current.parentExternalId == source.parentExternalId and
      current.keyboardShortcutsInhibit == source.keyboardShortcutsInhibit and
      current.keyboardShortcutsInhibitBypass == source.keyboardShortcutsInhibitBypass and
      current.idleInhibitMode == source.idleInhibitMode and
      current.isTerminal == source.isTerminal and
      current.allowSwallow == source.allowSwallow and
      current.lastInteractiveResizeStartMs == source.lastInteractiveResizeStartMs and
      current.lastInteractiveResizeEdges == source.lastInteractiveResizeEdges:
    return false

  var win = model.windows.mEntity(winId)
  win.pid = source.pid
  win.widthProportion =
    sanitizeWindowProportion(source.widthProportion, current.widthProportion)
  win.heightProportion =
    sanitizeWindowProportion(source.heightProportion, current.heightProportion)
  win.tileWeight = sanitizeTileWeight(source.tileWeight)
  win.isFloating = source.isFloating
  win.isFullscreen = source.isFullscreen
  win.isMaximized = source.isMaximized
  win.isMinimized = source.isMinimized
  win.isSticky = source.isSticky
  win.isOverlay = source.isOverlay
  win.isUnmanagedGlobal = source.isUnmanagedGlobal
  win.fullscreenOutput = source.fullscreenOutput
  win.actualW = source.actualW
  win.actualH = source.actualH
  win.clientMinWidth = source.clientMinWidth
  win.clientMinHeight = source.clientMinHeight
  win.clientMaxWidth = source.clientMaxWidth
  win.clientMaxHeight = source.clientMaxHeight
  win.minWidth = source.minWidth
  win.minHeight = source.minHeight
  win.maxWidth = source.maxWidth
  win.maxHeight = source.maxHeight
  win.hasDecorationHint = source.hasDecorationHint
  win.decorationHint = source.decorationHint
  win.hasPresentationHint = source.hasPresentationHint
  win.presentationHint = source.presentationHint
  win.floatingGeom = source.floatingGeom
  win.parentAutoFloating = source.parentAutoFloating
  win.manualFloatingPosition = source.manualFloatingPosition
  win.returnToFloating = source.returnToFloating
  win.parentExternalId = source.parentExternalId
  win.keyboardShortcutsInhibit = source.keyboardShortcutsInhibit
  win.keyboardShortcutsInhibitBypass = source.keyboardShortcutsInhibitBypass
  win.idleInhibitMode = source.idleInhibitMode
  win.isTerminal = source.isTerminal
  win.allowSwallow = source.allowSwallow
  win.lastInteractiveResizeStartMs = source.lastInteractiveResizeStartMs
  win.lastInteractiveResizeEdges = source.lastInteractiveResizeEdges
  true

proc setWindowWidthProportion*(
    model: var Model, winId: WindowId, widthProportion: float32
): bool =
  if model.windows.entity(winId).isNone:
    return false
  if not validWindowProportion(widthProportion):
    return false
  model.windows.mEntity(winId).widthProportion =
    normalizeWindowProportion(widthProportion)
  true

proc setWindowHeightProportion*(
    model: var Model, winId: WindowId, heightProportion: float32
): bool =
  if model.windows.entity(winId).isNone:
    return false
  if not validWindowProportion(heightProportion):
    return false
  model.windows.mEntity(winId).heightProportion =
    normalizeWindowProportion(heightProportion)
  true

proc setWindowTileWeight*(model: var Model, winId: WindowId, weight: float32): bool =
  ## Sets the window's share weight within its master or stack group in the
  ## bundled tile layouts. Weights are relative; layouts normalize them.
  if model.windows.entity(winId).isNone:
    return false
  let next = sanitizeTileWeight(weight)
  if next == 0.0'f32:
    return false
  model.windows.mEntity(winId).tileWeight = next
  true

proc setWindowInteractiveResizeStart*(
    model: var Model, winId: WindowId, startedMs: int64, edges: uint32
): bool =
  if model.windows.entity(winId).isNone:
    return false
  model.windows.mEntity(winId).lastInteractiveResizeStartMs = max(0'i64, startedMs)
  model.windows.mEntity(winId).lastInteractiveResizeEdges = edges
  true

proc setWindowTitle*(model: var Model, winId: WindowId, title: string): bool =
  if model.windows.entity(winId).isNone:
    return false
  if model.windows.mEntity(winId).title == title:
    return false
  model.windows.mEntity(winId).title = title
  true

proc setWindowAppId*(model: var Model, winId: WindowId, appId: string): bool =
  if model.windows.entity(winId).isNone:
    return false
  if model.windows.mEntity(winId).appId == appId:
    return false
  model.windows.mEntity(winId).appId = appId
  true

proc setWindowIdentifier*(model: var Model, winId: WindowId, identifier: string): bool =
  if model.windows.entity(winId).isNone:
    return false
  if model.windows.mEntity(winId).identifier == identifier:
    return false
  model.windows.mEntity(winId).identifier = identifier
  true

proc setWindowPid*(model: var Model, winId: WindowId, pid: int32): bool =
  if model.windows.entity(winId).isNone:
    return false
  if model.windows.mEntity(winId).pid == pid:
    return false
  model.windows.mEntity(winId).pid = max(0'i32, pid)
  true

proc setWindowParent*(
    model: var Model, winId: WindowId, parentExternalId: ExternalWindowId
): bool =
  if model.windows.entity(winId).isNone:
    return false
  discard model.clearPendingDialogFocus(winId)
  model.windows.mEntity(winId).parentExternalId = parentExternalId
  true

proc setWindowDimensions*(
    model: var Model, winId: WindowId, actualW, actualH: int32
): bool =
  let winOpt = model.windows.entity(winId)
  if winOpt.isNone:
    return false
  let nextW = max(0'i32, actualW)
  let nextH = max(0'i32, actualH)
  let win = winOpt.get()
  if win.actualW == nextW and win.actualH == nextH:
    return false
  model.windows.mEntity(winId).actualW = nextW
  model.windows.mEntity(winId).actualH = nextH
  true

proc setWindowRestoredState*(
    model: var Model, winId: WindowId, restored: RestoredWindowData
): bool =
  let currentOpt = model.windows.entity(winId)
  if currentOpt.isNone:
    return false
  let current = currentOpt.get()
  model.windows.mEntity(winId).widthProportion =
    sanitizeWindowProportion(restored.widthProportion, current.widthProportion)
  model.windows.mEntity(winId).heightProportion =
    sanitizeWindowProportion(restored.heightProportion, current.heightProportion)
  model.windows.mEntity(winId).tileWeight = sanitizeTileWeight(restored.tileWeight)
  model.windows.mEntity(winId).isFloating =
    restored.isFloating or restored.isUnmanagedGlobal
  model.windows.mEntity(winId).parentAutoFloating = false
  model.windows.mEntity(winId).manualFloatingPosition = restored.manualFloatingPosition
  model.windows.mEntity(winId).returnToFloating = restored.returnToFloating
  model.windows.mEntity(winId).admissionState = WindowAdmissionState.Admitted
  model.windows.mEntity(winId).focusAfterAdmission = false
  model.windows.mEntity(winId).isFullscreen =
    restored.isFullscreen and not restored.isUnmanagedGlobal
  model.windows.mEntity(winId).isMaximized =
    restored.isMaximized and not restored.isUnmanagedGlobal
  model.windows.mEntity(winId).isMinimized = restored.isMinimized
  model.windows.mEntity(winId).isSticky =
    restored.isSticky and not restored.isUnmanagedGlobal
  model.windows.mEntity(winId).isUnmanagedGlobal = restored.isUnmanagedGlobal
  model.windows.mEntity(winId).fullscreenOutput = restored.fullscreenOutput
  model.windows.mEntity(winId).floatingGeom = restored.floatingGeom
  if restored.parentExternalId != NullExternalWindowId:
    model.windows.mEntity(winId).parentExternalId = restored.parentExternalId
  model.windows.mEntity(winId).pid = restored.pid
  model.windows.mEntity(winId).isTerminal = restored.isTerminal
  model.windows.mEntity(winId).allowSwallow = restored.allowSwallow
  model.windows.mEntity(winId).actualW = restored.actualW
  model.windows.mEntity(winId).actualH = restored.actualH
  true

proc setWindowEffectiveDimensionsHint*(
    model: var Model, winId: WindowId, minWidth, minHeight, maxWidth, maxHeight: int32
): bool =
  if model.windows.entity(winId).isNone:
    return false

  var maxW = max(0'i32, maxWidth)
  var maxH = max(0'i32, maxHeight)
  let minW = max(0'i32, minWidth)
  let minH = max(0'i32, minHeight)
  if maxW > 0 and maxW < minW:
    maxW = minW
  if maxH > 0 and maxH < minH:
    maxH = minH

  model.windows.mEntity(winId).minWidth = minW
  model.windows.mEntity(winId).minHeight = minH
  model.windows.mEntity(winId).maxWidth = maxW
  model.windows.mEntity(winId).maxHeight = maxH
  true

proc setWindowDimensionsHint*(
    model: var Model, winId: WindowId, minWidth, minHeight, maxWidth, maxHeight: int32
): bool =
  if model.windows.entity(winId).isNone:
    return false

  model.windows.mEntity(winId).clientMinWidth = max(0'i32, minWidth)
  model.windows.mEntity(winId).clientMinHeight = max(0'i32, minHeight)
  model.windows.mEntity(winId).clientMaxWidth = max(0'i32, maxWidth)
  model.windows.mEntity(winId).clientMaxHeight = max(0'i32, maxHeight)
  model.setWindowEffectiveDimensionsHint(
    winId, minWidth, minHeight, maxWidth, maxHeight
  )

proc setWindowDecorationHint*(model: var Model, winId: WindowId, hint: uint32): bool =
  if model.windows.entity(winId).isNone:
    return false
  model.windows.mEntity(winId).hasDecorationHint = true
  model.windows.mEntity(winId).decorationHint = hint
  true

proc setWindowPresentationHint*(model: var Model, winId: WindowId, hint: uint32): bool =
  if model.windows.entity(winId).isNone:
    return false
  model.windows.mEntity(winId).hasPresentationHint = true
  model.windows.mEntity(winId).presentationHint = hint
  true

proc setWindowFloating*(
    model: var Model,
    winId: WindowId,
    floating: bool,
    floatingGeom = Rect(),
    parentAutoFloating = false,
): bool =
  if model.windows.entity(winId).isNone:
    return false
  if not floating:
    discard model.clearPendingDialogFocus(winId)
  model.windows.mEntity(winId).isFloating = floating
  model.windows.mEntity(winId).parentAutoFloating = floating and parentAutoFloating
  model.windows.mEntity(winId).manualFloatingPosition = false
  if floating:
    model.windows.mEntity(winId).floatingGeom = floatingGeom
  discard model.syncWindowFrameSubstrateForFloating(winId, floating)
  true

proc setWindowReturnToFloating*(
    model: var Model, winId: WindowId, returnToFloating: bool
): bool =
  if model.windows.entity(winId).isNone or
      model.windows.entity(winId).get().returnToFloating == returnToFloating:
    return false
  model.windows.mEntity(winId).returnToFloating = returnToFloating
  true

proc setWindowFloatingGeom*(
    model: var Model, winId: WindowId, floatingGeom: Rect
): bool =
  if model.windows.entity(winId).isNone:
    return false
  model.windows.mEntity(winId).floatingGeom = floatingGeom
  model.windows.mEntity(winId).parentAutoFloating = false
  true

proc setWindowManualFloatingGeom*(
    model: var Model, winId: WindowId, floatingGeom: Rect
): bool =
  if not model.setWindowFloatingGeom(winId, floatingGeom):
    return false
  model.windows.mEntity(winId).manualFloatingPosition = true
  true

proc returnToFloatingIfDone*(model: var Model, winId: WindowId): bool =
  ## Float a window again at its remembered geometry once it has left both
  ## fullscreen and maximize, if it was floating when it entered them.
  let win = model.windows.entity(winId)
  if win.isNone or not win.get().returnToFloating or win.get().isFullscreen or
      win.get().isMaximized:
    return false
  let geom = win.get().floatingGeom
  let manual = win.get().manualFloatingPosition
  result = model.setWindowFloating(winId, true, geom)
  if manual:
    discard model.setWindowManualFloatingGeom(winId, geom)
  discard model.setWindowReturnToFloating(winId, false)

proc setWindowAdmission*(
    model: var Model,
    winId: WindowId,
    admissionState: WindowAdmissionState,
    focusAfterAdmission = false,
): bool =
  if model.windows.entity(winId).isNone:
    return false
  model.windows.mEntity(winId).admissionState = admissionState
  model.windows.mEntity(winId).focusAfterAdmission =
    admissionState == WindowAdmissionState.PendingAdmission and focusAfterAdmission
  true

proc setWindowFullscreen*(
    model: var Model, winId: WindowId, fullscreen: bool, outputId = NullExternalOutputId
): bool =
  if model.windows.entity(winId).isNone:
    return false
  model.windows.mEntity(winId).isFullscreen = fullscreen
  model.windows.mEntity(winId).fullscreenOutput =
    if fullscreen: outputId else: NullExternalOutputId
  true

proc setWindowMaximized*(model: var Model, winId: WindowId, maximized: bool): bool =
  if model.windows.entity(winId).isNone:
    return false
  model.windows.mEntity(winId).isMaximized = maximized
  if maximized:
    model.windows.mEntity(winId).isMinimized = false
  true

proc setWindowSticky*(model: var Model, winId: WindowId, sticky: bool): bool =
  if model.windows.entity(winId).isNone:
    return false
  if model.windows.mEntity(winId).isSticky == sticky:
    return false
  model.windows.mEntity(winId).isSticky = sticky
  true

proc setWindowOverlay*(model: var Model, winId: WindowId, overlay: bool): bool =
  if model.windows.entity(winId).isNone:
    return false
  if model.windows.mEntity(winId).isOverlay == overlay:
    return false
  model.windows.mEntity(winId).isOverlay = overlay
  true

proc setWindowTerminalPolicy*(
    model: var Model, winId: WindowId, terminal, allowSwallow: bool
): bool =
  if model.windows.entity(winId).isNone:
    return false
  var win = model.windows.mEntity(winId)
  if win.isTerminal == terminal and win.allowSwallow == allowSwallow:
    return false
  win.isTerminal = terminal
  win.allowSwallow = allowSwallow
  true

proc setWindowKeyboardShortcutsInhibit*(
    model: var Model, winId: WindowId, inhibited: bool, bypass: bool
): bool =
  if model.windows.entity(winId).isNone:
    return false
  let nextBypass = inhibited and bypass
  let win = model.windows.entity(winId).get()
  if win.keyboardShortcutsInhibit == inhibited and
      win.keyboardShortcutsInhibitBypass == nextBypass:
    return false
  model.windows.mEntity(winId).keyboardShortcutsInhibit = inhibited
  model.windows.mEntity(winId).keyboardShortcutsInhibitBypass = nextBypass
  true

proc setWindowIdleInhibitMode*(
    model: var Model, winId: WindowId, mode: WindowRuleIdleInhibitMode
): bool =
  if model.windows.entity(winId).isNone:
    return false
  if model.windows.mEntity(winId).idleInhibitMode == mode:
    return false
  model.windows.mEntity(winId).idleInhibitMode = mode
  true

proc toggleWindowKeyboardShortcutsInhibit*(model: var Model, winId: WindowId): bool =
  let winOpt = model.windows.entity(winId)
  if winOpt.isNone:
    return false
  if winOpt.get().keyboardShortcutsInhibit:
    model.windows.mEntity(winId).keyboardShortcutsInhibitBypass =
      not winOpt.get().keyboardShortcutsInhibitBypass
  else:
    model.windows.mEntity(winId).keyboardShortcutsInhibit = true
    model.windows.mEntity(winId).keyboardShortcutsInhibitBypass = false
  true
