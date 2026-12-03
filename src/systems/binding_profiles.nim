import std/[options, sets, strutils]
import ../config/keysyms
import ../core/layout_mode_codec
import ../core/layout_selection_codec
import ../core/native_layout_codec
import ../state/engine
import ../types/[model, runtime_values]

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

proc samePhysicalKeySlot*(a, b: KeyBindingConfig): bool =
  if a.modifiers != b.modifiers:
    return false

  let aSym = a.resolvedKeySym()
  let bSym = b.resolvedKeySym()
  if aSym != 0'u32 and bSym != 0'u32:
    aSym == bSym
  else:
    a.key.toLowerAscii() == b.key.toLowerAscii()

proc bindingModeActiveInCurrentProfile(model: Model, mode: BindingMode): bool =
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
      if result[i].samePhysicalKeySlot(binding) and
          model.bindingModesOverlapInCurrentProfile(result[i].mode, binding.mode):
        result.delete(i)
      else:
        inc i
    result.add(binding)
