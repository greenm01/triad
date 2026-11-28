import std/options
import focus, placement, window_policy, window_rules
import ../core/layout_selection_codec
import ../core/native_layout_codec
import ../state/engine
from ../types/runtime_values import LayoutMode, WindowRuleMaximizePolicy

proc requestedFullscreenOutputValid(model: Model, requested: ExternalOutputId): bool =
  requested != NullExternalOutputId and
    model.outputForExternal(requested) != NullOutputId

proc outputFullscreenExternalId(model: Model, outputId: OutputId): ExternalOutputId =
  if outputId == NullOutputId:
    return NullExternalOutputId
  let output = model.output(outputId)
  if output.isSome:
    return output.get().externalId
  return NullExternalOutputId

proc chooseFullscreenOutput*(
    model: Model, requested: ExternalOutputId
): ExternalOutputId =
  if requested != NullExternalOutputId and
      model.requestedFullscreenOutputValid(requested):
    return requested
  result = model.outputFullscreenExternalId(model.activeOutput)
  if result != NullExternalOutputId:
    return
  if model.primaryOutput != NullOutputId and model.hasOutput(model.primaryOutput):
    result = model.outputFullscreenExternalId(model.primaryOutput)
    if result != NullExternalOutputId:
      return
  if requested != NullExternalOutputId:
    return requested
  return NullExternalOutputId

proc chooseFullscreenOutputForWindow(
    model: Model, winId: WindowId, requested: ExternalOutputId
): ExternalOutputId =
  if requested != NullExternalOutputId and
      model.requestedFullscreenOutputValid(requested):
    return requested
  let position = model.firstWindowPosition(winId)
  if position.found:
    result = model.outputFullscreenExternalId(model.workspaceOutput(position.tagId))
    if result != NullExternalOutputId:
      return
  return model.chooseFullscreenOutput(requested)

proc updateWindowDimensionsForExternal*(
    model: var Model, externalId: ExternalWindowId, w, h: int32
): bool =
  let winId = model.windowForExternal(externalId)
  winId != NullWindowId and model.setWindowDimensions(winId, w, h)

proc updateWindowDecorationHintForExternal*(
    model: var Model, externalId: ExternalWindowId, hint: uint32
): bool =
  let winId = model.windowForExternal(externalId)
  winId != NullWindowId and model.setWindowDecorationHint(winId, hint)

proc updateWindowPresentationHintForExternal*(
    model: var Model, externalId: ExternalWindowId, hint: uint32
): bool =
  let winId = model.windowForExternal(externalId)
  winId != NullWindowId and model.setWindowPresentationHint(winId, hint)

proc updateWindowParentForExternal*(
    model: var Model, externalId: ExternalWindowId, parentExternalId: ExternalWindowId
): bool =
  let winId = model.windowForExternal(externalId)
  if winId == NullWindowId:
    return false
  let winOpt = model.windowData(winId)
  if winOpt.isNone:
    return false
  if winOpt.get().parentExternalId == parentExternalId:
    return false
  let wasPending = winOpt.get().admissionState == WindowAdmissionState.PendingAdmission
  result = true
  if wasPending:
    discard model.setWindowAdmission(winId, WindowAdmissionState.Admitted)
  discard model.setWindowParent(winId, parentExternalId)
  if parentExternalId != NullExternalWindowId:
    result = model.applyParentFloatingPolicy(winId, parentExternalId) or result

proc updateWindowIdentifierForExternal*(
    model: var Model, externalId: ExternalWindowId, identifier: string
): bool =
  let winId = model.windowForExternal(externalId)
  winId != NullWindowId and model.setWindowIdentifier(winId, identifier)

proc updateWindowAppIdForExternal*(
    model: var Model, externalId: ExternalWindowId, appId: string
): bool =
  let winId = model.windowForExternal(externalId)
  if winId == NullWindowId:
    return false
  if not model.setWindowAppId(winId, appId):
    return false
  let winOpt = model.windowData(winId)
  if winOpt.isSome:
    discard model.setWindowKeyboardShortcutsInhibit(
      winId, model.windowKeyboardShortcutsInhibit(winOpt.get()), false
    )
    discard model.applyWindowRuleBounds(winId)
  true

proc updateWindowTitleForExternal*(
    model: var Model, externalId: ExternalWindowId, title: string
): bool =
  let winId = model.windowForExternal(externalId)
  if winId == NullWindowId:
    return false
  if not model.setWindowTitle(winId, title):
    return false
  let winOpt = model.windowData(winId)
  if winOpt.isSome:
    discard model.setWindowKeyboardShortcutsInhibit(
      winId, model.windowKeyboardShortcutsInhibit(winOpt.get()), false
    )
    discard model.applyWindowRuleBounds(winId)
  true

proc updateWindowTitleForExternalDetailed*(
    model: var Model, externalId: ExternalWindowId, title: string
): tuple[dirty: bool, manageDirty: bool] =
  let winId = model.windowForExternal(externalId)
  if winId == NullWindowId:
    return
  if not model.setWindowTitle(winId, title):
    return
  result.dirty = true
  let winOpt = model.windowData(winId)
  if winOpt.isSome:
    result.manageDirty =
      model.setWindowKeyboardShortcutsInhibit(
        winId, model.windowKeyboardShortcutsInhibit(winOpt.get()), false
      ) or result.manageDirty
    result.manageDirty = model.applyWindowRuleBounds(winId) or result.manageDirty

proc updateWindowDimensionsHintForExternal*(
    model: var Model,
    externalId: ExternalWindowId,
    minWidth, minHeight, maxWidth, maxHeight: int32,
): bool =
  let winId = model.windowForExternal(externalId)
  if winId == NullWindowId:
    return false
  result =
    model.setWindowDimensionsHint(winId, minWidth, minHeight, maxWidth, maxHeight)
  result = model.applyWindowRuleBounds(winId) or result
  let winOpt = model.windowData(winId)
  if winOpt.isSome and winOpt.get().parentExternalId != NullExternalWindowId:
    result = model.reconcileParentedWindowPolicy(winId) or result
  else:
    result = model.applyFixedSizeFloatingPolicy(winId) or result

proc enterScreenSizedState(model: var Model, winId: WindowId): bool =
  ## Fullscreen and maximize-to-edges live in the tiled layout, as in niri. A
  ## floating window moves there and remembers to float again afterwards.
  let win = model.window(winId)
  if win.isNone or not win.get().isFloating:
    return false
  result = model.setWindowFloating(winId, false)
  if win.get().manualFloatingPosition:
    # Remember a hand-placed position for the trip back.
    discard model.setWindowManualFloatingGeom(winId, win.get().floatingGeom)
  result = model.setWindowReturnToFloating(winId, true) or result

proc takeOwnScrollerColumn(model: var Model, winId: WindowId): bool =
  ## A screen-sized window shows alone in its column, so give it a column of
  ## its own; otherwise the windows it shares one with could not be reached.
  let position = model.firstWindowPosition(winId)
  if not position.found:
    return false
  let tagOpt = model.tagData(position.tagId)
  if tagOpt.isNone or tagOpt.get().customLayoutId.layoutIdString().len > 0 or
      tagOpt.get().nativeLayoutId.nativeLayoutIdString().len > 0 or
      tagOpt.get().layoutMode notin {LayoutMode.Scroller, LayoutMode.VerticalScroller}:
    return false
  model.expelWindowToOwnColumn(position.tagId, winId)

proc retargetWindowTag(model: var Model, winId: WindowId) =
  let position = model.firstWindowPosition(winId)
  if position.found:
    discard model.requestTagViewportRetarget(position.tagId)

proc applyWindowFullscreen(
    model: var Model, winId: WindowId, fullscreen: bool, outputId: ExternalOutputId
): bool =
  if fullscreen:
    result = model.enterScreenSizedState(winId)
  result = model.setWindowFullscreen(winId, fullscreen, outputId) or result
  if fullscreen:
    result = model.takeOwnScrollerColumn(winId) or result
  else:
    result = model.returnToFloatingIfDone(winId) or result
  model.retargetWindowTag(winId)

proc requestFullscreenForExternal*(
    model: var Model, externalId: ExternalWindowId, requestedOutput: ExternalOutputId
): bool =
  let winId = model.windowForExternal(externalId)
  if winId == NullWindowId:
    return false
  model.applyWindowFullscreen(
    winId, true, model.chooseFullscreenOutputForWindow(winId, requestedOutput)
  )

proc exitFullscreenForExternal*(model: var Model, externalId: ExternalWindowId): bool =
  let winId = model.windowForExternal(externalId)
  winId != NullWindowId and
    model.applyWindowFullscreen(winId, false, NullExternalOutputId)

proc toggleFullscreenForExternal*(
    model: var Model, externalId: ExternalWindowId
): bool =
  let winId = model.windowForExternal(externalId)
  let win = model.window(winId)
  if win.isNone:
    return false
  let nextFullscreen = not win.get().isFullscreen
  model.applyWindowFullscreen(
    winId,
    nextFullscreen,
    if nextFullscreen:
      model.chooseFullscreenOutputForWindow(winId, NullExternalOutputId)
    else:
      NullExternalOutputId,
  )

proc maximizePolicyFor(
    model: Model, winId: WindowId, win: WindowData
): WindowRuleMaximizePolicy =
  let ruleMatch = model.windowRuleFor(winId, win)
  if ruleMatch.found and ruleMatch.rule.maximizePolicySet:
    ruleMatch.rule.maximizePolicy
  else:
    WindowRuleMaximizePolicy.Edge

proc firstPolicyColumnPosition(
    model: Model, winId: WindowId
): tuple[found: bool, tagId: TagId, columnId: ColumnId] =
  let position = model.firstWindowPosition(winId)
  if not position.found:
    return (false, NullTagId, NullColumnId)
  let tagOpt = model.tagData(position.tagId)
  if tagOpt.isNone or tagOpt.get().customLayoutId.layoutIdString().len > 0 or
      tagOpt.get().nativeLayoutId.nativeLayoutIdString().len > 0 or
      tagOpt.get().layoutMode notin {LayoutMode.Scroller, LayoutMode.VerticalScroller}:
    return (false, NullTagId, NullColumnId)
  let placement = model.placementForWindowOnTag(position.tagId, winId)
  if placement.isNone:
    return (false, NullTagId, NullColumnId)
  (true, position.tagId, placement.get().columnId)

proc setPolicyColumnFullWidth(
    model: var Model, winId: WindowId, fullWidth: bool
): bool =
  let position = model.firstPolicyColumnPosition(winId)
  if not position.found:
    return false
  result = model.setColumnFullWidth(position.columnId, fullWidth)
  if result and position.tagId == model.activeTag:
    discard model.requestTagViewportRetarget(position.tagId)

proc policyColumnFullWidth(model: Model, winId: WindowId): bool =
  let position = model.firstPolicyColumnPosition(winId)
  if not position.found:
    return false
  let columnOpt = model.columnData(position.columnId)
  columnOpt.isSome and columnOpt.get().isFullWidth

proc applyWindowMaximized(model: var Model, winId: WindowId, maximized: bool): bool =
  # Maximize-to-edges only has a screen-sized form in the scroller layouts.
  if maximized and model.firstPolicyColumnPosition(winId).found:
    result = model.enterScreenSizedState(winId)
  result = model.setWindowMaximized(winId, maximized) or result
  if maximized:
    result = model.takeOwnScrollerColumn(winId) or result
  else:
    result = model.returnToFloatingIfDone(winId) or result
  model.retargetWindowTag(winId)

proc applyMaximizePolicy*(model: var Model, winId: WindowId): bool =
  let win = model.window(winId)
  if win.isNone:
    return false
  case model.maximizePolicyFor(winId, win.get())
  of WindowRuleMaximizePolicy.Edge:
    result = model.applyWindowMaximized(winId, true)
  of WindowRuleMaximizePolicy.Column:
    let columnChanged = model.setPolicyColumnFullWidth(winId, true)
    if columnChanged or model.policyColumnFullWidth(winId):
      result = model.applyWindowMaximized(winId, false) or columnChanged
  of WindowRuleMaximizePolicy.Ignore:
    result = false

proc clearMaximizePolicy*(model: var Model, winId: WindowId): bool =
  let win = model.window(winId)
  if win.isNone:
    return false
  let policy = model.maximizePolicyFor(winId, win.get())
  result = model.applyWindowMaximized(winId, false)
  if policy in {WindowRuleMaximizePolicy.Column, WindowRuleMaximizePolicy.Ignore}:
    result = model.setPolicyColumnFullWidth(winId, false) or result

proc requestMaximizeForExternal*(model: var Model, externalId: ExternalWindowId): bool =
  let winId = model.windowForExternal(externalId)
  winId != NullWindowId and model.applyMaximizePolicy(winId)

proc requestUnmaximizeForExternal*(
    model: var Model, externalId: ExternalWindowId
): bool =
  let winId = model.windowForExternal(externalId)
  winId != NullWindowId and model.clearMaximizePolicy(winId)

proc requestMinimizeForExternal*(model: var Model, externalId: ExternalWindowId): bool =
  let winId = model.windowForExternal(externalId)
  if winId == NullWindowId or not model.setWindowMinimized(winId, true):
    return false

  for tagId, tag in model.tagsWithId():
    if tag.focusedWindow == winId:
      if model.focusMostRecentWindowOnTag(tagId):
        continue
      var focused = NullWindowId
      for candidateId, candidate in model.windowsOnTagWithId(tagId):
        if not candidate.isMinimized and candidate.windowAdmitted():
          focused = candidateId
          break
      discard model.setTagFocus(tagId, focused)
  true

proc focusedWindow*(model: Model): WindowId =
  let tagOpt = model.tag(model.activeTag)
  if tagOpt.isNone:
    return NullWindowId
  tagOpt.get().focusedWindow

proc applyWindowFloating(model: var Model, winId: WindowId, floating: bool): bool =
  let win = model.window(winId)
  if win.isNone:
    return false
  if floating and (win.get().isFullscreen or win.get().isMaximized):
    # Fullscreen and maximize live in the tiled layout, so floating ends them.
    # A window that came from floating goes back to where it was.
    result = model.setWindowFullscreen(winId, false)
    result = model.setWindowMaximized(winId, false) or result
    model.retargetWindowTag(winId)
    if model.returnToFloatingIfDone(winId):
      return true
  discard model.setWindowReturnToFloating(winId, false)
  result =
    model.setWindowFloating(
      winId,
      floating,
      if floating:
        model.floatingGeomForWindow(winId, win.get().parentExternalId)
      else:
        GeometryRect(),
    ) or result

proc toggleFloatingFocused*(model: var Model): bool =
  let winId = model.focusedWindow()
  let win = model.window(winId)
  win.isSome and model.applyWindowFloating(winId, not win.get().isFloating)

proc setFloatingForExternal*(
    model: var Model, externalId: ExternalWindowId, floating: bool
): bool =
  model.applyWindowFloating(model.windowForExternal(externalId), floating)

proc setMaximizedForExternal*(
    model: var Model, externalId: ExternalWindowId, maximized: bool
): bool =
  let winId = model.windowForExternal(externalId)
  if winId == NullWindowId:
    return false
  let position = model.firstWindowPosition(winId)
  let tagId = if position.found: position.tagId else: NullTagId
  if maximized and tagId == model.activeTag and
      model.columnFullWidthForWindowOnTag(tagId, winId):
    let placement = model.placementForWindowOnTag(tagId, winId)
    if placement.isSome:
      result = model.setColumnFullWidth(placement.get().columnId, false)
      if result:
        discard model.requestTagViewportRetarget(tagId)
  result = model.applyWindowMaximized(winId, maximized) or result

proc toggleFullscreenFocused*(model: var Model): bool =
  let winId = model.focusedWindow()
  let win = model.window(winId)
  if win.isNone:
    return false
  let nextFullscreen = not win.get().isFullscreen
  model.applyWindowFullscreen(
    winId,
    nextFullscreen,
    if nextFullscreen:
      model.chooseFullscreenOutputForWindow(winId, NullExternalOutputId)
    else:
      NullExternalOutputId,
  )

proc toggleMaximizedFocused*(model: var Model): bool =
  let winId = model.focusedWindow()
  let win = model.window(winId)
  if win.isNone:
    return false
  let policy = model.maximizePolicyFor(winId, win.get())
  if policy in {WindowRuleMaximizePolicy.Column, WindowRuleMaximizePolicy.Ignore}:
    if win.get().isMaximized or model.policyColumnFullWidth(winId):
      return model.clearMaximizePolicy(winId)
    return model.applyMaximizePolicy(winId)
  if model.columnFullWidthForWindowOnTag(model.activeTag, winId):
    let placement = model.placementForWindowOnTag(model.activeTag, winId)
    if placement.isSome:
      result = model.setColumnFullWidth(placement.get().columnId, false)
      if result:
        discard model.requestTagViewportRetarget(model.activeTag)
    if win.get().isMaximized:
      return result
  result = model.applyWindowMaximized(winId, not win.get().isMaximized)

proc minimizeFocused*(model: var Model): bool =
  let winId = model.focusedWindow()
  if winId == NullWindowId:
    return false
  let win = model.window(winId)
  if win.isNone:
    return false
  model.requestMinimizeForExternal(win.get().externalId)

proc toggleKeyboardShortcutsInhibitFocused*(model: var Model): bool =
  let winId = model.focusedWindow()
  winId != NullWindowId and model.toggleWindowKeyboardShortcutsInhibit(winId)

proc isAncestorWindow(model: Model, ancestor, winId: WindowId): bool =
  var current = winId
  for _ in 0 ..< 64:
    let win = model.window(current)
    if win.isNone or win.get().parentExternalId == NullExternalWindowId:
      return false
    current = model.windowForExternal(win.get().parentExternalId)
    if current == ancestor:
      return true
  false

proc endFullscreenUnderTiledFocus*(model: var Model): bool =
  ## Outside the scroller a fullscreen window covers its workspace, so focusing
  ## another tiled window there ends that fullscreen, as Hyprland does by
  ## default. Floating windows and the fullscreen window's own dialogs keep it.
  let focused = model.focusedWindow()
  let win = model.window(focused)
  if win.isNone or win.get().isFloating or win.get().isOverlay:
    return false
  let position = model.firstWindowPosition(focused)
  if not position.found or model.firstPolicyColumnPosition(focused).found:
    return false
  var covered: seq[WindowId] = @[]
  for winId, other in model.windowsOnTagWithId(position.tagId):
    if winId != focused and other.isFullscreen and not other.isFloating and
        not model.isAncestorWindow(winId, focused):
      covered.add(winId)
  for winId in covered:
    result = model.applyWindowFullscreen(winId, false, NullExternalOutputId) or result
