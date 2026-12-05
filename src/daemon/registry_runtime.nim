import std/tables
import chronicles
import wayland/native/client
import protocols/river/client as river
import protocols/river_input_management/client as riverInput
import protocols/river_libinput_config/client as riverLibinput
import protocols/river_layer_shell/client as riverLayer
import protocols/river_workspace/client as riverWorkspace
import protocols/river_xkb_config/client as riverXkbConfig
import protocols/river_xkb_bindings/client as riverXkb
import protocols/wlr_output_management/client as wlrOutput
import wayland/protocols/wayland/client as wlCore
import wayland/protocols/staging/cursorshape/v1/client as cursorShape
import wayland/protocols/staging/singlepixelbuffer/v1/client as singlepixel
import wayland/protocols/unstable/idleinhibitunstable/v1/client as idle
import wayland/protocols/unstable/pointergesturesunstable/v1/client as pointerGestures
import ../core/msg
import
  bindings_runtime, idle_inhibit_runtime, input_runtime, manage_requests, message_queue,
  output_management_runtime, protocol_diagnostics, protocol_surface_runtime,
  river_manager_runtime, river_outputs_runtime, state, wayland_helpers,
  workspace_protocol_runtime

proc noteAdvertisedProtocol(
    daemon: var TriadDaemon, interfaceName: string, version: uint32
) =
  if version > daemon.advertisedProtocolVersions.getOrDefault(interfaceName, 0'u32):
    daemon.advertisedProtocolVersions[interfaceName] = version

proc noteBoundProtocol(
    daemon: var TriadDaemon, interfaceName: string, version: uint32
) =
  daemon.boundProtocolVersions[interfaceName] = version

proc handleGlobal*(
    data: pointer,
    registry: ptr Registry,
    name: uint32,
    interfaceNameRaw: cstring,
    version: uint32,
) =
  let daemon = daemonFromData(data)
  if daemon == nil:
    warn "Ignoring Wayland global without daemon context"
    return

  let interfaceName = $interfaceNameRaw
  daemon[].noteAdvertisedProtocol(interfaceName, version)
  debug "Wayland global advertised",
    name = name, interfaceName = interfaceName, version = version
  if interfaceName == "river_window_manager_v1":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    daemon.riverManager = cast[ptr RiverWindowManagerV1](registry.`bind`(
      name, river_window_manager_v1_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    discard
      daemon.riverManager.addListener(riverManagerListener.addr, daemonData(daemon[]))
    info "Bound to river_window_manager_v1",
      name = name, advertisedVersion = version, boundVersion = boundVersion
    daemon[].ensureOwnedShellSurface()
  elif interfaceName == "wl_compositor":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    daemon.compositor = cast[ptr Compositor](registry.`bind`(
      name, wl_compositor_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    info "Bound to wl_compositor",
      name = name, advertisedVersion = version, boundVersion = boundVersion
    daemon[].ensureOwnedShellSurface()
    daemon[].applyIdleInhibitDesired()
  elif interfaceName == "wl_shm":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    daemon.shm =
      cast[ptr Shm](registry.`bind`(name, wlCore.wl_shm_interface.addr, boundVersion))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    info "Bound to wl_shm",
      name = name, advertisedVersion = version, boundVersion = boundVersion
  elif interfaceName == "wp_cursor_shape_manager_v1":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    daemon.cursorShapeManager = cast[ptr cursorShape.WpCursorShapeManagerV1](registry.`bind`(
      name, cursorShape.wp_cursor_shape_manager_v1_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    daemon.cursorShapeGlobalName = name
    for pointer in daemon.wlPointerPointers.values:
      daemon[].attachCursorShapePointer(pointer.id())
    info "Bound to wp_cursor_shape_manager_v1",
      name = name, advertisedVersion = version, boundVersion = boundVersion
  elif interfaceName == "zwp_pointer_gestures_v1":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    daemon.pointerGestures = cast[ptr pointerGestures.ZwpPointerGesturesV1](registry.`bind`(
      name, pointerGestures.zwp_pointer_gestures_v1_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    daemon.pointerGesturesGlobalName = name
    for pointer in daemon.wlPointerPointers.values:
      daemon[].attachWlSwipePointer(pointer.id())
    info "Bound to zwp_pointer_gestures_v1",
      name = name, advertisedVersion = version, boundVersion = boundVersion
  elif interfaceName == "wl_output":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    let wlOutput = cast[ptr Output](registry.`bind`(
      name, wlCore.wl_output_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    daemon.wlOutputPointers[name] = wlOutput
    let listenerData = WlOutputListenerData(daemon: daemon, globalName: name)
    daemon.wlOutputListenerData[name] = new(WlOutputListenerData)
    daemon.wlOutputListenerData[name][] = listenerData
    discard wlOutput.addListener(
      wlOutputListener.addr, cast[pointer](daemon.wlOutputListenerData[name])
    )
    debug "Bound to wl_output",
      name = name, advertisedVersion = version, boundVersion = boundVersion
  elif interfaceName == "wl_seat":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    let wlSeat =
      cast[ptr Seat](registry.`bind`(name, wlCore.wl_seat_interface.addr, boundVersion))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    daemon.wlSeatPointers[name] = wlSeat
    let listenerData = WlSeatListenerData(daemon: daemon, globalName: name)
    daemon.wlSeatListenerData[name] = new(WlSeatListenerData)
    daemon.wlSeatListenerData[name][] = listenerData
    discard wlSeat.addListener(
      wlSeatListener.addr, cast[pointer](daemon.wlSeatListenerData[name])
    )
    debug "Bound to wl_seat",
      name = name, advertisedVersion = version, boundVersion = boundVersion
  elif interfaceName == "river_layer_shell_v1":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    daemon.riverLayerShell = cast[ptr riverLayer.RiverLayerShellV1](registry.`bind`(
      name, riverLayer.river_layer_shell_v1_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    for outputId in daemon.outputPointers.keys:
      daemon[].attachLayerOutput(outputId)
    for seat in daemon.seatPointers:
      daemon[].attachLayerSeat(seat)
    info "Bound to river_layer_shell_v1",
      name = name, advertisedVersion = version, boundVersion = boundVersion
  elif interfaceName == "river_workspace_manager_v1":
    # River advertises this after river_window_manager_v1, so Triad's manager
    # bind reaches River first; River ignores binds from inactive managers.
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    daemon.riverWorkspaceManager = cast[ptr riverWorkspace.RiverWorkspaceManagerV1](registry.`bind`(
      name, riverWorkspace.river_workspace_manager_v1_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    daemon[].markWorkspaceProtocolDirty("bound")
    info "Bound to river_workspace_manager_v1",
      name = name, advertisedVersion = version, boundVersion = boundVersion
  elif interfaceName == "river_xkb_bindings_v1":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    daemon.riverXkbBindings = cast[ptr riverXkb.RiverXkbBindingsV1](registry.`bind`(
      name, riverXkb.river_xkb_bindings_v1_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    daemon.bindingsConfigured = false
    daemon[].requestManage("xkb bindings discovered")
    info "Bound to river_xkb_bindings_v1",
      name = name, advertisedVersion = version, boundVersion = boundVersion
  elif interfaceName == "river_input_manager_v1":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    let manager = cast[ptr riverInput.RiverInputManagerV1](registry.`bind`(
      name, riverInput.river_input_manager_v1_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    daemon.riverInputManager = cast[pointer](manager)
    discard manager.addListener(inputManagerListener.addr, daemonData(daemon[]))
    info "Bound to river_input_manager_v1",
      name = name, advertisedVersion = version, boundVersion = boundVersion
  elif interfaceName == "river_xkb_config_v1":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    let config = cast[ptr riverXkbConfig.RiverXkbConfigV1](registry.`bind`(
      name, riverXkbConfig.river_xkb_config_v1_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    daemon.riverXkbConfig = cast[pointer](config)
    discard config.addListener(xkbConfigListener.addr, daemonData(daemon[]))
    daemon[].configureXkbKeymap("xkb config discovered")
    info "Bound to river_xkb_config_v1",
      name = name, advertisedVersion = version, boundVersion = boundVersion
  elif interfaceName == "river_libinput_config_v1":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    let config = cast[ptr riverLibinput.RiverLibinputConfigV1](registry.`bind`(
      name, riverLibinput.river_libinput_config_v1_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    daemon.riverLibinputConfig = cast[pointer](config)
    discard config.addListener(libinputConfigListener.addr, daemonData(daemon[]))
    info "Bound to river_libinput_config_v1",
      name = name, advertisedVersion = version, boundVersion = boundVersion
  elif interfaceName == "zwlr_output_manager_v1":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    daemon.wlrOutputManager = cast[ptr wlrOutput.ZwlrOutputManagerV1](registry.`bind`(
      name, wlrOutput.zwlr_output_manager_v1_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    daemon.wlrOutputManagerGlobalName = name
    discard daemon.wlrOutputManager.addListener(
      wlrOutputManagerListener.addr, daemonData(daemon[])
    )
    info "Bound to zwlr_output_manager_v1",
      name = name, advertisedVersion = version, boundVersion = boundVersion
  elif interfaceName == "wp_single_pixel_buffer_manager_v1":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    daemon.singlePixelManager = cast[ptr singlepixel.WpSinglePixelBufferManagerV1](registry.`bind`(
      name, singlepixel.wp_single_pixel_buffer_manager_v1_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    info "Bound to wp_single_pixel_buffer_manager_v1",
      name = name, advertisedVersion = version, boundVersion = boundVersion
    daemon[].applyIdleInhibitDesired()
  elif interfaceName == "zwp_idle_inhibit_manager_v1":
    let boundVersion = protocolBindVersion(interfaceName, version)
    if boundVersion == 0'u32:
      return
    daemon.idleInhibitManager = cast[ptr idle.ZwpIdleInhibitManagerV1](registry.`bind`(
      name, idle.zwp_idle_inhibit_manager_v1_interface.addr, boundVersion
    ))
    daemon[].noteBoundProtocol(interfaceName, boundVersion)
    daemon.idleInhibitGlobalName = name
    info "Bound to zwp_idle_inhibit_manager_v1",
      name = name, advertisedVersion = version, boundVersion = boundVersion
    daemon[].applyIdleInhibitDesired()

proc handleGlobalRemove*(data: pointer, registry: ptr Registry, name: uint32) =
  let daemon = daemonFromData(data)
  if daemon == nil:
    warn "Ignoring Wayland global removal without daemon context"
    return

  debug "Wayland global removed", name = name
  if daemon.cursorShapeGlobalName == name:
    daemon[].destroyCursorShapeRuntime()
  if daemon.pointerGesturesGlobalName == name:
    daemon[].destroyPointerGesturesRuntime()
  if daemon.idleInhibitGlobalName == name:
    let desiredIdleInhibit = daemon.idleInhibitDesired
    daemon[].destroyIdleInhibitRuntime()
    if daemon.idleInhibitManager != nil:
      daemon.idleInhibitManager.destroy()
    daemon.idleInhibitManager = nil
    daemon.idleInhibitGlobalName = 0
    daemon.idleInhibitDesired = desiredIdleInhibit
  if daemon.wlrOutputManagerGlobalName == name:
    daemon[].destroyOutputConfig()
    if daemon.wlrOutputManager != nil:
      daemon.wlrOutputManager.destroy()
    daemon.wlrOutputManager = nil
    daemon.wlrOutputManagerGlobalName = 0
    daemon.wlrOutputReady = false
    daemon.wlrOutputApplyInFlight = false
    daemon.wlrOutputRetryPending = false
    daemon.missingOutputTargets.setLen(0)
  if daemon.wlOutputPointers.hasKey(name):
    daemon.wlOutputPointers[name].release()
    daemon.wlOutputPointers.del(name)
  daemon.outputGlobalRefreshRates.del(name)
  daemon.outputGlobalPhysicalMetadata.del(name)
  daemon.outputGlobalScales.del(name)
  daemon.wlOutputListenerData.del(name)
  if daemon.wlSeatPointers.hasKey(name):
    daemon[].detachWlPointer(name)
    daemon.wlSeatPointers[name].release()
    daemon.wlSeatPointers.del(name)
  daemon.wlSeatListenerData.del(name)
  daemon.outputGlobalNames.del(name)
  if daemon.outputGlobalOwners.hasKey(name):
    let outputId = daemon.outputGlobalOwners[name]
    daemon.outputGlobalOwners.del(name)
    daemon.enqueue(
      Msg(kind: MsgKind.WlOutputName, nameOutputId: outputId, outputName: "")
    )

var registryListener* =
  RegistryListener(global: handleGlobal, globalRemove: handleGlobalRemove)
