import std/[options, sequtils, strutils]
import ../config/keysyms
import ../state/engine
import ../types/runtime_values
import ../ipc/command_registry
import binding_profiles

type ImportantHotkey = object
  command: string
  label: string

const ImportantHotkeys = [
  ImportantHotkey(command: "exit-session", label: "Exit Triad"),
  ImportantHotkey(command: "toggle-hotkey-overlay", label: "Show Important Hotkeys"),
  ImportantHotkey(command: "close-window", label: "Close Focused Window"),
  ImportantHotkey(command: "focus-left", label: "Focus Left"),
  ImportantHotkey(command: "focus-right", label: "Focus Right"),
  ImportantHotkey(command: "focus-up", label: "Focus Up"),
  ImportantHotkey(command: "focus-down", label: "Focus Down"),
  ImportantHotkey(command: "move-window-left", label: "Move Window Left"),
  ImportantHotkey(command: "move-window-right", label: "Move Window Right"),
  ImportantHotkey(command: "move-window-up", label: "Move Window Up"),
  ImportantHotkey(command: "move-window-down", label: "Move Window Down"),
  ImportantHotkey(command: "switch-layout", label: "Switch Layout"),
  ImportantHotkey(command: "maximize-column", label: "Maximize Column"),
  ImportantHotkey(
    command: "maximize-window-to-edges", label: "Maximize Window to Edges"
  ),
  ImportantHotkey(command: "fullscreen-window", label: "Fullscreen Window"),
  ImportantHotkey(command: "toggle-floating", label: "Toggle Floating"),
  ImportantHotkey(command: "toggle-overview", label: "Toggle Overview"),
  ImportantHotkey(command: "toggle-scratchpad", label: "Toggle Scratchpad"),
  ImportantHotkey(command: "screenshot", label: "Take a Screenshot"),
]

proc modifierNames(modifiers: uint32): seq[string] =
  if (modifiers and 64'u32) != 0:
    result.add("Super")
  if (modifiers and 4'u32) != 0:
    result.add("Ctrl")
  if (modifiers and 1'u32) != 0:
    result.add("Shift")
  if (modifiers and 8'u32) != 0:
    result.add("Alt")
  if (modifiers and 32'u32) != 0:
    result.add("Mod3")
  if (modifiers and 128'u32) != 0:
    result.add("Mod5")

proc prettyKeyName(key: string): string =
  case key
  of "Slash":
    "/"
  of "Question":
    "?"
  of "Return":
    "Enter"
  of "Print":
    "PrtSc"
  else:
    if key.len == 1:
      key.toUpperAscii()
    else:
      key

proc prettyStep(step: KeyStep): string =
  let parts = step.modifiers.modifierNames()
  if parts.len == 0:
    step.key.prettyKeyName()
  else:
    parts.join(" + ") & " + " & step.key.prettyKeyName()

proc prettySteps*(steps: seq[KeyStep]): string =
  ## "Super + S, W" for a key sequence.
  steps.mapIt(it.prettyStep()).join(", ")

proc prettyBinding(binding: KeyBindingConfig): string =
  binding.keySteps().prettySteps()

proc commandBase(command: string): string =
  let parts = command.strip().splitWhitespace()
  if parts.len == 0:
    ""
  else:
    parts[0]

proc defaultCommandLabel(binding: KeyBindingConfig): string =
  let id = binding.resolvedCommandId()
  if id.isNone:
    return binding.command.commandBase().replace("-", " ").capitalizeAscii()
  case id.unsafeGet()
  of CommandId.ShowHotkeyOverlay, CommandId.ToggleHotkeyOverlay:
    "Show Important Hotkeys"
  of CommandId.HideHotkeyOverlay:
    "Hide Important Hotkeys"
  of CommandId.SpawnTerminal:
    "Open Terminal"
  of CommandId.Spawn:
    let parts = binding.command.strip().splitWhitespace()
    if parts.len >= 2:
      "Spawn " & parts[1]
    else:
      "Spawn Command"
  else:
    commandName(id.unsafeGet()).replace("-", " ").capitalizeAscii()

proc bindingsForCommand(
    model: Model, bindings: seq[KeyBindingConfig], command: string
): seq[int] =
  ## Indexes of the active, visible binds for command, in config order.
  let target = resolveCommandId(command)
  if target.isNone:
    return
  for idx, binding in bindings:
    if binding.hotkeyOverlayTitleKind == HotkeyOverlayTitleKind.HotkeyTitleHidden or
        not model.bindingModeActiveInCurrentProfile(binding.mode):
      continue
    let id = binding.resolvedCommandId()
    if id.isSome and id.unsafeGet() == target.unsafeGet():
      result.add(idx)

proc mirrorsShownBind(
    binding: KeyBindingConfig, bindings: seq[KeyBindingConfig], shown: seq[int]
): bool =
  ## True for an arrow bind whose h/j/k/l twin the row already shows.
  for idx in shown:
    let other = bindings[idx]
    if other.modifiers == binding.modifiers and other.prefix == binding.prefix and
        cmpIgnoreCase(other.key.mirroredArrowKey(), binding.key) == 0:
      return true
  false

proc rowForBinding(binding: KeyBindingConfig): HotkeyOverlayRow =
  let label =
    if binding.hotkeyOverlayTitleKind == HotkeyOverlayTitleKind.HotkeyTitleCustom:
      binding.hotkeyOverlayTitle
    else:
      binding.defaultCommandLabel()
  HotkeyOverlayRow(key: binding.prettyBinding(), label: label)

proc importantRow(
    bindings: seq[KeyBindingConfig], matches: seq[int], label: string
): HotkeyOverlayRow =
  ## Every key bound to one command, joined; a custom title wins the label.
  var
    shown: seq[int]
    keys: seq[string]
    titled = false
  result.label = label
  for idx in matches:
    let binding = bindings[idx]
    if binding.mirrorsShownBind(bindings, shown):
      continue
    shown.add(idx)
    let key = binding.prettyBinding()
    if key notin keys:
      keys.add(key)
    if not titled and
        binding.hotkeyOverlayTitleKind == HotkeyOverlayTitleKind.HotkeyTitleCustom:
      result.label = binding.hotkeyOverlayTitle
      titled = true
  result.key = keys.join(" or ")

proc rowExists(rows: seq[HotkeyOverlayRow], row: HotkeyOverlayRow): bool =
  rows.anyIt(it.key == row.key and it.label == row.label)

proc addRow(rows: var seq[HotkeyOverlayRow], row: HotkeyOverlayRow) =
  if row.key.len > 0 and row.label.len > 0 and not rows.rowExists(row):
    rows.add(row)

proc hotkeyOverlayRows*(model: Model): seq[HotkeyOverlayRow] =
  let bindings = model.resolvedKeyBindings()

  var covered: seq[int]
  for item in ImportantHotkeys:
    let matches = model.bindingsForCommand(bindings, item.command)
    if matches.len > 0:
      result.addRow(bindings.importantRow(matches, item.label))
      covered.add(matches)
    elif not model.hotkeyOverlay.hideNotBound:
      result.addRow(HotkeyOverlayRow(key: "(not bound)", label: item.label))

  for idx, binding in bindings:
    if idx notin covered and
        binding.hotkeyOverlayTitleKind == HotkeyOverlayTitleKind.HotkeyTitleCustom:
      result.addRow(binding.rowForBinding())

  for binding in bindings:
    let id = binding.resolvedCommandId()
    if id.isSome and id.unsafeGet() in {CommandId.Spawn, CommandId.SpawnTerminal} and
        (binding.modifiers and 64'u32) != 0:
      result.addRow(binding.rowForBinding())

proc keySequenceHintRows*(model: Model): seq[HotkeyOverlayRow] =
  ## The chords that continue the pending key sequence, one row each.
  let pending = model.keySequence
  if pending.len == 0:
    return
  var seen: seq[KeyStep]
  for binding in model.resolvedKeyBindings():
    let steps = binding.keySteps()
    if steps.len <= pending.len or
        not model.bindingModeActiveInCurrentProfile(binding.mode):
      continue
    var matches = true
    for i in 0 ..< pending.len:
      if not steps[i].sameKeyStep(pending[i]):
        matches = false
        break
    if not matches:
      continue
    let next = steps[pending.len]
    if seen.anyIt(it.sameKeyStep(next)):
      continue
    seen.add(next)
    let label =
      if steps.len > pending.len + 1:
        "more…"
      elif binding.hotkeyOverlayTitleKind == HotkeyOverlayTitleKind.HotkeyTitleCustom:
        binding.hotkeyOverlayTitle
      else:
        binding.defaultCommandLabel()
    result.add(HotkeyOverlayRow(key: next.prettyStep(), label: label))

proc keySequenceHintTitle*(model: Model): string =
  model.keySequence.prettySteps() & " …"
