import std/tables
import ../types/projection_values

proc clampProportion(value: float32, lo = 0.05'f32, hi = 1.0'f32): float32 =
  clamp(value, lo, hi)

proc normalizeWindowProportion(value: float32): float32 =
  if value != value:
    1.0'f32
  else:
    clamp(value, 0.05'f32, 1.0'f32)

proc normalizeScrollAxisProportion(value: float32): float32 =
  if value != value:
    1.0'f32
  else:
    clamp(value, 0.05'f32, float32(high(int32)))

proc scaledWindowExtent(base: int32, proportion: float32): int32 =
  if base <= 0:
    return 0'i32
  let scaled = float64(base) * float64(normalizeWindowProportion(proportion))
  if scaled != scaled:
    return base
  if scaled >= float64(high(int32)):
    return high(int32)
  max(0'i32, int32(scaled))

proc scaledScrollAxisExtent(base: int32, proportion: float32): int32 =
  if base <= 0:
    return 0'i32
  let scaled = float64(base) * float64(normalizeScrollAxisProportion(proportion))
  if scaled != scaled:
    return base
  if scaled >= float64(high(int32)):
    return high(int32)
  max(0'i32, int32(scaled))

proc boundedExtent(value, minBound, maxBound: int32): int32 =
  let lo = max(0'i32, minBound)
  let hi =
    if maxBound > 0:
      max(maxBound, lo)
    else:
      high(int32)
  max(min(max(0'i32, value), hi), lo)

proc columnWidthBounds(
    windows: Table[ProjectionWindowId, ProjectedWindow], col: ProjectedColumn
): tuple[minBound, maxBound: int32] =
  var foundMax = false
  result.maxBound = high(int32)
  for winId in col.windows:
    if not windows.hasKey(winId):
      continue
    let win = windows[winId]
    result.minBound = max(result.minBound, win.minWidth)
    if win.maxWidth > 0:
      result.maxBound =
        if foundMax:
          min(result.maxBound, win.maxWidth)
        else:
          win.maxWidth
      foundMax = true
  if not foundMax:
    result.maxBound = 0'i32

proc columnHeightBounds(
    windows: Table[ProjectionWindowId, ProjectedWindow], col: ProjectedColumn
): tuple[minBound, maxBound: int32] =
  var foundMax = false
  result.maxBound = high(int32)
  for winId in col.windows:
    if not windows.hasKey(winId):
      continue
    let win = windows[winId]
    result.minBound = max(result.minBound, win.minHeight)
    if win.maxHeight > 0:
      result.maxBound =
        if foundMax:
          min(result.maxBound, win.maxHeight)
        else:
          win.maxHeight
      foundMax = true
  if not foundMax:
    result.maxBound = 0'i32

proc boundedColumnWidth(
    windows: Table[ProjectionWindowId, ProjectedWindow],
    col: ProjectedColumn,
    width: int32,
): int32 =
  let bounds = windows.columnWidthBounds(col)
  boundedExtent(width, bounds.minBound, bounds.maxBound)

proc boundedColumnHeight(
    windows: Table[ProjectionWindowId, ProjectedWindow],
    col: ProjectedColumn,
    height: int32,
): int32 =
  let bounds = windows.columnHeightBounds(col)
  boundedExtent(height, bounds.minBound, bounds.maxBound)

proc boundedWindowHeight(
    windows: Table[ProjectionWindowId, ProjectedWindow],
    winId: ProjectionWindowId,
    height: int32,
): int32 =
  if windows.hasKey(winId):
    let win = windows[winId]
    return boundedExtent(height, win.minHeight, win.maxHeight)
  height

proc boundedWindowWidth(
    windows: Table[ProjectionWindowId, ProjectedWindow],
    winId: ProjectionWindowId,
    width: int32,
): int32 =
  if windows.hasKey(winId):
    let win = windows[winId]
    return boundedExtent(width, win.minWidth, win.maxWidth)
  width

proc windowHeightProportion(
    windows: Table[ProjectionWindowId, ProjectedWindow], winId: ProjectionWindowId
): float32 =
  if windows.hasKey(winId):
    normalizeWindowProportion(windows[winId].heightProportion)
  else:
    1.0'f32

proc windowWidthProportion(
    windows: Table[ProjectionWindowId, ProjectedWindow], winId: ProjectionWindowId
): float32 =
  if windows.hasKey(winId):
    normalizeWindowProportion(windows[winId].widthProportion)
  else:
    1.0'f32

proc effectiveColumnProportion(col: ProjectedColumn): float32 =
  if col.isFullWidth: 1.0'f32 else: col.widthProportion

proc effectiveSingleColumnProportion(col: ProjectedColumn): float32 =
  if col.isFullWidth:
    1.0'f32
  elif col.scrollerSingleProportion > 0.0'f32:
    col.scrollerSingleProportion
  else:
    col.effectiveColumnProportion()

proc edgeColumn(
    col: ProjectedColumn, windows: Table[ProjectionWindowId, ProjectedWindow]
): bool =
  ## A column holding a fullscreen or maximized-to-edges window fills the
  ## screen and keeps that size whether or not it has focus.
  for winId in col.windows:
    if windows.hasKey(winId):
      let win = windows[winId]
      if not win.isFloating and not win.isMinimized and
          (win.isFullscreen or (win.isMaximized and not col.isFullWidth)):
        return true
  false

proc edgeInstructions(
    col: ProjectedColumn,
    windows: Table[ProjectionWindowId, ProjectedWindow],
    focused: ProjectionWindowId,
    geom: Rect,
): seq[RenderInstruction] =
  ## A screen-sized column shows one window and hides the rest behind it: the
  ## focused window if it is in the column, else its fullscreen window, else
  ## its maximized one.
  var shown = ProjectionWindowId(0)
  if focused in col.windows:
    shown = focused
  else:
    for winId in col.windows:
      if windows.hasKey(winId) and not windows[winId].isFloating and
          not windows[winId].isMinimized:
        if windows[winId].isFullscreen:
          shown = winId
          break
        if windows[winId].isMaximized and shown == ProjectionWindowId(0):
          shown = winId
  if shown != ProjectionWindowId(0):
    result.add(RenderInstruction(windowId: shown, geom: geom))

type FittedPanelsWindow = tuple[first, last: int]

proc fittedPanelSpan(positions, extents: seq[int32], first, last: int): int32 =
  positions[last] + extents[last] - positions[first]

proc previousFittedWindow(
    positions, extents: seq[int32], usable: int32, previousOffset: int32
): tuple[found: bool, first, last: int] =
  result = (false, 0, -1)
  let leftBound = previousOffset
  let rightBound = previousOffset + usable
  for i in 0 ..< positions.len:
    let left = positions[i]
    let right = left + extents[i]
    if left >= leftBound and right <= rightBound:
      if not result.found:
        result.found = true
        result.first = i
      result.last = i

proc growForward(
    window: var FittedPanelsWindow, positions, extents: seq[int32], usable: int32
) =
  while window.last + 1 < positions.len and
      fittedPanelSpan(positions, extents, window.first, window.last + 1) <= usable:
    inc window.last

proc growBackward(
    window: var FittedPanelsWindow, positions, extents: seq[int32], usable: int32
) =
  while window.first > 0 and
      fittedPanelSpan(positions, extents, window.first - 1, window.last) <= usable:
    dec window.first

proc fittedPanelsWindow(
    positions, extents: seq[int32],
    usable: int32,
    focusedIdx: int,
    previousOffset: int32,
): FittedPanelsWindow =
  ## Starts from the panels the previous offset showed whole, slides that run
  ## one panel at a time until it holds the focused panel, then grows it while
  ## neighbors still fit. Growing also repairs a run that a closed or resized
  ## panel left short.
  if focusedIdx < 0 or focusedIdx >= positions.len:
    return (0, -1)
  result = (focusedIdx, focusedIdx)
  let previous = previousFittedWindow(positions, extents, usable, previousOffset)
  if previous.found:
    result = (previous.first, previous.last)
  let movedBackward = focusedIdx < result.first
  while result.last < focusedIdx:
    inc result.last
    while result.first < result.last and
        fittedPanelSpan(positions, extents, result.first, result.last) > usable:
      inc result.first
  while result.first > focusedIdx:
    dec result.first
    while result.last > result.first and
        fittedPanelSpan(positions, extents, result.first, result.last) > usable:
      dec result.last
  if movedBackward:
    result.growBackward(positions, extents, usable)
    result.growForward(positions, extents, usable)
  else:
    result.growForward(positions, extents, usable)
    result.growBackward(positions, extents, usable)

proc fittedPanelsOffset(
    positions, extents: seq[int32],
    usable: int32,
    focusedIdx: int,
    previousOffset: int32,
): int32 =
  if focusedIdx < 0 or focusedIdx >= positions.len:
    return previousOffset
  let window =
    fittedPanelsWindow(positions, extents, usable, focusedIdx, previousOffset)
  let span = fittedPanelSpan(positions, extents, window.first, window.last)
  let left = positions[window.first]
  if span < usable:
    left - ((usable - span) div 2)
  else:
    left

proc centeredOffset(
    positions, extents: seq[int32],
    usable: int32,
    focusedIdx: int,
    previousOffset, focusedPanelOffset: int32,
    centeringTarget: string,
): float32 =
  if centeringTarget == "fit-group":
    float32(fittedPanelsOffset(positions, extents, usable, focusedIdx, previousOffset))
  else:
    float32(focusedPanelOffset)

proc layoutScroller*(
    tag: var ProjectedTag,
    windows: Table[ProjectionWindowId, ProjectedWindow],
    screen: Rect,
    outerGap, innerGap: int32,
    focusCenter: bool,
    preferCenter: bool,
    centeringPolicy: string,
    centeringTarget = "focused-panel",
    screenSizedColumns = true,
): seq[RenderInstruction] =
  ## `screenSizedColumns` gives fullscreen and maximized columns the whole
  ## screen; the overview turns it off to show them as ordinary columns.
  var instructions: seq[RenderInstruction] = @[]

  if tag.columns.len == 0:
    return instructions

  var edge = newSeq[bool](tag.columns.len)
  for i, col in tag.columns:
    edge[i] = screenSizedColumns and col.edgeColumn(windows)

  let safeOuterGap = max(0'i32, outerGap)
  let safeInnerGap = max(0'i32, innerGap)
  let usableWidth = max(0'i32, screen.w - 2 * safeOuterGap)
  let usableHeight = max(0'i32, screen.h - 2 * safeOuterGap)

  if tag.columns.len == 1 and tag.columns[0].scrollerSingleProportion > 0.0'f32:
    tag.targetViewportXOffset = 0.0'f32
    let col = tag.columns[0]
    if col.windows.len == 0:
      return instructions
    if edge[0]:
      return col.edgeInstructions(windows, tag.focusedWindow, screen)

    let colWidth = windows.boundedColumnWidth(
      col,
      int32(
        float32(usableWidth) * clampProportion(col.effectiveSingleColumnProportion())
      ),
    )
    let currentX = screen.x + safeOuterGap + ((usableWidth - colWidth) div 2)
    let numWindows = col.windows.len
    let totalInnerGaps = int32(numWindows - 1) * safeInnerGap
    let usableColHeight = max(0'i32, usableHeight - totalInnerGaps)

    if numWindows == 1:
      let winId = col.windows[0]
      let winHeight =
        if col.isFullWidth:
          usableColHeight
        else:
          windows.boundedWindowHeight(
            winId,
            scaledWindowExtent(usableColHeight, windows.windowHeightProportion(winId)),
          )
      let currentY = screen.y + safeOuterGap + ((usableColHeight - winHeight) div 2)
      instructions.add(
        RenderInstruction(
          windowId: winId,
          geom: Rect(x: currentX, y: currentY, w: colWidth, h: winHeight),
        )
      )
      return instructions

    var totalHeightProp: float32 = 0.0
    for winId in col.windows:
      totalHeightProp += windows.windowHeightProportion(winId)
    if totalHeightProp <= 0:
      totalHeightProp = 1.0

    var currentY = screen.y + safeOuterGap
    for winId in col.windows:
      let winProp = windows.windowHeightProportion(winId)
      let winHeight = windows.boundedWindowHeight(
        winId, max(0'i32, int32(float32(usableColHeight) * (winProp / totalHeightProp)))
      )

      instructions.add(
        RenderInstruction(
          windowId: winId,
          geom: Rect(x: currentX, y: currentY, w: colWidth, h: winHeight),
        )
      )
      currentY += winHeight + safeInnerGap

    return instructions

  # Calculate virtual positions and find focused column
  var virtualX: seq[int32] = @[]
  var extentsX: seq[int32] = @[]
  var totalVirtualWidth: int32 = 0
  var focusedColIdx = -1

  for i, col in tag.columns:
    if col.windows.contains(tag.focusedWindow):
      focusedColIdx = i

    let desiredWidth =
      scaledScrollAxisExtent(usableWidth, col.effectiveColumnProportion())
    let extent =
      if edge[i]:
        screen.w
      else:
        windows.boundedColumnWidth(col, max(0'i32, desiredWidth - safeInnerGap))
    let colWidth =
      if edge[i]:
        screen.w + safeInnerGap
      else:
        extent + safeInnerGap
    virtualX.add(totalVirtualWidth)
    extentsX.add(extent)
    totalVirtualWidth += colWidth

  # Calculate target offset for centering
  if focusedColIdx != -1:
    let col = tag.columns[focusedColIdx]
    let desiredWidth =
      scaledScrollAxisExtent(usableWidth, col.effectiveColumnProportion())
    let colWidth =
      windows.boundedColumnWidth(col, max(0'i32, desiredWidth - safeInnerGap)) +
      safeInnerGap
    let colCenterX = virtualX[focusedColIdx] + (colWidth div 2)
    let screenCenterX = usableWidth div 2

    if edge[focusedColIdx]:
      # Keep a focused screen-sized column lined up with the screen edges.
      tag.targetViewportXOffset = float32(safeOuterGap + virtualX[focusedColIdx])
    elif focusCenter or centeringPolicy == "always":
      tag.targetViewportXOffset = centeredOffset(
        virtualX,
        extentsX,
        usableWidth,
        focusedColIdx,
        int32(tag.targetViewportXOffset),
        colCenterX - screenCenterX,
        centeringTarget,
      )
    elif preferCenter or centeringPolicy == "on-overflow":
      # Only center if the column is out of view
      let colLeft = virtualX[focusedColIdx] - int32(tag.targetViewportXOffset)
      let colRight = colLeft + colWidth
      if colLeft < 0 or colRight > usableWidth:
        tag.targetViewportXOffset = centeredOffset(
          virtualX,
          extentsX,
          usableWidth,
          focusedColIdx,
          int32(tag.targetViewportXOffset),
          colCenterX - screenCenterX,
          centeringTarget,
        )

  # Use current offset for rendering (interpolated in update.nim)
  let renderOffset = tag.currentViewportXOffset

  # Final coordinate mapping
  for i, col in tag.columns:
    let colWidth = max(
      0'i32,
      windows.boundedColumnWidth(
        col,
        max(
          0'i32,
          scaledScrollAxisExtent(usableWidth, col.effectiveColumnProportion()) -
            safeInnerGap,
        ),
      ),
    )
    let currentX = screen.x + safeOuterGap + virtualX[i] - int32(renderOffset)

    if col.windows.len == 0:
      continue
    if edge[i]:
      instructions.add(
        col.edgeInstructions(
          windows,
          tag.focusedWindow,
          Rect(x: currentX, y: screen.y, w: screen.w, h: screen.h),
        )
      )
      continue

    let numWindows = col.windows.len
    let totalInnerGaps = int32(numWindows - 1) * safeInnerGap
    let usableColHeight = max(0'i32, usableHeight - totalInnerGaps)

    if numWindows == 1:
      let winId = col.windows[0]
      let winHeight =
        if col.isFullWidth:
          usableColHeight
        else:
          windows.boundedWindowHeight(
            winId,
            scaledWindowExtent(usableColHeight, windows.windowHeightProportion(winId)),
          )
      let currentY = screen.y + safeOuterGap + ((usableColHeight - winHeight) div 2)
      instructions.add(
        RenderInstruction(
          windowId: winId,
          geom: Rect(x: currentX, y: currentY, w: colWidth, h: winHeight),
        )
      )
      continue

    # Calculate sum of proportions for normalization
    var totalHeightProp: float32 = 0.0
    for winId in col.windows:
      totalHeightProp += windows.windowHeightProportion(winId)
    if totalHeightProp <= 0:
      totalHeightProp = 1.0

    var currentY = screen.y + safeOuterGap

    for winId in col.windows:
      # Vertical stacking within the column
      let winProp = windows.windowHeightProportion(winId)
      let winHeight = windows.boundedWindowHeight(
        winId, max(0'i32, int32(float32(usableColHeight) * (winProp / totalHeightProp)))
      )

      instructions.add(
        RenderInstruction(
          windowId: winId,
          geom: Rect(x: currentX, y: currentY, w: colWidth, h: winHeight),
        )
      )

      currentY += winHeight + safeInnerGap

  return instructions

proc layoutVerticalScroller*(
    tag: var ProjectedTag,
    windows: Table[ProjectionWindowId, ProjectedWindow],
    screen: Rect,
    outerGap, innerGap: int32,
    focusCenter: bool,
    preferCenter: bool,
    centeringPolicy: string,
    centeringTarget = "focused-panel",
    screenSizedColumns = true,
): seq[RenderInstruction] =
  ## `screenSizedColumns` gives fullscreen and maximized columns the whole
  ## screen; the overview turns it off to show them as ordinary columns.
  var instructions: seq[RenderInstruction] = @[]

  if tag.columns.len == 0:
    return instructions

  var edge = newSeq[bool](tag.columns.len)
  for i, col in tag.columns:
    edge[i] = screenSizedColumns and col.edgeColumn(windows)

  let safeOuterGap = max(0'i32, outerGap)
  let safeInnerGap = max(0'i32, innerGap)
  let usableWidth = max(0'i32, screen.w - 2 * safeOuterGap)
  let usableHeight = max(0'i32, screen.h - 2 * safeOuterGap)

  if tag.columns.len == 1 and tag.columns[0].scrollerSingleProportion > 0.0'f32:
    tag.targetViewportYOffset = 0.0'f32
    let col = tag.columns[0]
    if col.windows.len == 0:
      return instructions
    if edge[0]:
      return col.edgeInstructions(windows, tag.focusedWindow, screen)

    let colHeight = windows.boundedColumnHeight(
      col,
      int32(
        float32(usableHeight) * clampProportion(col.effectiveSingleColumnProportion())
      ),
    )
    let currentY = screen.y + safeOuterGap + ((usableHeight - colHeight) div 2)
    let numWindows = col.windows.len
    let totalInnerGaps = int32(numWindows - 1) * safeInnerGap
    let usableColWidth = max(0'i32, usableWidth - totalInnerGaps)

    if numWindows == 1:
      let winId = col.windows[0]
      let winWidth =
        if col.isFullWidth:
          usableColWidth
        else:
          windows.boundedWindowWidth(
            winId,
            scaledWindowExtent(usableColWidth, windows.windowWidthProportion(winId)),
          )
      let currentX = screen.x + safeOuterGap + ((usableColWidth - winWidth) div 2)
      instructions.add(
        RenderInstruction(
          windowId: winId,
          geom: Rect(x: currentX, y: currentY, w: winWidth, h: colHeight),
        )
      )
      return instructions

    var totalWidthProp: float32 = 0.0
    for winId in col.windows:
      totalWidthProp += windows.windowWidthProportion(winId)
    if totalWidthProp <= 0:
      totalWidthProp = 1.0

    var currentX = screen.x + safeOuterGap
    for winId in col.windows:
      let winProp = windows.windowWidthProportion(winId)
      let winWidth = windows.boundedWindowWidth(
        winId, max(0'i32, int32(float32(usableColWidth) * (winProp / totalWidthProp)))
      )

      instructions.add(
        RenderInstruction(
          windowId: winId,
          geom: Rect(x: currentX, y: currentY, w: winWidth, h: colHeight),
        )
      )
      currentX += winWidth + safeInnerGap

    return instructions

  # Calculate virtual positions and find focused column
  var virtualY: seq[int32] = @[]
  var extentsY: seq[int32] = @[]
  var totalVirtualHeight: int32 = 0
  var focusedColIdx = -1

  for i, col in tag.columns:
    if col.windows.contains(tag.focusedWindow):
      focusedColIdx = i

    let desiredHeight =
      scaledScrollAxisExtent(usableHeight, col.effectiveColumnProportion())
    let extent =
      if edge[i]:
        screen.h
      else:
        windows.boundedColumnHeight(col, max(0'i32, desiredHeight - safeInnerGap))
    let colHeight =
      if edge[i]:
        screen.h + safeInnerGap
      else:
        extent + 2'i32 * safeInnerGap
    virtualY.add(totalVirtualHeight)
    extentsY.add(extent)
    totalVirtualHeight += colHeight

  # Calculate target offset for centering
  if focusedColIdx != -1:
    let focusedCol = tag.columns[focusedColIdx]
    let desiredHeight =
      scaledScrollAxisExtent(usableHeight, focusedCol.effectiveColumnProportion())
    let colHeight =
      windows.boundedColumnHeight(focusedCol, max(0'i32, desiredHeight - safeInnerGap)) +
      safeInnerGap
    let colCenterY = virtualY[focusedColIdx] + (colHeight div 2)
    let screenCenterY = usableHeight div 2

    if edge[focusedColIdx]:
      # Keep a focused screen-sized row lined up with the screen edges.
      tag.targetViewportYOffset = float32(safeOuterGap + virtualY[focusedColIdx])
    elif focusCenter or centeringPolicy == "always":
      tag.targetViewportYOffset = centeredOffset(
        virtualY,
        extentsY,
        usableHeight,
        focusedColIdx,
        int32(tag.targetViewportYOffset),
        colCenterY - screenCenterY,
        centeringTarget,
      )
    elif preferCenter or centeringPolicy == "on-overflow":
      let colTop = virtualY[focusedColIdx] - int32(tag.targetViewportYOffset)
      let colBottom = colTop + colHeight
      if colTop < 0 or colBottom > usableHeight:
        tag.targetViewportYOffset = centeredOffset(
          virtualY,
          extentsY,
          usableHeight,
          focusedColIdx,
          int32(tag.targetViewportYOffset),
          colCenterY - screenCenterY,
          centeringTarget,
        )

  # Use current offset for rendering
  let renderOffset = tag.currentViewportYOffset

  # Final coordinate mapping
  for i, col in tag.columns:
    let colHeight = max(
      0'i32,
      windows.boundedColumnHeight(
        col,
        max(
          0'i32,
          scaledScrollAxisExtent(usableHeight, col.effectiveColumnProportion()) -
            safeInnerGap,
        ),
      ),
    )
    let currentY = screen.y + safeOuterGap + virtualY[i] - int32(renderOffset)
    if col.windows.len > 0 and edge[i]:
      instructions.add(
        col.edgeInstructions(
          windows,
          tag.focusedWindow,
          Rect(x: screen.x, y: currentY, w: screen.w, h: screen.h),
        )
      )
      continue

    if col.windows.len == 0:
      continue

    let numWindows = col.windows.len
    let totalInnerGaps = int32(numWindows - 1) * safeInnerGap
    let usableColWidth = max(0'i32, usableWidth - totalInnerGaps)

    if numWindows == 1:
      let winId = col.windows[0]
      let winWidth =
        if col.isFullWidth:
          usableColWidth
        else:
          windows.boundedWindowWidth(
            winId,
            scaledWindowExtent(usableColWidth, windows.windowWidthProportion(winId)),
          )
      let currentX = screen.x + safeOuterGap + ((usableColWidth - winWidth) div 2)
      instructions.add(
        RenderInstruction(
          windowId: winId,
          geom: Rect(x: currentX, y: currentY, w: winWidth, h: colHeight),
        )
      )
      continue

    # Calculate sum of proportions for normalization
    var totalWidthProp: float32 = 0.0
    for winId in col.windows:
      totalWidthProp += windows.windowWidthProportion(winId)
    if totalWidthProp <= 0:
      totalWidthProp = 1.0

    var currentX = screen.x + safeOuterGap

    for winId in col.windows:
      # Horizontal stacking within the row
      let winProp = windows.windowWidthProportion(winId)
      let winWidth = windows.boundedWindowWidth(
        winId, max(0'i32, int32(float32(usableColWidth) * (winProp / totalWidthProp)))
      )

      instructions.add(
        RenderInstruction(
          windowId: winId,
          geom: Rect(x: currentX, y: currentY, w: winWidth, h: colHeight),
        )
      )

      currentX += winWidth + safeInnerGap

  return instructions
