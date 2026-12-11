import std/[os, strutils]
import kdl
import ../types/config_values

const MaxConfigIncludeDepth* = 10

type ConfigSourceError* = object of ValueError
  ## A config file problem tied to a place, such as a bad include line.
  file*: string
  line*: int
  col*: int

proc newConfigSourceError(node: KdlNode, message: string): ref ConfigSourceError =
  result = newException(ConfigSourceError, message)
  result.file = node.span.file
  result.line = node.span.line
  result.col = node.span.col

proc defaultConfigPath*(): string =
  let configHome = getEnv("XDG_CONFIG_HOME", getHomeDir() / ".config")
  return configHome / "triad" / "config.kdl"

proc expandConfigPath*(path: string): string =
  let stripped = path.strip()
  if stripped == "~":
    getHomeDir()
  elif stripped.startsWith("~/"):
    getHomeDir() / stripped[2 ..^ 1]
  else:
    stripped

proc absoluteConfigPath*(path: string, baseDir = ""): string =
  let expanded = path.expandConfigPath()
  let candidate =
    if expanded.isAbsolute():
      expanded
    elif baseDir.len > 0:
      baseDir / expanded
    else:
      expanded
  candidate.absolutePath().normalizedPath()

proc addUnique(paths: var seq[string], path: string) =
  if paths.find(path) < 0:
    paths.add(path)

proc includeOptional(node: KdlNode): bool =
  node.props.hasKey("optional") and node.props["optional"].kBool()

proc appendConfigNodes(
    path: string, nodes: var KdlDoc, paths: var seq[string], stack: var seq[string]
) =
  let configPath = path.absoluteConfigPath()
  if stack.find(configPath) >= 0:
    raise newException(ValueError, "recursive config include: " & configPath)
  if stack.len >= MaxConfigIncludeDepth:
    raise newException(ValueError, "config include depth exceeded: " & configPath)

  stack.add(configPath)
  paths.addUnique(configPath)
  let doc = parseKdlFile(configPath)
  let baseDir = configPath.splitFile().dir
  for node in doc:
    if node.name == "include":
      if node.args.len == 0:
        raise node.newConfigSourceError("include requires a path")
      let includePath = node.args[0].kString().absoluteConfigPath(baseDir)
      if fileExists(includePath):
        appendConfigNodes(includePath, nodes, paths, stack)
      elif not node.includeOptional():
        raise node.newConfigSourceError("included config not found: " & includePath)
    else:
      nodes.add(node)
  stack.setLen(stack.len - 1)

proc defaultLastGoodConfigPath*(): string =
  ## Where Triad keeps a copy of the last config that loaded cleanly.
  getEnv("XDG_STATE_HOME", getHomeDir() / ".local" / "state") / "triad" /
    "last-good-config.kdl"

proc saveLastGoodConfig*(document: KdlDoc, sourcePath, path: string) =
  ## Writes `document` atomically, so a crash never leaves half a file.
  ## Raises on failure.
  createDir(path.parentDir())
  let tmp = path & ".tmp"
  writeFile(
    tmp,
    "// Written by Triad: the last config that loaded cleanly, from\n" & "// " &
      sourcePath & ", with includes inlined. Triad runs it only when\n" &
      "// that config is broken at startup. Edits here are overwritten.\n\n" & $document &
      "\n",
  )
  moveFile(tmp, path)

proc loadConfigDocumentInto*(path: string, document: var ConfigDocument) =
  ## Like loadConfigDocument, but on failure `document.paths` still lists the
  ## files reached, so a watcher can see the user fix any of them.
  var stack: seq[string] = @[]
  appendConfigNodes(path, document.nodes, document.paths, stack)

proc loadConfigDocument*(path: string): ConfigDocument =
  loadConfigDocumentInto(path, result)
