import std/[algorithm, options]
import entity_manager, id_gen, invariants, iterators, live_restore, queries, snapshot
import ../core/defaults
import ../core/layout_selection_codec
import ../core/native_layout_codec
import ../entities/ops
import ../types/[core, model, shell_snapshot]
from ../types/runtime_values import
  JanetLayoutConfig, JanetLayoutId, LayoutMode, LayoutSelection, NativeLayoutConfig,
  NativeLayoutId, KeyStep

export defaults
export iterators
export queries
export invariants
export snapshot
export live_restore
export ops
export core
export model
export shell_snapshot
export id_gen

type GeometryRect* = typeof(WindowData().floatingGeom)

proc clampProportion*(value: float32, lo = 0.05'f32, hi = 1.0'f32): float32 =
  clamp(value, lo, hi)

proc clampDefaultWindowProportion*(value, fallback: float32): float32 =
  if value == value:
    clampProportion(value)
  else:
    fallback

proc defaultScrollerProportionPresets*(): seq[float32] =
  @[
    DefaultScrollerProportionPresetSmall, DefaultScrollerProportionPresetMedium,
    DefaultScrollerProportionPresetLarge, DefaultScrollerProportionPresetFull,
  ]

proc normalizedProportionPresets*(values: openArray[float32]): seq[float32] =
  for value in values:
    result.add(clampProportion(value))
  result.sort()
  var writeIdx = 0
  for value in result:
    if writeIdx == 0 or abs(value - result[writeIdx - 1]) > 0.0001'f32:
      result[writeIdx] = value
      inc writeIdx
  result.setLen(writeIdx)
  if result.len == 0:
    result = defaultScrollerProportionPresets()

proc scrollerProportionPresets*(model: Model): seq[float32] =
  normalizedProportionPresets(model.scrollerProportionPresets)

proc defaultWindowWidth*(model: Model): float32 =
  if model.defaultWindowWidth > 0:
    clampDefaultWindowProportion(model.defaultWindowWidth, DefaultWindowWidth)
  else:
    DefaultWindowWidth

proc defaultWindowHeight*(model: Model): float32 =
  if model.defaultWindowHeight > 0:
    clampDefaultWindowProportion(model.defaultWindowHeight, DefaultWindowHeight)
  else:
    DefaultWindowHeight

proc defaultMasterCount*(model: Model): int =
  if model.defaultMasterCount > 0:
    max(1, model.defaultMasterCount)
  else:
    DefaultMasterCount

proc defaultMasterRatio*(model: Model): float32 =
  if model.defaultMasterRatio > 0:
    clamp(model.defaultMasterRatio, 0.05'f32, 0.95'f32)
  else:
    DefaultMasterRatio

proc defaultWorkspaceCount*(model: Model): uint32 =
  model.effectiveDefaultWorkspaceCount()

proc defaultColumnWidth*(model: Model): float32 =
  if model.defaultColumnWidth > 0:
    clamp(model.defaultColumnWidth, 0.05'f32, 1.0'f32)
  else:
    DefaultColumnWidth

proc layoutCycle*(model: Model): seq[LayoutMode] =
  if model.layoutCycle.len > 0:
    model.layoutCycle
  else:
    @[
      LayoutMode.Scroller, LayoutMode.MasterStack, LayoutMode.Grid, LayoutMode.Monocle,
      LayoutMode.VerticalScroller,
    ]

proc defaultLayoutSelectionCycle(): seq[LayoutSelection] =
  @[
    builtinSelection(LayoutMode.Scroller),
    customSelection(janetLayoutId("tile"), LayoutMode.Scroller),
    customSelection(janetLayoutId("grid"), LayoutMode.Scroller),
    customSelection(janetLayoutId("monocle"), LayoutMode.Scroller),
    builtinSelection(LayoutMode.VerticalScroller),
  ]

proc layoutSelectionCycle*(model: Model): seq[LayoutSelection] =
  if model.layoutCycleSelections.len > 0:
    result = model.layoutCycleSelections
  else:
    result = defaultLayoutSelectionCycle()

proc customLayoutConfig*(model: Model, id: JanetLayoutId): Option[JanetLayoutConfig] =
  model.customLayouts.findCustomLayout(id)

proc nativeLayoutConfig*(model: Model, id: NativeLayoutId): Option[NativeLayoutConfig] =
  parseNativeLayoutId(id.nativeLayoutIdString())

proc setHotkeyOverlayOpen*(model: var Model, open: bool): bool =
  if model.hotkeyOverlayOpen == open:
    return false
  model.hotkeyOverlayOpen = open
  if open:
    model.hotkeyOverlayShownOnce = true
  true

proc advanceKeySequence*(model: var Model, step: KeyStep): bool =
  ## Records one more chord of a key sequence.
  model.keySequence.add(step)
  true

proc cancelKeySequence*(model: var Model): bool =
  if model.keySequence.len == 0:
    return false
  model.keySequence = @[]
  true

proc setExitSessionConfirmOpen*(model: var Model, open: bool): bool =
  if model.exitSessionConfirmOpen == open:
    return false
  model.exitSessionConfirmOpen = open
  if open:
    discard model.cancelKeySequence()
  true

proc showConfigError*(model: var Model, title: string, issues: seq[string]): bool =
  ## Opens the config-error banner. It stays until the next good config load
  ## or `dismiss-config-error`.
  if model.configErrorOpen and model.configErrorTitle == title and
      model.configErrorIssues == issues:
    return false
  model.configErrorOpen = true
  model.configErrorTitle = title
  model.configErrorIssues = issues
  true

proc clearConfigError*(model: var Model): bool =
  if not model.configErrorOpen:
    return false
  model.configErrorOpen = false
  model.configErrorTitle = ""
  model.configErrorIssues = @[]
  true

proc shouldShowHotkeyOverlayAtStartup*(model: Model): bool =
  not model.hotkeyOverlay.skipAtStartup and not model.hotkeyOverlayShownOnce

proc safeLayoutMode*(stored: int, fallback = LayoutMode.Scroller): LayoutMode =
  if stored >= ord(low(LayoutMode)) + 1 and stored <= ord(high(LayoutMode)) + 1:
    LayoutMode(stored - 1)
  else:
    fallback

proc effectiveFloatingMinWidth*(model: Model): int32 =
  if model.floatingMinWidth > 0: model.floatingMinWidth else: DefaultFloatingMinWidth

proc effectiveFloatingMinHeight*(model: Model): int32 =
  if model.floatingMinHeight > 0: model.floatingMinHeight else: DefaultFloatingMinHeight

proc effectiveScratchpadWidthRatio*(model: Model): float32 =
  if model.scratchpadWidthRatio > 0:
    clamp(model.scratchpadWidthRatio, 0.1'f32, 1.0'f32)
  else:
    DefaultScratchpadWidthRatio

proc effectiveScratchpadHeightRatio*(model: Model): float32 =
  if model.scratchpadHeightRatio > 0:
    clamp(model.scratchpadHeightRatio, 0.1'f32, 1.0'f32)
  else:
    DefaultScratchpadHeightRatio

proc defaultFloatingGeom*(model: Model): GeometryRect =
  let screenW = max(0'i32, model.screenWidth)
  let screenH = max(0'i32, model.screenHeight)
  let xRatio =
    if model.floatingXRatio > 0: model.floatingXRatio else: DefaultFloatingXRatio
  let yRatio =
    if model.floatingYRatio > 0: model.floatingYRatio else: DefaultFloatingYRatio
  let widthRatio =
    if model.floatingWidthRatio > 0:
      model.floatingWidthRatio
    else:
      DefaultFloatingWidthRatio
  let heightRatio =
    if model.floatingHeightRatio > 0:
      model.floatingHeightRatio
    else:
      DefaultFloatingHeightRatio
  GeometryRect(
    x: int32(float32(screenW) * clamp(xRatio, 0.0'f32, 1.0'f32)),
    y: int32(float32(screenH) * clamp(yRatio, 0.0'f32, 1.0'f32)),
    w: max(
      model.effectiveFloatingMinWidth(),
      int32(float32(screenW) * clampProportion(widthRatio)),
    ),
    h: max(
      model.effectiveFloatingMinHeight(),
      int32(float32(screenH) * clampProportion(heightRatio)),
    ),
  )

proc tagRuleForSlot*(
    model: Model, slot: uint32
): tuple[found: bool, rule: TagRuleData] =
  for rule in model.tagRules:
    if rule.slot == slot:
      return (true, rule)
  (false, TagRuleData())

proc window*(model: Model, winId: WindowId): Option[WindowData] =
  model.windowData(winId)

proc tag*(model: Model, tagId: TagId): Option[TagData] =
  model.tagData(tagId)

proc column*(model: Model, columnId: ColumnId): Option[ColumnData] =
  model.columnData(columnId)

proc output*(model: Model, outputId: OutputId): Option[OutputData] =
  model.outputData(outputId)

proc hasWindow*(model: Model, winId: WindowId): bool =
  model.window(winId).isSome

proc hasTag*(model: Model, tagId: TagId): bool =
  model.tag(tagId).isSome

proc hasColumn*(model: Model, columnId: ColumnId): bool =
  model.column(columnId).isSome

proc hasOutput*(model: Model, outputId: OutputId): bool =
  model.output(outputId).isSome

proc windowsCount*(model: Model): int =
  model.windows.len

proc tagsCount*(model: Model): int =
  model.tags.len

proc columnsCount*(model: Model): int =
  model.columns.len

proc outputsCount*(model: Model): int =
  model.outputs.len

proc groupsCount*(model: Model): int =
  model.groups.len
