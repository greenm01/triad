## river-workspace-v1 adapter. Triad's workspaces reach shells through River's
## ext-workspace-v1; shell requests come back as WorkspaceAction batches.

import std/[options, tables]
import chronicles
import wayland/native/common
import protocols/river_workspace/client as riverWorkspace
import ../core/[msg, workspace_protocol_state]
import live_restore_runtime, manage_requests, message_queue, state, wayland_helpers

proc callbackDaemon(data: pointer, context: string): ptr TriadDaemon =
  result = daemonFromData(data)
  if result == nil:
    warn "Ignoring River workspace callback without daemon context", context = context

proc markWorkspaceProtocolDirty*(daemon: var TriadDaemon, reason: string) =
  ## Workspace requests are only valid in a manage sequence, so a change
  ## outside one asks River for the next sequence.
  if daemon.riverWorkspaceManager == nil:
    return
  daemon.workspaceProtocolDirty = true
  if daemon.riverPhase != RiverPhase.RiverManage:
    daemon.requestManage("workspace protocol: " & reason)

proc queueWorkspaceAction(
    daemon: var TriadDaemon,
    kind: WorkspaceActionKind,
    slot = 0'u32,
    riverOutputId = 0'u32,
    name = "",
) =
  let action = daemon.workspaceProtocolSent.workspaceProtocolAction(
    kind, slot, riverOutputId, name
  )
  if action.isNone:
    debug "Ignoring River workspace request", kind = $kind, slot = slot
    return
  daemon.pendingWorkspaceActions.add(action.get())

proc flushWorkspaceActions*(daemon: var TriadDaemon) =
  ## River sends the requests of a client commit before manage_start; apply
  ## them as one batch in that manage sequence.
  if daemon.pendingWorkspaceActions.len == 0:
    return
  daemon.enqueue(
    Msg(
      kind: MsgKind.CmdWorkspaceBatch,
      workspaceActions: daemon.pendingWorkspaceActions.workspaceActionBatch(),
    )
  )
  daemon.pendingWorkspaceActions = @[]

proc workspaceSlot(daemon: TriadDaemon, workspace: pointer): uint32 =
  if workspace == nil:
    return 0
  daemon.workspaceOwners.getOrDefault(workspace.id(), 0'u32)

proc groupOutput(daemon: TriadDaemon, group: pointer): uint32 =
  if group == nil:
    return 0
  daemon.workspaceGroupOwners.getOrDefault(group.id(), 0'u32)

proc onCreateWorkspaceRequested(
    data: pointer, group: ptr riverWorkspace.RiverWorkspaceGroupV1, name: cstring
) =
  let daemon = callbackDaemon(data, "create workspace requested")
  if daemon == nil:
    return
  daemon[].queueWorkspaceAction(
    WorkspaceActionKind.Create,
    riverOutputId = daemon[].groupOutput(group),
    name = $name,
  )

proc onActivateRequested(
    data: pointer, workspace: ptr riverWorkspace.RiverWorkspaceV1
) =
  let daemon = callbackDaemon(data, "activate requested")
  if daemon == nil:
    return
  daemon[].queueWorkspaceAction(
    WorkspaceActionKind.Activate, slot = daemon[].workspaceSlot(workspace)
  )

proc onDeactivateRequested(
    data: pointer, workspace: ptr riverWorkspace.RiverWorkspaceV1
) =
  let daemon = callbackDaemon(data, "deactivate requested")
  if daemon == nil:
    return
  daemon[].queueWorkspaceAction(
    WorkspaceActionKind.Deactivate, slot = daemon[].workspaceSlot(workspace)
  )

proc onAssignRequested(
    data: pointer,
    workspace: ptr riverWorkspace.RiverWorkspaceV1,
    group: ptr riverWorkspace.RiverWorkspaceGroupV1,
) =
  let daemon = callbackDaemon(data, "assign requested")
  if daemon == nil:
    return
  daemon[].queueWorkspaceAction(
    WorkspaceActionKind.Assign,
    slot = daemon[].workspaceSlot(workspace),
    riverOutputId = daemon[].groupOutput(group),
  )

proc onRemoveRequested(data: pointer, workspace: ptr riverWorkspace.RiverWorkspaceV1) =
  let daemon = callbackDaemon(data, "remove requested")
  if daemon == nil:
    return
  daemon[].queueWorkspaceAction(
    WorkspaceActionKind.Remove, slot = daemon[].workspaceSlot(workspace)
  )

var workspaceGroupListener* = riverWorkspace.RiverWorkspaceGroupV1Listener(
  createWorkspaceRequested: onCreateWorkspaceRequested
)

var workspaceListener* = riverWorkspace.RiverWorkspaceV1Listener(
  activateRequested: onActivateRequested,
  deactivateRequested: onDeactivateRequested,
  assignRequested: onAssignRequested,
  removeRequested: onRemoveRequested,
)

proc setCoordinates(
    workspace: ptr riverWorkspace.RiverWorkspaceV1, coordinate: uint32
) =
  var array: Array
  array.init()
  try:
    let value = array.add(uint32)
    value[] = coordinate
    workspace.setCoordinates(addr array)
  finally:
    array.release()

proc createGroup(daemon: var TriadDaemon, group: WorkspaceProtocolGroup) =
  let output = daemon.outputPointers.getOrDefault(group.riverOutputId, nil)
  if output == nil:
    return
  let handle =
    daemon.riverWorkspaceManager.createWorkspaceGroup(workspaceGroupCapCreate)
  discard handle.addListener(workspaceGroupListener.addr, daemonData(daemon))
  daemon.workspaceGroupPointers[group.riverOutputId] = handle
  daemon.workspaceGroupOwners[handle.id()] = group.riverOutputId
  handle.outputAdd(output)

proc destroyGroup(daemon: var TriadDaemon, riverOutputId: uint32) =
  let handle = daemon.workspaceGroupPointers.getOrDefault(riverOutputId, nil)
  if handle == nil:
    return
  daemon.workspaceGroupOwners.del(handle.id())
  daemon.workspaceGroupPointers.del(riverOutputId)
  handle.destroy()

proc createWorkspace(daemon: var TriadDaemon, workspace: WorkspaceProtocolWorkspace) =
  let group = daemon.workspaceGroupPointers.getOrDefault(workspace.riverOutputId, nil)
  if group == nil:
    return
  let identifier =
    if workspace.identifier.len > 0:
      cstring(workspace.identifier)
    else:
      nil
  let handle =
    group.createWorkspace(identifier, cstring(workspace.name), workspace.capabilities)
  discard handle.addListener(workspaceListener.addr, daemonData(daemon))
  daemon.workspacePointers[workspace.slot] = handle
  daemon.workspaceOwners[handle.id()] = workspace.slot

proc destroyWorkspace(daemon: var TriadDaemon, slot: uint32) =
  let handle = daemon.workspacePointers.getOrDefault(slot, nil)
  if handle == nil:
    return
  daemon.workspaceOwners.del(handle.id())
  daemon.workspacePointers.del(slot)
  handle.destroy()

proc applyWorkspaceOp(daemon: var TriadDaemon, op: WorkspaceProtocolOp) =
  case op.kind
  of WorkspaceProtocolOpKind.CreateGroup:
    daemon.createGroup(op.group)
    return
  of WorkspaceProtocolOpKind.DestroyGroup:
    daemon.destroyGroup(op.group.riverOutputId)
    return
  of WorkspaceProtocolOpKind.CreateWorkspace:
    daemon.createWorkspace(op.workspace)
    return
  of WorkspaceProtocolOpKind.DestroyWorkspace:
    daemon.destroyWorkspace(op.workspace.slot)
    return
  else:
    discard

  let handle = daemon.workspacePointers.getOrDefault(op.workspace.slot, nil)
  if handle == nil:
    return
  case op.kind
  of WorkspaceProtocolOpKind.AssignWorkspace:
    let group =
      daemon.workspaceGroupPointers.getOrDefault(op.workspace.riverOutputId, nil)
    if group != nil:
      handle.assign(group)
  of WorkspaceProtocolOpKind.SetName:
    handle.setName(cstring(op.workspace.name))
  of WorkspaceProtocolOpKind.SetCoordinates:
    handle.setCoordinates(op.workspace.coordinate)
  of WorkspaceProtocolOpKind.SetState:
    handle.setState(op.workspace.state)
  of WorkspaceProtocolOpKind.SetCapabilities:
    handle.setCapabilities(op.workspace.capabilities)
  else:
    discard

proc syncWorkspaceProtocol*(daemon: var TriadDaemon) =
  ## Brings River's workspace state up to date with the model. Runs only inside
  ## a manage sequence; River rejects workspace requests anywhere else.
  if daemon.riverWorkspaceManager == nil or not daemon.workspaceProtocolDirty or
      daemon.riverPhase != RiverPhase.RiverManage:
    return
  daemon.workspaceProtocolDirty = false
  var liveOutputs: seq[uint32] = @[]
  for riverOutputId in daemon.outputPointers.keys:
    liveOutputs.add(riverOutputId)
  let desired = daemon.readModelSnapshot().workspaceProtocolProjection(liveOutputs)
  let ops = daemon.workspaceProtocolSent.workspaceProtocolOps(desired)
  for op in ops:
    daemon.applyWorkspaceOp(op)
  daemon.workspaceProtocolSent = desired
  if ops.len > 0:
    debug "Synced River workspaces",
      ops = ops.len, groups = desired.groups.len, workspaces = desired.workspaces.len

proc destroyWorkspaceProtocol*(daemon: var TriadDaemon) =
  for handle in daemon.workspacePointers.values:
    handle.destroy()
  for handle in daemon.workspaceGroupPointers.values:
    handle.destroy()
  daemon.workspacePointers.clear()
  daemon.workspaceOwners.clear()
  daemon.workspaceGroupPointers.clear()
  daemon.workspaceGroupOwners.clear()
  daemon.workspaceProtocolSent = WorkspaceProtocolProjection()
  daemon.workspaceProtocolDirty = false
  daemon.pendingWorkspaceActions = @[]
  if daemon.riverWorkspaceManager != nil:
    daemon.riverWorkspaceManager.destroy()
    daemon.riverWorkspaceManager = nil
