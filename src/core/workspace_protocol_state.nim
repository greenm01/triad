## Pure projection of shell workspace state onto river-workspace-v1, the diff
## that brings River from the last-sent projection to a new one, and the
## translation of River's workspace requests into model actions.

import std/[options, tables]
import ../types/[runtime_messages, shell_snapshot, workspace_protocol]

export workspace_protocol

proc group(
    projection: WorkspaceProtocolProjection, riverOutputId: uint32
): Option[WorkspaceProtocolGroup] =
  for group in projection.groups:
    if group.riverOutputId == riverOutputId:
      return some(group)
  none(WorkspaceProtocolGroup)

proc workspace*(
    projection: WorkspaceProtocolProjection, slot: uint32
): Option[WorkspaceProtocolWorkspace] =
  for workspace in projection.workspaces:
    if workspace.slot == slot:
      return some(workspace)
  none(WorkspaceProtocolWorkspace)

proc fallbackGroup(
    snapshot: ShellSnapshot, groupsByName: Table[string, uint32], firstGroup: uint32
): uint32 =
  for workspace in snapshot.workspaces:
    if workspace.isActive and groupsByName.hasKey(workspace.outputName):
      return groupsByName[workspace.outputName]
  for output in snapshot.outputs:
    if output.isPrimary and groupsByName.hasKey(output.name):
      return groupsByName[output.name]
  firstGroup

proc shown(workspace: ShellWorkspace): bool =
  workspace.isConfigured or workspace.explicitlyCreated or workspace.occupied or
    workspace.isActive or workspace.isOutputVisible

proc capabilities(workspace: ShellWorkspace): uint32 =
  result = workspaceCapActivate
  if workspace.runtimeId != 0:
    result = result or workspaceCapAssign or workspaceCapDeactivate
    if workspace.canRemove:
      result = result or workspaceCapRemove

proc workspaceProtocolProjection*(
    snapshot: ShellSnapshot, liveRiverOutputs: openArray[uint32]
): WorkspaceProtocolProjection =
  ## One group per output River still has. River keeps every workspace in a
  ## group, so a workspace without an output joins the group where activating
  ## it would show it.
  var groupsByName = initTable[string, uint32]()
  for output in snapshot.outputs:
    if output.runtimeId == 0 or output.id notin liveRiverOutputs:
      continue
    result.groups.add(
      WorkspaceProtocolGroup(riverOutputId: output.id, outputId: output.runtimeId)
    )
    groupsByName[output.name] = output.id
  if result.groups.len == 0:
    return

  let fallback = snapshot.fallbackGroup(groupsByName, result.groups[0].riverOutputId)
  for workspace in snapshot.workspaces:
    if not workspace.shown():
      continue
    result.workspaces.add(
      WorkspaceProtocolWorkspace(
        slot: workspace.tagId,
        runtimeId: workspace.runtimeId,
        identifier:
          if workspace.isConfigured:
            $workspace.tagId
          else:
            "",
        name:
          if workspace.name.len > 0:
            workspace.name
          else:
            $workspace.workspaceIdx,
        coordinate: workspace.workspaceIdx,
        riverOutputId: groupsByName.getOrDefault(workspace.outputName, fallback),
        state: if workspace.isOutputVisible: workspaceStateActive else: 0'u32,
        capabilities: workspace.capabilities(),
      )
    )

proc op(
    kind: WorkspaceProtocolOpKind, workspace: WorkspaceProtocolWorkspace
): WorkspaceProtocolOp =
  WorkspaceProtocolOp(kind: kind, workspace: workspace)

proc op(
    kind: WorkspaceProtocolOpKind, group: WorkspaceProtocolGroup
): WorkspaceProtocolOp =
  WorkspaceProtocolOp(kind: kind, group: group)

proc sameWorkspace(old, new: WorkspaceProtocolWorkspace): bool =
  ## The identifier is fixed at creation, and a slot whose tag was destroyed
  ## and recreated is a new workspace to shells. A configured slot getting its
  ## first tag keeps its handle.
  old.identifier == new.identifier and
    (old.runtimeId == 0 or old.runtimeId == new.runtimeId)

proc workspaceProtocolOps*(
    sent, desired: WorkspaceProtocolProjection
): seq[WorkspaceProtocolOp] =
  ## Groups are created first and destroyed last: destroying a group makes the
  ## workspaces still in it inert, so they must be reassigned before it goes.
  for group in desired.groups:
    if sent.group(group.riverOutputId).isNone:
      result.add(WorkspaceProtocolOpKind.CreateGroup.op(group))

  for workspace in desired.workspaces:
    let previous = sent.workspace(workspace.slot)
    if previous.isSome and previous.get().sameWorkspace(workspace):
      let old = previous.get()
      if old.riverOutputId != workspace.riverOutputId:
        result.add(WorkspaceProtocolOpKind.AssignWorkspace.op(workspace))
      if old.name != workspace.name:
        result.add(WorkspaceProtocolOpKind.SetName.op(workspace))
      if old.coordinate != workspace.coordinate:
        result.add(WorkspaceProtocolOpKind.SetCoordinates.op(workspace))
      if old.state != workspace.state:
        result.add(WorkspaceProtocolOpKind.SetState.op(workspace))
      if old.capabilities != workspace.capabilities:
        result.add(WorkspaceProtocolOpKind.SetCapabilities.op(workspace))
      continue
    if previous.isSome:
      result.add(WorkspaceProtocolOpKind.DestroyWorkspace.op(previous.get()))
    result.add(WorkspaceProtocolOpKind.CreateWorkspace.op(workspace))
    result.add(WorkspaceProtocolOpKind.SetCoordinates.op(workspace))
    if workspace.state != 0:
      result.add(WorkspaceProtocolOpKind.SetState.op(workspace))

  for workspace in sent.workspaces:
    if desired.workspace(workspace.slot).isNone:
      result.add(WorkspaceProtocolOpKind.DestroyWorkspace.op(workspace))

  for group in sent.groups:
    if desired.group(group.riverOutputId).isNone:
      result.add(WorkspaceProtocolOpKind.DestroyGroup.op(group))

proc requiredCapability(kind: WorkspaceActionKind): uint32 =
  case kind
  of WorkspaceActionKind.Create: 0'u32
  of WorkspaceActionKind.Activate: workspaceCapActivate
  of WorkspaceActionKind.Deactivate: workspaceCapDeactivate
  of WorkspaceActionKind.Remove: workspaceCapRemove
  of WorkspaceActionKind.Assign: workspaceCapAssign

proc workspaceProtocolAction*(
    sent: WorkspaceProtocolProjection,
    kind: WorkspaceActionKind,
    slot = 0'u32,
    riverOutputId = 0'u32,
    name = "",
): Option[WorkspaceAction] =
  ## River forwards client requests without checking the capabilities Triad
  ## advertised, so requests the last-sent state doesn't allow are dropped.
  if kind == WorkspaceActionKind.Create:
    let group = sent.group(riverOutputId)
    if group.isNone:
      return none(WorkspaceAction)
    return some(WorkspaceAction(kind: kind, outputId: group.get().outputId, name: name))

  let workspaceOpt = sent.workspace(slot)
  if workspaceOpt.isNone:
    return none(WorkspaceAction)
  let workspace = workspaceOpt.get()
  if (workspace.capabilities and kind.requiredCapability()) == 0:
    return none(WorkspaceAction)
  var action = WorkspaceAction(kind: kind, workspaceId: workspace.runtimeId, slot: slot)
  if kind == WorkspaceActionKind.Assign:
    let group = sent.group(riverOutputId)
    if group.isNone:
      return none(WorkspaceAction)
    action.outputId = group.get().outputId
  some(action)

proc workspaceActionBatch*(actions: openArray[WorkspaceAction]): seq[WorkspaceAction] =
  ## River sends a commit's create requests before its workspace requests, so
  ## the client's order is lost. Removals go first so that a workspace created
  ## in the same commit can reuse the freed slot; the rest keep River's order.
  for action in actions:
    if action.kind == WorkspaceActionKind.Remove:
      result.add(action)
  for action in actions:
    if action.kind != WorkspaceActionKind.Remove:
      result.add(action)
