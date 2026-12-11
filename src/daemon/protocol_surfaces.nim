import std/tables
import wayland/native/client
import protocols/river/client as river
import ../types/core

type
  ProtocolSurfaceKind* {.pure.} = enum
    PskShell
    PskHotkeyOverlay
    PskExitSessionConfirm
    PskLayoutSwitchToast
    PskConfigError
    PskOverview
    PskRecentWindows
    PskRecentWindowsChrome
    PskPointerDropPreview
    PskDecorationAbove
    PskDecorationBelow
    PskFrameEmpty
    PskBspPreselection

  OwnedProtocolSurface* = object
    surface*: ptr Surface
    buffer*: ptr Buffer
    shellSurface*: ptr RiverShellSurfaceV1
    decoration*: ptr RiverDecorationV1
    node*: ptr RiverNodeV1
    bufferW*: int32
    bufferH*: int32
    inputW*: int32
    inputH*: int32
    windowId*: uint32
    frameId*: uint32
    kind*: ProtocolSurfaceKind
    offsetX*: int32
    offsetY*: int32
    bufferCacheKey*: string
    syncPending*: bool

  ProtocolSurfaceRuntime* = object
    surfaces*: Table[uint32, OwnedProtocolSurface]
    ownedShellSurfaceId*: uint32
    hotkeyOverlaySurfaceId*: uint32
    exitSessionConfirmSurfaceId*: uint32
    layoutSwitchToastSurfaceId*: uint32
    configErrorSurfaceId*: uint32
    overviewSurfaceByOutput*: Table[OutputId, uint32]
    recentWindowsSurfaceId*: uint32
    recentWindowsChromeSurfaceId*: uint32
    pointerDropPreviewSurfaceId*: uint32
    windowDecorationAbove*: Table[uint32, uint32]
    windowDecorationBelow*: Table[uint32, uint32]
    frameEmptySurfaces*: Table[uint32, uint32]
    bspPreselectionSurfaces*: Table[uint32, uint32]
    surfaceToOwned*: Table[uint32, uint32]
