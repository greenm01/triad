## Compiles XKB keymaps with libxkbcommon: the text keymap sent to River, and
## the keysyms each layout can type, which key binding fallbacks need.

import std/sets
import ../types/runtime_values

const XkbKeymapFormatTextV1* = 1'u32

type
  XkbContext {.importc: "struct xkb_context", header: "<xkbcommon/xkbcommon.h>".} = object
  XkbKeymap {.importc: "struct xkb_keymap", header: "<xkbcommon/xkbcommon.h>".} = object

  XkbRuleNames {.
    bycopy, importc: "struct xkb_rule_names", header: "<xkbcommon/xkbcommon.h>"
  .} = object
    rules: cstring
    model: cstring
    layout: cstring
    variant: cstring
    options: cstring

proc xkbContextNew(
  flags: cint
): ptr XkbContext {.importc: "xkb_context_new", dynlib: "libxkbcommon.so.0".}

proc xkbContextUnref(
  context: ptr XkbContext
) {.importc: "xkb_context_unref", dynlib: "libxkbcommon.so.0".}

proc xkbKeymapNewFromNames(
  context: ptr XkbContext, names: ptr XkbRuleNames, flags: cint
): ptr XkbKeymap {.importc: "xkb_keymap_new_from_names", dynlib: "libxkbcommon.so.0".}

proc xkbKeymapGetAsString(
  keymap: ptr XkbKeymap, format: cint
): cstring {.importc: "xkb_keymap_get_as_string", dynlib: "libxkbcommon.so.0".}

proc xkbKeymapUnref(
  keymap: ptr XkbKeymap
) {.importc: "xkb_keymap_unref", dynlib: "libxkbcommon.so.0".}

proc xkbKeymapNumLayouts(
  keymap: ptr XkbKeymap
): uint32 {.importc: "xkb_keymap_num_layouts", dynlib: "libxkbcommon.so.0".}

proc xkbKeymapMinKeycode(
  keymap: ptr XkbKeymap
): uint32 {.importc: "xkb_keymap_min_keycode", dynlib: "libxkbcommon.so.0".}

proc xkbKeymapMaxKeycode(
  keymap: ptr XkbKeymap
): uint32 {.importc: "xkb_keymap_max_keycode", dynlib: "libxkbcommon.so.0".}

proc xkbKeymapNumLayoutsForKey(
  keymap: ptr XkbKeymap, key: uint32
): uint32 {.importc: "xkb_keymap_num_layouts_for_key", dynlib: "libxkbcommon.so.0".}

proc xkbKeymapNumLevelsForKey(
  keymap: ptr XkbKeymap, key, layout: uint32
): uint32 {.importc: "xkb_keymap_num_levels_for_key", dynlib: "libxkbcommon.so.0".}

proc xkbKeymapKeyGetSymsByLevel(
  keymap: ptr XkbKeymap,
  key, layout, level: uint32,
  symsOut: ptr ptr UncheckedArray[uint32],
): cint {.importc: "xkb_keymap_key_get_syms_by_level", dynlib: "libxkbcommon.so.0".}

proc cFree(data: pointer) {.importc: "free", header: "<stdlib.h>".}

proc cstringOrNil(value: string, set: bool): cstring =
  if set:
    cstring(value)
  else:
    nil

template withXkbKeymap(config: InputXkbConfig, keymap, body: untyped) =
  ## Unset names fall back to libxkbcommon's defaults and XKB_DEFAULT_*,
  ## as River's own keymap does.
  let context = xkbContextNew(0)
  if context != nil:
    try:
      var names = XkbRuleNames(
        rules: config.rules.cstringOrNil(config.rulesSet),
        model: config.model.cstringOrNil(config.modelSet),
        layout: config.layout.cstringOrNil(config.layoutSet),
        variant: config.variant.cstringOrNil(config.variantSet),
        options: config.options.cstringOrNil(config.optionsSet),
      )
      let keymap = xkbKeymapNewFromNames(context, addr names, 0)
      if keymap != nil:
        try:
          body
        finally:
          xkbKeymapUnref(keymap)
    finally:
      xkbContextUnref(context)

proc xkbKeymapText*(config: InputXkbConfig): string =
  withXkbKeymap(config, keymap):
    let raw = xkbKeymapGetAsString(keymap, cint(XkbKeymapFormatTextV1))
    if raw != nil:
      try:
        result = $raw
      finally:
        cFree(raw)

proc xkbLayoutKeysyms*(config: InputXkbConfig): seq[HashSet[uint32]] =
  ## The keysyms each layout can type, at any level. A key with fewer
  ## layouts than the keymap wraps, as XKB does by default.
  withXkbKeymap(config, keymap):
    let layouts = xkbKeymapNumLayouts(keymap)
    result = newSeq[HashSet[uint32]](layouts)
    for key in xkbKeymapMinKeycode(keymap) .. xkbKeymapMaxKeycode(keymap):
      let keyLayouts = xkbKeymapNumLayoutsForKey(keymap, key)
      if keyLayouts == 0'u32:
        continue
      for layout in 0'u32 ..< layouts:
        let keyLayout = layout mod keyLayouts
        for level in 0'u32 ..< xkbKeymapNumLevelsForKey(keymap, key, keyLayout):
          var syms: ptr UncheckedArray[uint32]
          let count =
            xkbKeymapKeyGetSymsByLevel(keymap, key, keyLayout, level, addr syms)
          for i in 0 ..< count:
            result[layout].incl(syms[i])
