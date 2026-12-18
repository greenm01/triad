import std/[tables, unittest]
import ../src/layouts/[grid_math, scroller]
import ../src/types/projection_values

suite "Layout Algorithm Math":
  setup:
    let screen = Rect(x: 0, y: 0, w: 1000, h: 1000)
    let outerGap = 10.int32
    let innerGap = 20.int32

  test "layoutScroller calculates correct pixel boundaries":
    var tag =
      ProjectedTag(tagId: 1, layoutMode: LayoutMode.Scroller, focusedWindow: 101)
    # usableWidth = 1000 - 2*10 = 980
    # colWidth = 980 * 0.5 = 490
    tag.columns.add(ProjectedColumn(windows: @[101], widthProportion: 0.5))
    tag.columns.add(ProjectedColumn(windows: @[102], widthProportion: 0.5))

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, heightProportion: 1.0)
    windows[102] = ProjectedWindow(id: 102, heightProportion: 1.0)

    let instructions =
      layoutScroller(tag, windows, screen, outerGap, innerGap, false, false, "never")

    check instructions.len == 2

    # First window: x=10, w = 490 - 20 = 470
    check instructions[0].windowId == 101
    check instructions[0].geom.x == 10
    check instructions[0].geom.w == 470

    # Second window: x = 10 + 490 = 500, w = 470
    check instructions[1].windowId == 102
    check instructions[1].geom.x == 500
    check instructions[1].geom.w == 470

  test "layoutScroller respects single window height proportion":
    var tag =
      ProjectedTag(tagId: 1, layoutMode: LayoutMode.Scroller, focusedWindow: 101)
    tag.columns.add(ProjectedColumn(windows: @[101], widthProportion: 1.0))

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, heightProportion: 0.5)

    let instructions =
      layoutScroller(tag, windows, screen, outerGap, innerGap, false, false, "never")

    check instructions.len == 1
    check instructions[0].windowId == 101
    check instructions[0].geom.y == 255
    check instructions[0].geom.h == 490

  test "layoutScroller clamps single window height to viewport":
    var tag =
      ProjectedTag(tagId: 1, layoutMode: LayoutMode.Scroller, focusedWindow: 101)
    tag.columns.add(ProjectedColumn(windows: @[101], widthProportion: 1.0))

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, heightProportion: 5.0)

    let instructions =
      layoutScroller(tag, windows, screen, outerGap, innerGap, false, false, "never")

    check instructions.len == 1
    check instructions[0].windowId == 101
    check instructions[0].geom.y == 10
    check instructions[0].geom.h == 980

  test "layoutScroller lets scroll-axis column width exceed viewport":
    var tag =
      ProjectedTag(tagId: 1, layoutMode: LayoutMode.Scroller, focusedWindow: 101)
    tag.columns.add(ProjectedColumn(windows: @[101], widthProportion: 5.0))

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, heightProportion: 1.0)

    let instructions =
      layoutScroller(tag, windows, screen, outerGap, innerGap, false, false, "never")

    check instructions.len == 1
    check instructions[0].windowId == 101
    check instructions[0].geom.x == 10
    check instructions[0].geom.w == 4880

  test "layoutScroller clamps scroll-axis column width to window max-width":
    var tag =
      ProjectedTag(tagId: 1, layoutMode: LayoutMode.Scroller, focusedWindow: 101)
    tag.columns.add(ProjectedColumn(windows: @[101], widthProportion: 5.0))

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, heightProportion: 1.0, maxWidth: 600)

    let instructions =
      layoutScroller(tag, windows, screen, outerGap, innerGap, false, false, "never")

    check instructions.len == 1
    check instructions[0].windowId == 101
    check instructions[0].geom.x == 10
    check instructions[0].geom.w == 600

  test "layoutScroller clamps window height to max-height":
    var tag =
      ProjectedTag(tagId: 1, layoutMode: LayoutMode.Scroller, focusedWindow: 101)
    tag.columns.add(ProjectedColumn(windows: @[101], widthProportion: 1.0))

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, heightProportion: 1.0, maxHeight: 400)

    let instructions =
      layoutScroller(tag, windows, screen, outerGap, innerGap, false, false, "never")

    check instructions.len == 1
    check instructions[0].windowId == 101
    check instructions[0].geom.y == 300
    check instructions[0].geom.h == 400

  test "layoutScroller full-width single window ignores resized height":
    var tag =
      ProjectedTag(tagId: 1, layoutMode: LayoutMode.Scroller, focusedWindow: 101)
    tag.columns.add(
      ProjectedColumn(windows: @[101], widthProportion: 0.5, isFullWidth: true)
    )

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, heightProportion: 0.5)

    let instructions =
      layoutScroller(tag, windows, screen, outerGap, innerGap, false, false, "never")

    check instructions.len == 1
    check instructions[0].windowId == 101
    check instructions[0].geom.y == 10
    check instructions[0].geom.h == 980

  test "layoutVerticalScroller respects single window width proportion":
    var tag = ProjectedTag(
      tagId: 1, layoutMode: LayoutMode.VerticalScroller, focusedWindow: 101
    )
    tag.columns.add(ProjectedColumn(windows: @[101], widthProportion: 1.0))

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, widthProportion: 0.5)

    let instructions = layoutVerticalScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "never"
    )

    check instructions.len == 1
    check instructions[0].windowId == 101
    check instructions[0].geom.x == 255
    check instructions[0].geom.w == 490

  test "layoutVerticalScroller clamps single window width to viewport":
    var tag = ProjectedTag(
      tagId: 1, layoutMode: LayoutMode.VerticalScroller, focusedWindow: 101
    )
    tag.columns.add(ProjectedColumn(windows: @[101], widthProportion: 1.0))

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, widthProportion: 5.0)

    let instructions = layoutVerticalScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "never"
    )

    check instructions.len == 1
    check instructions[0].windowId == 101
    check instructions[0].geom.x == 10
    check instructions[0].geom.w == 980

  test "layoutVerticalScroller lets scroll-axis row height exceed viewport":
    var tag = ProjectedTag(
      tagId: 1, layoutMode: LayoutMode.VerticalScroller, focusedWindow: 101
    )
    tag.columns.add(ProjectedColumn(windows: @[101], widthProportion: 5.0))

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, widthProportion: 1.0)

    let instructions = layoutVerticalScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "never"
    )

    check instructions.len == 1
    check instructions[0].windowId == 101
    check instructions[0].geom.y == 10
    check instructions[0].geom.h == 4880

  test "layoutVerticalScroller clamps window width to max-width":
    var tag = ProjectedTag(
      tagId: 1, layoutMode: LayoutMode.VerticalScroller, focusedWindow: 101
    )
    tag.columns.add(ProjectedColumn(windows: @[101], widthProportion: 1.0))

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, widthProportion: 1.0, maxWidth: 400)

    let instructions = layoutVerticalScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "never"
    )

    check instructions.len == 1
    check instructions[0].windowId == 101
    check instructions[0].geom.x == 300
    check instructions[0].geom.w == 400

  test "layoutVerticalScroller clamps scroll-axis row height to window max-height":
    var tag = ProjectedTag(
      tagId: 1, layoutMode: LayoutMode.VerticalScroller, focusedWindow: 101
    )
    tag.columns.add(ProjectedColumn(windows: @[101], widthProportion: 5.0))

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, widthProportion: 1.0, maxHeight: 600)

    let instructions = layoutVerticalScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "never"
    )

    check instructions.len == 1
    check instructions[0].windowId == 101
    check instructions[0].geom.y == 10
    check instructions[0].geom.h == 600

  test "layoutVerticalScroller full-width single window ignores resized width":
    var tag = ProjectedTag(
      tagId: 1, layoutMode: LayoutMode.VerticalScroller, focusedWindow: 101
    )
    tag.columns.add(
      ProjectedColumn(windows: @[101], widthProportion: 0.5, isFullWidth: true)
    )

    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    windows[101] = ProjectedWindow(id: 101, widthProportion: 0.5)

    let instructions = layoutVerticalScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "never"
    )

    check instructions.len == 1
    check instructions[0].windowId == 101
    check instructions[0].geom.x == 10
    check instructions[0].geom.w == 980

  test "fit-group slides one panel at a time and centers the group":
    var tag =
      ProjectedTag(tagId: 1, layoutMode: LayoutMode.Scroller, focusedWindow: 102)
    for id in 101'u32 .. 105'u32:
      tag.columns.add(ProjectedColumn(windows: @[id], widthProportion: 0.5))
    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    for id in 101'u32 .. 105'u32:
      windows[id] = ProjectedWindow(id: id, heightProportion: 1.0)

    discard layoutScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "on-overflow", "fit-group"
    )
    check tag.targetViewportXOffset == 0.0'f32

    tag.focusedWindow = 103
    discard layoutScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "on-overflow", "fit-group"
    )
    check tag.targetViewportXOffset == 480.0'f32

    tag.focusedWindow = 104
    discard layoutScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "on-overflow", "fit-group"
    )
    check tag.targetViewportXOffset == 970.0'f32

    tag.focusedWindow = 105
    discard layoutScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "on-overflow", "fit-group"
    )
    check tag.targetViewportXOffset == 1460.0'f32

    tag.focusedWindow = 103
    discard layoutScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "on-overflow", "fit-group"
    )
    check tag.targetViewportXOffset == 970.0'f32

  test "fit-group fits three third-width panels and slides by one":
    var tag =
      ProjectedTag(tagId: 1, layoutMode: LayoutMode.Scroller, focusedWindow: 103)
    for id in 101'u32 .. 104'u32:
      tag.columns.add(ProjectedColumn(windows: @[id], widthProportion: 0.33))
    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    for id in 101'u32 .. 104'u32:
      windows[id] = ProjectedWindow(id: id, heightProportion: 1.0)

    discard layoutScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "always", "fit-group"
    )
    check tag.targetViewportXOffset == -15.0'f32

    tag.focusedWindow = 104
    discard layoutScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "always", "fit-group"
    )
    check tag.targetViewportXOffset == 308.0'f32

  test "fit-group regrows the group when a panel in it closes":
    var tag =
      ProjectedTag(tagId: 1, layoutMode: LayoutMode.Scroller, focusedWindow: 104)
    for id in 101'u32 .. 104'u32:
      tag.columns.add(ProjectedColumn(windows: @[id], widthProportion: 0.33))
    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    for id in 101'u32 .. 104'u32:
      windows[id] = ProjectedWindow(id: id, heightProportion: 1.0)

    discard layoutScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "always", "fit-group"
    )
    check tag.targetViewportXOffset == 308.0'f32

    # 104 closes. 102 and 103 are still whole, and 101 now fits beside them.
    tag.columns.setLen(3)
    tag.focusedWindow = 103
    discard layoutScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "always", "fit-group"
    )
    check tag.targetViewportXOffset == -15.0'f32

  test "vertical scroller fit-group slides whole rows and centers them":
    var tag = ProjectedTag(
      tagId: 1, layoutMode: LayoutMode.VerticalScroller, focusedWindow: 102
    )
    for id in 101'u32 .. 104'u32:
      tag.columns.add(ProjectedColumn(windows: @[id], widthProportion: 0.5))
    var windows = initTable[ProjectionWindowId, ProjectedWindow]()
    for id in 101'u32 .. 104'u32:
      windows[id] = ProjectedWindow(id: id, widthProportion: 1.0)

    discard layoutVerticalScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "always", "fit-group"
    )
    let firstOffset = tag.targetViewportYOffset
    check firstOffset == 0.0'f32

    tag.focusedWindow = 103
    discard layoutVerticalScroller(
      tag, windows, screen, outerGap, innerGap, false, false, "always", "fit-group"
    )
    check tag.targetViewportYOffset == 510.0'f32

  test "overview grid navigation follows row-major cells":
    check gridDimensions(5) == (cols: 3, rows: 2)
    check gridIndexByDelta(0, 5, 1, 0) == 1
    check gridIndexByDelta(1, 5, -1, 0) == 0
    check gridIndexByDelta(1, 5, 0, 1) == 4
    check gridIndexByDelta(4, 5, 0, -1) == 1
    check gridIndexByDelta(2, 5, 0, 1) == 4
    check gridIndexByDelta(4, 5, 1, 0) == -1
    check gridDimensions(8) == (cols: 3, rows: 3)
    check gridIndexByDelta(3, 8, 0, 1) == 6
    check gridIndexByDelta(6, 8, 0, -1) == 3
