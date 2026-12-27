import kdl
import runtime_values

type
  Config* = object
    theme*: ThemeConfig
    layout*: LayoutConfig
    workspaces*: WorkspaceConfig
    outputRules*: seq[OutputRule]
    outputLayoutRows*: seq[OutputLayoutRowConfig]
    tagRules*: seq[TagRule]
    windowRules*: seq[WindowRule]
    environment*: seq[EnvironmentEntryConfig]
    startupCommands*: seq[seq[string]]
    shells*: ShellsConfig
    janet*: JanetConfig
    terminal*: TerminalConfig
    screenshot*: ScreenshotConfig
    input*: InputConfig
    overview*: OverviewConfig
    recentWindows*: RecentWindowsConfig
    layoutSwitchToast*: LayoutSwitchToastConfig
    floating*: FloatingConfig
    screenLock*: ScreenLockConfig
    windowMenu*: WindowMenuConfig
    scratchpad*: ScratchpadConfig
    cursor*: CursorConfig
    hotkeyOverlay*: HotkeyOverlayConfig
    keySequence*: KeySequenceConfig
    configNotification*: ConfigNotificationConfig
    captureSession*: CaptureSessionConfig
    presentationMode*: PresentationMode
    allowExitSession*: bool
    protocolSurfaces*: ProtocolSurfacesConfig
    mirrorHjklArrows*: bool
    keyBindings*: seq[KeyBindingConfig]
    pointerBindings*: seq[PointerBindingConfig]
    axisBindings*: seq[AxisBindingConfig]
    gestureBindings*: seq[GestureBindingConfig]
    switchEvents*: seq[SwitchEventConfig]

  LayoutConfig* = object
    gaps*: int32
    centeringPolicy*: string
    centeringTarget*: string
    defaultColumnWidth*: float32
    defaultWindowWidth*: float32
    defaultWindowHeight*: float32
    defaultMasterCount*: int
    defaultMasterRatio*: float32
    defaultFrameSplitRatio*: float32
    borderWidth*: int32
    focusedBorderColor*: uint32
    unfocusedBorderColor*: uint32
    frameTabs*: FrameTabsConfig
    scrollerFocusCenter*: bool
    scrollerPreferCenter*: bool
    scrollerProportionPresets*: seq[float32]
    enableAnimations*: bool
    animationSpeed*: float32
    animationSnapThreshold*: float32
    frameRate*: int32
    smartGaps*: bool
    arrowCrossesOutputs*: bool
    spiral*: SpiralLayoutConfig
    layoutCycle*: seq[LayoutMode]
    layoutSelections*: seq[LayoutSelection]

  ThemeConfig* = object
    accentColorSet*: bool
    accentColor*: uint32

  ConfigIssue* = object
    ## One config problem. `line` and `col` are 1-based; 0 means unknown.
    file*: string
    line*: int
    col*: int
    message*: string
    detail*: string ## Multi-line context such as a source snippet.

  ConfigLoadResult* = object
    ok*: bool
    config*: Config
    configPaths*: seq[string] ## Files read; on failure, those reached.
    issues*: seq[ConfigIssue]
    error*: string ## Issues formatted one per line.
    document*: KdlDoc ## The merged document, includes inlined; set when ok.

  ConfigDocument* = object
    nodes*: KdlDoc
    paths*: seq[string]
