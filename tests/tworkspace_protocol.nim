import std/[options, unittest]
import ../src/core/workspace_protocol_state
import ../src/types/[runtime_messages, shell_snapshot]

proc fixture(): ShellSnapshot =
  result.outputs = @[
    ShellOutput(id: 10, runtimeId: 1, name: "DP-1", isPrimary: true),
    ShellOutput(id: 11, runtimeId: 2, name: "DP-2"),
  ]
  result.workspaces = @[
    ShellWorkspace(
      tagId: 1,
      runtimeId: 101,
      workspaceIdx: 1,
      name: "web",
      isConfigured: true,
      isActive: true,
      isOutputVisible: true,
      outputName: "DP-1",
    ),
    ShellWorkspace(tagId: 2, workspaceIdx: 2, isConfigured: true, outputName: "DP-2"),
    ShellWorkspace(
      tagId: 11,
      runtimeId: 103,
      workspaceIdx: 3,
      occupied: true,
      isOutputVisible: true,
      outputName: "DP-2",
    ),
    ShellWorkspace(tagId: 12, runtimeId: 104, workspaceIdx: 4, outputName: "DP-2"),
    ShellWorkspace(
      tagId: 13,
      runtimeId: 105,
      workspaceIdx: 5,
      name: "scratch",
      explicitlyCreated: true,
      canRemove: true,
    ),
  ]

proc opKinds(ops: seq[WorkspaceProtocolOp]): seq[WorkspaceProtocolOpKind] =
  for op in ops:
    result.add(op.kind)

proc opPosition(
    ops: seq[WorkspaceProtocolOp], kind: WorkspaceProtocolOpKind, slot = 0'u32
): int =
  for i, op in ops:
    if op.kind == kind and (slot == 0 or op.workspace.slot == slot):
      return i
  -1

suite "river-workspace-v1 projection":
  test "groups follow live outputs and rows follow shown workspaces":
    let projection = fixture().workspaceProtocolProjection([10'u32, 11'u32])
    check projection.groups ==
      @[
        WorkspaceProtocolGroup(riverOutputId: 10, outputId: 1),
        WorkspaceProtocolGroup(riverOutputId: 11, outputId: 2),
      ]
    var slots: seq[uint32]
    for workspace in projection.workspaces:
      slots.add(workspace.slot)
    check slots == @[1'u32, 2, 11, 13]

    let web = projection.workspace(1).get()
    check web.identifier == "1"
    check web.name == "web"
    check web.coordinate == 1
    check web.riverOutputId == 10
    check web.state == workspaceStateActive
    check web.capabilities ==
      (workspaceCapActivate or workspaceCapAssign or workspaceCapDeactivate)

    let unmaterialized = projection.workspace(2).get()
    check unmaterialized.name == "2"
    check unmaterialized.riverOutputId == 11
    check unmaterialized.state == 0
    check unmaterialized.capabilities == workspaceCapActivate

    let dynamic = projection.workspace(11).get()
    check dynamic.identifier == ""
    check dynamic.capabilities ==
      (workspaceCapActivate or workspaceCapAssign or workspaceCapDeactivate)

    let created = projection.workspace(13).get()
    check created.riverOutputId == 10
    check (created.capabilities and workspaceCapRemove) != 0

  test "workspaces on an output River dropped join the active output's group":
    let projection = fixture().workspaceProtocolProjection([10'u32])
    check projection.groups.len == 1
    check projection.workspace(11).get().riverOutputId == 10

  test "no live outputs means no groups and no workspaces":
    let projection = fixture().workspaceProtocolProjection(newSeq[uint32]())
    check projection.groups.len == 0
    check projection.workspaces.len == 0

suite "river-workspace-v1 diff":
  test "first sync creates groups before workspaces":
    let desired = fixture().workspaceProtocolProjection([10'u32, 11'u32])
    let ops = WorkspaceProtocolProjection().workspaceProtocolOps(desired)
    check ops.opKinds()[0 .. 1] ==
      @[WorkspaceProtocolOpKind.CreateGroup, WorkspaceProtocolOpKind.CreateGroup]
    check ops.opPosition(WorkspaceProtocolOpKind.CreateWorkspace, 1) <
      ops.opPosition(WorkspaceProtocolOpKind.SetState, 1)
    check ops.opPosition(WorkspaceProtocolOpKind.SetState, 2) == -1
    check ops.opPosition(WorkspaceProtocolOpKind.DestroyWorkspace) == -1

  test "unchanged state sends nothing":
    let projection = fixture().workspaceProtocolProjection([10'u32, 11'u32])
    check projection.workspaceProtocolOps(projection).len == 0

  test "output removal reassigns workspaces before destroying the group":
    let sent = fixture().workspaceProtocolProjection([10'u32, 11'u32])
    let desired = fixture().workspaceProtocolProjection([10'u32])
    let ops = sent.workspaceProtocolOps(desired)
    let assign = ops.opPosition(WorkspaceProtocolOpKind.AssignWorkspace, 11)
    let destroy = ops.opPosition(WorkspaceProtocolOpKind.DestroyGroup)
    check assign >= 0
    check ops.opPosition(WorkspaceProtocolOpKind.AssignWorkspace, 2) >= 0
    check destroy == ops.len - 1
    check assign < destroy
    check ops[destroy].group.riverOutputId == 11

  test "changed fields send only their requests":
    let sent = fixture().workspaceProtocolProjection([10'u32, 11'u32])
    var snapshot = fixture()
    snapshot.workspaces[0].name = "mail"
    snapshot.workspaces[0].isOutputVisible = false
    let ops =
      sent.workspaceProtocolOps(snapshot.workspaceProtocolProjection([10'u32, 11'u32]))
    check ops.opKinds() ==
      @[WorkspaceProtocolOpKind.SetName, WorkspaceProtocolOpKind.SetState]

  test "a new identifier recreates the workspace":
    let sent = fixture().workspaceProtocolProjection([10'u32, 11'u32])
    var snapshot = fixture()
    snapshot.workspaces[2].isConfigured = true
    let ops =
      sent.workspaceProtocolOps(snapshot.workspaceProtocolProjection([10'u32, 11'u32]))
    check ops.opKinds()[0 .. 1] ==
      @[
        WorkspaceProtocolOpKind.DestroyWorkspace,
        WorkspaceProtocolOpKind.CreateWorkspace,
      ]
    check ops[1].workspace.identifier == "11"

  test "a slot reused by a new tag recreates the workspace":
    let sent = fixture().workspaceProtocolProjection([10'u32, 11'u32])
    var snapshot = fixture()
    snapshot.workspaces[4].runtimeId = 106
    let ops =
      sent.workspaceProtocolOps(snapshot.workspaceProtocolProjection([10'u32, 11'u32]))
    check ops.opKinds()[0 .. 1] ==
      @[
        WorkspaceProtocolOpKind.DestroyWorkspace,
        WorkspaceProtocolOpKind.CreateWorkspace,
      ]

  test "a configured slot getting its first tag keeps its workspace":
    let sent = fixture().workspaceProtocolProjection([10'u32, 11'u32])
    var snapshot = fixture()
    snapshot.workspaces[1].runtimeId = 102
    let ops =
      sent.workspaceProtocolOps(snapshot.workspaceProtocolProjection([10'u32, 11'u32]))
    check ops.opKinds() == @[WorkspaceProtocolOpKind.SetCapabilities]

  test "hidden workspaces are destroyed":
    let sent = fixture().workspaceProtocolProjection([10'u32, 11'u32])
    var snapshot = fixture()
    snapshot.workspaces[2].occupied = false
    snapshot.workspaces[2].isOutputVisible = false
    let ops =
      sent.workspaceProtocolOps(snapshot.workspaceProtocolProjection([10'u32, 11'u32]))
    check ops.opKinds() == @[WorkspaceProtocolOpKind.DestroyWorkspace]
    check ops[0].workspace.slot == 11

suite "river-workspace-v1 requests":
  let sent = fixture().workspaceProtocolProjection([10'u32, 11'u32])

  test "activate works for configured slots without a tag":
    let action = sent.workspaceProtocolAction(WorkspaceActionKind.Activate, slot = 2)
    check action.isSome
    check action.get().workspaceId == 0
    check action.get().slot == 2

  test "requests the advertised capabilities don't allow are dropped":
    check sent.workspaceProtocolAction(WorkspaceActionKind.Deactivate, slot = 2).isNone
    check sent.workspaceProtocolAction(WorkspaceActionKind.Remove, slot = 11).isNone
    check sent.workspaceProtocolAction(WorkspaceActionKind.Activate, slot = 99).isNone

  test "remove uses the runtime id":
    let action = sent.workspaceProtocolAction(WorkspaceActionKind.Remove, slot = 13)
    check action.isSome
    check action.get().workspaceId == 105

  test "assign and create resolve groups to model outputs":
    let assign = sent.workspaceProtocolAction(
      WorkspaceActionKind.Assign, slot = 11, riverOutputId = 10
    )
    check assign.isSome
    check assign.get().workspaceId == 103
    check assign.get().outputId == 1
    check sent.workspaceProtocolAction(
      WorkspaceActionKind.Assign, slot = 11, riverOutputId = 99
    ).isNone

    let create = sent.workspaceProtocolAction(
      WorkspaceActionKind.Create, riverOutputId = 11, name = "new"
    )
    check create.isSome
    check create.get().outputId == 2
    check create.get().name == "new"
    check sent.workspaceProtocolAction(WorkspaceActionKind.Create, riverOutputId = 99).isNone

  test "removals apply before the rest of a commit":
    let batch = workspaceActionBatch(
      [
        WorkspaceAction(kind: WorkspaceActionKind.Create, name: "new"),
        WorkspaceAction(kind: WorkspaceActionKind.Assign, workspaceId: 1),
        WorkspaceAction(kind: WorkspaceActionKind.Remove, workspaceId: 2),
        WorkspaceAction(kind: WorkspaceActionKind.Activate, workspaceId: 1),
      ]
    )
    var kinds: seq[WorkspaceActionKind]
    for action in batch:
      kinds.add(action.kind)
    check kinds ==
      @[
        WorkspaceActionKind.Remove, WorkspaceActionKind.Create,
        WorkspaceActionKind.Assign, WorkspaceActionKind.Activate,
      ]
