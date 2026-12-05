## Workspace state as Triad last sent it, or wants to send it, through
## river-workspace-v1. River turns it into ext-workspace-v1 for shells.

const
  workspaceGroupCapCreate* = 1'u32
  workspaceCapActivate* = 1'u32
  workspaceCapDeactivate* = 2'u32
  workspaceCapRemove* = 4'u32
  workspaceCapAssign* = 8'u32
  workspaceStateActive* = 1'u32

type
  WorkspaceProtocolGroup* = object
    riverOutputId*: uint32 ## river_output_v1 id; one group per output.
    outputId*: uint32 ## Model OutputId, used by workspace actions.

  WorkspaceProtocolWorkspace* = object
    slot*: uint32
    runtimeId*: uint32 ## Model TagId; 0 until the slot has a tag.
    identifier*: string ## Empty means no identifier.
    name*: string
    coordinate*: uint32
    riverOutputId*: uint32 ## The group this workspace belongs to.
    state*: uint32
    capabilities*: uint32

  WorkspaceProtocolProjection* = object
    groups*: seq[WorkspaceProtocolGroup]
    workspaces*: seq[WorkspaceProtocolWorkspace]

  WorkspaceProtocolOpKind* {.pure.} = enum
    CreateGroup
    CreateWorkspace
    AssignWorkspace
    SetName
    SetCoordinates
    SetState
    SetCapabilities
    DestroyWorkspace
    DestroyGroup

  WorkspaceProtocolOp* = object
    kind*: WorkspaceProtocolOpKind
    group*: WorkspaceProtocolGroup
    workspace*: WorkspaceProtocolWorkspace
