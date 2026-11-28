## Startup commands run once per session, as in niri. The daemon restarts on a
## live reload or after a shell-manager crash, so it records how far it got in
## the runtime directory, keyed by the session ID the supervisor's session
## shares with it. A restarted daemon resumes there instead of running the
## commands again. Without a session ID, as in a daemon started by hand, every
## start runs them.

import std/[os, strutils]

type StartupProgress* = object
  done*: bool
  next*: int ## index of the next command to run

proc startupProgressPath*(
    sessionId = getEnv("TRIAD_SESSION_ID"), runtimeDir = getEnv("XDG_RUNTIME_DIR")
): string =
  let id = sessionId.strip()
  if id.len == 0 or runtimeDir.len == 0:
    return ""
  runtimeDir / ("triad-startup-" & id)

proc readStartupProgress*(path: string): StartupProgress =
  if path.len == 0:
    return
  var text: string
  try:
    text = readFile(path).strip()
  except CatchableError:
    return
  if text == "done":
    return StartupProgress(done: true)
  try:
    StartupProgress(next: max(0, parseInt(text)))
  except ValueError:
    StartupProgress()

proc writeStartupProgress*(path: string, progress: StartupProgress) =
  if path.len == 0:
    return
  try:
    let tmp = path & ".tmp"
    writeFile(
      tmp,
      if progress.done:
        "done"
      else:
        $progress.next,
    )
    moveFile(tmp, path)
  except CatchableError:
    discard

proc clearStartupProgress*(path: string) =
  if path.len == 0:
    return
  try:
    removeFile(path)
  except CatchableError:
    discard
