import std/tables
import chronicles
import protocols/river/client as river
import cursor_shake, render_invalidation, state

const AnimationManageReason* = "effect:CmdTick"
const
  HiddenCursorPositionSampleIntervalMs = 100'i64
  ShakeIdlePositionSampleIntervalMs* = 250'i64
  ShakeActivePositionSampleIntervalMs* = 33'i64
  ShakeActiveWindowMs = 1000'i64

proc cursorShakeMotionRecent(daemon: TriadDaemon, nowMs: int64): bool =
  for state in daemon.cursorShakeBySeat.values:
    if state.enlarged or
        (state.lastMotionMs > 0 and nowMs - state.lastMotionMs < ShakeActiveWindowMs):
      return true

proc cursorPositionSampleIntervalMs*(daemon: TriadDaemon, nowMs: int64): int64 =
  ## River reports pointer position only in manage sequences, and motion alone
  ## does not start one. Triad samples by requesting empty manage sequences:
  ## slowly while the cursor is hidden or shake-to-find is idle, and fast for a
  ## moment after the pointer moves so the shake detector sees each reversal.
  ## The idle shake interval matches the loop's idle wake, so it adds no wakeups.
  if daemon.runtimeState.model.cursor.cursorShakeEnabled() and
      daemon.seatPointers.len > 0:
    if daemon.cursorShakeMotionRecent(nowMs):
      return ShakeActivePositionSampleIntervalMs
    result = ShakeIdlePositionSampleIntervalMs
  if daemon.cursorHiddenPointers.len > 0:
    result =
      if result == 0: HiddenCursorPositionSampleIntervalMs
      else: min(result, HiddenCursorPositionSampleIntervalMs)

proc nextCursorPositionSampleMs*(daemon: TriadDaemon, nowMs: int64): int64 =
  let interval = daemon.cursorPositionSampleIntervalMs(nowMs)
  if interval > 0:
    return daemon.lastCursorPositionSampleMs + interval

proc sampleCursorPosition*(daemon: var TriadDaemon, nowMs: int64) =
  let due = daemon.nextCursorPositionSampleMs(nowMs)
  if due == 0 or nowMs < due or daemon.riverManager == nil or
      daemon.riverPhase != RiverPhase.RiverIdle:
    return
  daemon.lastCursorPositionSampleMs = nowMs
  daemon.riverManager.manageDirty()

proc shouldReplacePendingManageReason(current, next: string): bool =
  current.len == 0 or
    (current == AnimationManageReason and next != AnimationManageReason)

proc requestManage*(daemon: var TriadDaemon, reason: string) =
  daemon.markRenderDirty(reason)
  if daemon.riverManager == nil:
    return
  daemon.manageRequestReasonCounts[reason] =
    daemon.manageRequestReasonCounts.getOrDefault(reason, 0'u64) + 1'u64
  if daemon.manageRequestPending:
    if shouldReplacePendingManageReason(daemon.manageRequestReason, reason):
      daemon.manageRequestReason = reason
    trace "Coalescing River manage request",
      reason = reason, pendingReason = daemon.manageRequestReason
    return
  daemon.manageRequestPending = true
  daemon.manageRequestReason = reason
  trace "Queued River manage sequence", reason = reason

proc flushManageRequest*(daemon: var TriadDaemon) =
  if not daemon.manageRequestPending or daemon.riverManager == nil or
      daemon.riverPhase != RiverPhase.RiverIdle:
    return
  let reason = daemon.manageRequestReason
  daemon.manageRequestPending = false
  daemon.manageRequestReason = ""
  daemon.activeManageReason = reason
  trace "Requesting River manage sequence", reason = reason
  inc daemon.perfCounters.manageRequests
  daemon.riverManager.manageDirty()
