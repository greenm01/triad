import std/[options, sets, strutils]
import ../config/keysyms
import ../core/layout_mode_codec
import ../core/layout_selection_codec
import ../core/native_layout_codec
import ../state/engine
import ../types/[ipc_commands, model, runtime_values]

proc tagLayoutBindingId*(tag: TagData): string =
  let customId = tag.customLayoutId.layoutIdString()
  if customId.len > 0:
    return customId

  let nativeId = tag.nativeLayoutId.nativeLayoutIdString()
  if nativeId.len > 0:
    return nativeId

  layoutModeId(tag.layoutMode)

proc activeLayoutBindingId*(model: Model): string =
  let tag = model.tagData(model.activeTag)
  if tag.isSome:
    tag.get().tagLayoutBindingId()
  else:
    ""

proc resolvedKeySym*(binding: KeyBindingConfig): uint32 =
  if binding.keySym != 0'u32:
    binding.keySym
  else:
    keySymForBinding(binding.key, binding.modifiers)

proc layoutFallbackBinding*(
    binding: KeyBindingConfig, layoutKeysyms: openArray[HashSet[uint32]]
): Option[KeyBindingConfig] =
  ## River matches a binding against the active keyboard layout, so Super+q
  ## never fires while a Russian layout is active. When some layout can't type
  ## the binding's key, this is a copy pinned to the first layout that can.
  ## Registered after every unpinned binding, it fires only when they miss.
  if binding.hasLayoutOverride:
    return none(KeyBindingConfig)
  let sym = binding.resolvedKeySym()
  if sym == 0'u32:
    return none(KeyBindingConfig)
  var first = -1
  var missing = false
  for i, syms in layoutKeysyms:
    if sym in syms:
      if first < 0:
        first = i
    else:
      missing = true
  if first < 0 or not missing:
    return none(KeyBindingConfig)
  var pinned = binding
  pinned.hasLayoutOverride = true
  pinned.layoutOverride = uint32(first)
  some(pinned)

proc resolvedKeySym*(step: KeyStep): uint32 =
  if step.keySym != 0'u32:
    step.keySym
  else:
    keySymForBinding(step.key, step.modifiers)

proc sameKeyStep*(a, b: KeyStep): bool =
  ## Same chord: same modifiers and keysym, or the same key name when a
  ## keysym is unknown.
  if a.modifiers != b.modifiers:
    return false
  let aSym = a.resolvedKeySym()
  let bSym = b.resolvedKeySym()
  if aSym != 0'u32 and bSym != 0'u32:
    aSym == bSym
  else:
    a.key.toLowerAscii() == b.key.toLowerAscii()

proc lastStep*(binding: KeyBindingConfig): KeyStep =
  KeyStep(key: binding.key, keySym: binding.keySym, modifiers: binding.modifiers)

proc keySteps*(binding: KeyBindingConfig): seq[KeyStep] =
  ## Every chord of the binding, prefix first.
  binding.prefix & binding.lastStep()

proc samePhysicalKeySlot*(a, b: KeyBindingConfig): bool =
  ## Same chords in the same order.
  if a.prefix.len != b.prefix.len:
    return false
  for i in 0 ..< a.prefix.len:
    if not a.prefix[i].sameKeyStep(b.prefix[i]):
      return false
  a.lastStep().sameKeyStep(b.lastStep())

proc keySlotsCompete*(a, b: KeyBindingConfig): bool =
  ## True when one binding's chords open the other's, so both want the same
  ## keypress: equal bindings, or a bind and a sequence it starts.
  let aSteps = a.keySteps()
  let bSteps = b.keySteps()
  for i in 0 ..< min(aSteps.len, bSteps.len):
    if not aSteps[i].sameKeyStep(bSteps[i]):
      return false
  true

type PlannedKeyBinding* = object
  ## One River binding to register. `binding` holds the chord to listen
  ## for; when `advance` is set, pressing it continues a key sequence
  ## instead of running `binding.command`.
  binding*: KeyBindingConfig
  advance*: Option[KeyStep]

proc stepBinding(binding: KeyBindingConfig, step: KeyStep): KeyBindingConfig =
  result = binding
  result.key = step.key
  result.keySym = step.resolvedKeySym()
  result.modifiers = step.modifiers
  result.prefix = @[]
  result.onRelease = false
  result.command = ""
  result.commandId = none(CommandId)

proc plansStep(plan: seq[PlannedKeyBinding], step: KeyStep): bool =
  for entry in plan:
    if entry.binding.lastStep().sameKeyStep(step):
      return true
  false

proc startsWith(steps, pending: seq[KeyStep]): bool =
  if steps.len <= pending.len:
    return false
  for i in 0 ..< pending.len:
    if not steps[i].sameKeyStep(pending[i]):
      return false
  true

proc keyBindingPlan*(
    bindings: seq[KeyBindingConfig], pending: seq[KeyStep]
): seq[PlannedKeyBinding] =
  ## The key bindings to register, given the chords of a key sequence
  ## pressed so far. With nothing pressed: plain binds, plus the first chord
  ## of each sequence once. Mid-sequence: only the chords that continue it,
  ## each also accepted with the earlier chords' modifiers still held,
  ## unless that chord is bound explicitly. Every other key is unbound, so
  ## River eats it and the sequence is cancelled.
  if pending.len == 0:
    for binding in bindings:
      if binding.prefix.len == 0:
        result.add(PlannedKeyBinding(binding: binding))
      elif not result.plansStep(binding.prefix[0]):
        result.add(
          PlannedKeyBinding(
            binding: binding.stepBinding(binding.prefix[0]),
            advance: some(binding.prefix[0]),
          )
        )
    return

  for binding in bindings:
    let steps = binding.keySteps()
    if not steps.startsWith(pending):
      continue
    let next = steps[pending.len]
    if result.plansStep(next):
      continue
    if pending.len == binding.prefix.len:
      result.add(PlannedKeyBinding(binding: binding))
    else:
      result.add(
        PlannedKeyBinding(binding: binding.stepBinding(next), advance: some(next))
      )

  # Advance keeps the chord as written, so later chords still match.
  var held = 0'u32
  for step in pending:
    held = held or step.modifiers
  let explicit = result
  for entry in explicit:
    let step = entry.binding.lastStep()
    let modifiers = step.modifiers or held
    if modifiers == step.modifiers:
      continue
    let heldStep = KeyStep(
      key: step.key, keySym: keySymForBinding(step.key, modifiers), modifiers: modifiers
    )
    if result.plansStep(heldStep):
      continue
    var variant = entry
    variant.binding.key = heldStep.key
    variant.binding.keySym = heldStep.keySym
    variant.binding.modifiers = heldStep.modifiers
    result.add(variant)

proc bindingModeActiveInCurrentProfile*(model: Model, mode: BindingMode): bool =
  case mode
  of BindingMode.BindAlways:
    true
  of BindingMode.BindNormal:
    not model.overviewActive and not model.recentWindowsActive
  of BindingMode.BindOverview:
    model.overviewActive
  of BindingMode.BindRecent:
    model.recentWindowsActive

proc bindingModesOverlapInCurrentProfile(model: Model, a, b: BindingMode): bool =
  model.bindingModeActiveInCurrentProfile(a) and
    model.bindingModeActiveInCurrentProfile(b)

proc bindingMatchesActiveLayout*(model: Model, binding: KeyBindingConfig): bool =
  binding.layoutScope.len == 0 or binding.layoutScope == model.activeLayoutBindingId()

proc resolvedKeyBindings*(model: Model): seq[KeyBindingConfig] =
  let activeLayoutId = model.activeLayoutBindingId()

  for binding in model.keyBindings:
    if binding.layoutScope.len == 0:
      result.add(binding)

  if activeLayoutId.len == 0:
    return

  for binding in model.keyBindings:
    if binding.layoutScope != activeLayoutId:
      continue
    if not model.bindingModeActiveInCurrentProfile(binding.mode):
      result.add(binding)
      continue
    var i = 0
    while i < result.len:
      if result[i].keySlotsCompete(binding) and
          model.bindingModesOverlapInCurrentProfile(result[i].mode, binding.mode):
        result.delete(i)
      else:
        inc i
    result.add(binding)
