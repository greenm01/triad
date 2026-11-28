import std/[asyncdispatch, os, osproc, posix, strutils]
import logs, process_io, session_sweep, startup_progress
import ../ipc/socket
import ../utils/runtime_deadlines

var shutdownSignal {.volatile.}: cint

const
  ClaimLostStatus = -2
  ManagerLostStatus = -3
  ManagerLostHandoffTimeoutMs = 5000

proc sleepClaimAware(claim: SessionClaim, delayMs: int64): bool =
  let deadline = monotonicMs() + delayMs
  while monotonicMs() < deadline:
    if shutdownSignal != 0:
      return false
    if not sessionClaimHeld(claim):
      echo "triad-supervise: current session metadata claimed by another supervisor; stopping"
      return false
    let remaining = deadline - monotonicMs()
    if remaining <= 0:
      break
    sleep(int(min(100'i64, remaining)))
  if not sessionClaimHeld(claim):
    echo "triad-supervise: current session metadata claimed by another supervisor; stopping"
    return false
  shutdownSignal == 0

proc devModeEnabled(value: string): bool =
  value in ["1", "true", "TRUE", "yes", "YES", "on", "ON"]

proc installSignalHandlers() =
  onSignal(SIGTERM, SIGINT, SIGHUP):
    shutdownSignal = sig

proc daemonArgs(): seq[string] =
  if devModeEnabled(getEnv("TRIAD_DEV_MODE", "")):
    putEnv("TRIAD_DEV_MODE", "1")
    if getEnv("TRIAD_BEHAVIOR_LOG", "").len == 0:
      putEnv("TRIAD_BEHAVIOR_LOG", "1")
    result.add("--dev-mode")

proc requestDaemonHandoff(): bool =
  try:
    waitFor sendIpcMsg(triadSocketPath(), "triad-reload")
    true
  except CatchableError as e:
    echo "triad-supervise: daemon handoff request failed: ", e.msg
    false

proc stopDaemonAfterManagerLoss(process: Process) =
  # Ask the daemon to save a restore point and exit, as `triad-reload` does,
  # so the restarted daemon keeps the window layout. Stop it if it doesn't.
  if requestDaemonHandoff() and process.waitForExit(ManagerLostHandoffTimeoutMs) != -1:
    return
  echo "triad-supervise: daemon did not hand off; stopping it without a restore point"
  process.terminate()
  if process.waitForExit(3000) == -1:
    process.kill()
    discard process.waitForExit()

proc waitForChild(process, shellManager: Process, claim: SessionClaim): int =
  while true:
    if shutdownSignal != 0:
      process.terminate()
      discard process.waitForExit(3000)
      return 128 + int(shutdownSignal)
    if not sessionClaimHeld(claim):
      return ClaimLostStatus
    let code = process.peekExitCode()
    if shellManager.peekExitCode() != -1:
      if code == -1:
        process.stopDaemonAfterManagerLoss()
      return ManagerLostStatus
    if code != -1:
      return code
    sleep(100)

proc terminateChild(process: Process) =
  try:
    process.terminate()
    discard process.waitForExit(3000)
    process.close()
  except CatchableError:
    discard

const SupervisorRestartDelaysMs* = [200'i64, 1000, 2000, 5000, 15000, 30000]

proc restartDelayMs*(status: int, runtimeSec: int64, rapidRestarts: int): int64 =
  if runtimeSec >= 30:
    return
      if status == 0:
        SupervisorRestartDelaysMs[0]
      else:
        SupervisorRestartDelaysMs[1]
  let index = min(max(rapidRestarts + 1, 1), SupervisorRestartDelaysMs.high)
  SupervisorRestartDelaysMs[index]

proc runSupervisor*(): int =
  let dir = stateDir()
  createDir(dir)
  installSignalHandlers()

  let sessionId =
    if getEnv("TRIAD_SESSION_ID", "").strip().len > 0:
      getEnv("TRIAD_SESSION_ID")
    else:
      newSessionId()
  let sessionLog = getEnv("TRIAD_SESSION_LOG", "")
  let daemonLog = daemonLogPath(dir, sessionId)
  let shellManagerLog = shellManagerLogPath(dir, sessionId)
  let triadBin = getEnv("TRIAD_BIN", getAppFilename())
  let claimId = sessionId & "-supervisor-" & $getCurrentProcessId()
  let startedAt = isoNow()

  var daemonLink = claimSymlink(daemonLog, dir / DaemonLatestName)
  var shellManagerLink = claimSymlink(shellManagerLog, dir / ShellManagerLatestName)
  var recordClaim: SessionClaim
  var rapidRestarts = 0
  var shellManager: Process

  try:
    while shutdownSignal == 0:
      if shellManager.isNil:
        echo "triad-supervise: starting shell manager, log=", shellManagerLog
        try:
          shellManager = startWithLog(triadBin, @["shell-manager"], shellManagerLog)
        except CatchableError as e:
          echo "triad-supervise: failed to start shell manager: ", e.msg
          return 1

      let startMs = monotonicMs()
      echo "triad-supervise: starting triad, log=", daemonLog

      var process: Process
      try:
        process = startWithLog(triadBin, daemonArgs(), daemonLog)
      except CatchableError as e:
        echo "triad-supervise: failed to start triad: ", e.msg
        return 1

      let record = SessionLogRecord(
        claimId: claimId,
        sessionId: sessionId,
        sessionPid: parseInt(getEnv("TRIAD_SESSION_PID", $getCurrentProcessId())),
        supervisorPid: getCurrentProcessId(),
        shellManagerPid: shellManager.processID,
        daemonPid: process.processID,
        stateDir: dir,
        sessionLog: sessionLog,
        daemonLog: daemonLog,
        startedAt: startedAt,
        supervisorProtocol: SupervisorProtocolVersion,
      )
      if recordClaim.path.len == 0:
        recordClaim = claimSessionRecord(currentSessionPath(dir), record)
      elif not writeClaimedSessionRecord(recordClaim, record):
        echo "triad-supervise: current session metadata claimed by another supervisor; stopping"
        if not shellManager.isNil:
          terminateChild(shellManager)
          shellManager = nil
        terminateChild(process)
        return 0

      let status = waitForChild(process, shellManager, recordClaim)
      if status == ClaimLostStatus:
        echo "triad-supervise: current session metadata claimed by another supervisor; stopping"
        if not shellManager.isNil:
          terminateChild(shellManager)
          shellManager = nil
        terminateChild(process)
        return 0
      try:
        process.close()
      except CatchableError:
        discard

      if status == ManagerLostStatus:
        shellManager.close()
        shellManager = nil

      if shutdownSignal != 0:
        return status

      let runtimeSec = (monotonicMs() - startMs) div 1000
      let restartDelay = restartDelayMs(status, runtimeSec, rapidRestarts)
      if runtimeSec < 30:
        inc rapidRestarts
      else:
        rapidRestarts = 0

      if status == ManagerLostStatus:
        echo "triad-supervise: shell manager exited; restarting session components in ",
          restartDelay, " ms"
      elif status == 0:
        echo "triad-supervise: triad exited cleanly after ", runtimeSec, "s; restarting"
      else:
        echo "triad-supervise: triad exited with status ",
          status, " after ", runtimeSec, "s; restarting"
      if not sleepClaimAware(recordClaim, restartDelay):
        return 0
  finally:
    if not shellManager.isNil:
      terminateChild(shellManager)
    if shutdownSignal != 0:
      # The session is ending. Stop what Triad launched; restarts and a lost
      # claim keep it running.
      let stopped = sweepOwnSession()
      if stopped > 0:
        echo "triad-supervise: session ended; stopped ", stopped, " leftover processes"
      clearStartupProgress(startupProgressPath(sessionId))
    restoreSessionRecord(recordClaim)
    restoreSymlink(shellManagerLink)
    restoreSymlink(daemonLink)

  0
