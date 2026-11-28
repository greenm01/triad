## Stops what Triad launched when the session ends. River signals only the
## supervisor's process group when it exits, and Triad starts each startup
## command and spawned app in a process group of its own, so without this they
## outlive the session. Nothing here relies on a service manager: the sweep
## covers every process left in the supervisor's POSIX session. A process that
## started a session of its own, such as a terminal's shell or anything run
## through `setsid`, is left alone.

import std/[os, posix, strutils]

type SessionProcess* = object
  pid*: Pid
  session*: Pid
  zombie*: bool

proc parseProcStat*(stat: string): tuple[ok: bool, process: SessionProcess] =
  ## Reads the pid, state and session from a `/proc/<pid>/stat` line. The
  ## command name sits in parentheses and may itself contain spaces or
  ## parentheses, so the fields are read after the last `)`.
  let open = stat.find('(')
  let close = stat.rfind(')')
  if open <= 0 or close < open:
    return
  let pid = stat[0 ..< open].strip()
  let fields = stat[close + 1 .. ^1].splitWhitespace()
  # state ppid pgrp session ...
  if fields.len < 4:
    return
  try:
    result.process = SessionProcess(
      pid: Pid(parseInt(pid)),
      session: Pid(parseInt(fields[3])),
      zombie: fields[0] == "Z",
    )
    result.ok = true
  except ValueError:
    discard

proc processesInSession*(session: Pid, exclude: Pid): seq[Pid] =
  ## Live processes in `session`, other than `exclude`. Zombies are skipped:
  ## they have already exited and only wait for their parent.
  when defined(linux):
    for kind, path in walkDir("/proc"):
      if kind != pcDir:
        continue
      let name = path.extractFilename()
      if name.len == 0 or not name.allCharsInSet(Digits):
        continue
      var stat: string
      try:
        stat = readFile(path / "stat")
      except CatchableError:
        continue
      let parsed = parseProcStat(stat)
      if parsed.ok and parsed.process.session == session and
          parsed.process.pid != exclude and not parsed.process.zombie:
        result.add(parsed.process.pid)

proc sweepSession*(session: Pid, exclude: Pid, graceMs = 2000): int =
  ## Sends TERM to every process left in `session`, waits up to `graceMs` for
  ## them to exit, then sends KILL to the rest. Returns how many it signalled.
  let initial = processesInSession(session, exclude)
  for pid in initial:
    discard kill(pid, SIGTERM)
  result = initial.len
  if initial.len == 0:
    return
  var waited = 0
  while waited < graceMs:
    if processesInSession(session, exclude).len == 0:
      return
    sleep(50)
    waited += 50
  for pid in processesInSession(session, exclude):
    discard kill(pid, SIGKILL)

proc sweepOwnSession*(graceMs = 2000): int =
  ## Sweeps the calling process's session, but only when it leads that
  ## session, so a supervisor started by hand inside a terminal never stops the
  ## terminal's other processes.
  let self = getpid()
  if getsid(0) != self:
    return 0
  sweepSession(self, self, graceMs)
