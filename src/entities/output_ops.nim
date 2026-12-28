import std/[options, sets, strutils, tables]
import ../state/[entity_manager, id_gen]
import ../types/[core, model]

proc addOutput*(
    model: var Model,
    externalId: ExternalOutputId,
    wlName = 0'u32,
    name = "",
    make = "",
    modelName = "",
    description = "",
    x = 0'i32,
    y = 0'i32,
    w = 0'i32,
    h = 0'i32,
    refreshRate = 0'i32,
    physicalWidth = 0'i32,
    physicalHeight = 0'i32,
    scale = 1.0'f32,
    transform = 0'i32,
    usableX = 0'i32,
    usableY = 0'i32,
    usableW = 0'i32,
    usableH = 0'i32,
    hasUsable = false,
): OutputId =
  if externalId != NullExternalOutputId and model.externalOutputIds.hasKey(externalId):
    return model.externalOutputIds[externalId]

  let id = model.counters.generateOutputId()
  model.outputs.insert(
    OutputData(
      id: id,
      externalId: externalId,
      wlName: wlName,
      name: name,
      make: make,
      model: modelName,
      description: description,
      x: x,
      y: y,
      w: w,
      h: h,
      refreshRate: refreshRate,
      physicalWidth: physicalWidth,
      physicalHeight: physicalHeight,
      scale: scale,
      transform: transform,
      baseUsableX: usableX,
      baseUsableY: usableY,
      baseUsableW: usableW,
      baseUsableH: usableH,
      hasBaseUsable: hasUsable,
      usableX: usableX,
      usableY: usableY,
      usableW: usableW,
      usableH: usableH,
      hasUsable: hasUsable,
    )
  )
  if externalId != NullExternalOutputId:
    model.externalOutputIds[externalId] = id
  id

proc setOutputDimensions*(model: var Model, outputId: OutputId, w, h: int32): bool =
  if model.outputs.entity(outputId).isNone:
    return false
  model.outputs.mEntity(outputId).w = max(0'i32, w)
  model.outputs.mEntity(outputId).h = max(0'i32, h)
  true

proc setOutputName*(model: var Model, outputId: OutputId, name: string): bool =
  if model.outputs.entity(outputId).isNone:
    return false
  model.outputs.mEntity(outputId).name = name
  true

proc setOutputIdentity*(
    model: var Model, outputId: OutputId, make, modelName: string
): bool =
  if model.outputs.entity(outputId).isNone:
    return false
  model.outputs.mEntity(outputId).make = make
  model.outputs.mEntity(outputId).model = modelName
  true

proc setOutputDescription*(
    model: var Model, outputId: OutputId, description: string
): bool =
  if model.outputs.entity(outputId).isNone:
    return false
  model.outputs.mEntity(outputId).description = description
  true

proc setOutputPosition*(model: var Model, outputId: OutputId, x, y: int32): bool =
  if model.outputs.entity(outputId).isNone:
    return false
  model.outputs.mEntity(outputId).x = x
  model.outputs.mEntity(outputId).y = y
  true

proc setOutputRefreshRate*(
    model: var Model, outputId: OutputId, refreshRate: int32
): bool =
  if model.outputs.entity(outputId).isNone:
    return false
  model.outputs.mEntity(outputId).refreshRate = max(0'i32, refreshRate)
  true

proc setOutputPhysicalMetadata*(
    model: var Model,
    outputId: OutputId,
    physicalWidth, physicalHeight, transform: int32,
): bool =
  if model.outputs.entity(outputId).isNone:
    return false
  model.outputs.mEntity(outputId).physicalWidth = max(0'i32, physicalWidth)
  model.outputs.mEntity(outputId).physicalHeight = max(0'i32, physicalHeight)
  model.outputs.mEntity(outputId).transform = max(0'i32, transform)
  true

proc setOutputScale*(model: var Model, outputId: OutputId, scale: float32): bool =
  if model.outputs.entity(outputId).isNone:
    return false
  model.outputs.mEntity(outputId).scale = max(0.01'f32, scale)
  true

proc setOutputUsable*(model: var Model, outputId: OutputId, x, y, w, h: int32): bool =
  if model.outputs.entity(outputId).isNone:
    return false
  model.outputs.mEntity(outputId).baseUsableX = x
  model.outputs.mEntity(outputId).baseUsableY = y
  model.outputs.mEntity(outputId).baseUsableW = max(0'i32, w)
  model.outputs.mEntity(outputId).baseUsableH = max(0'i32, h)
  model.outputs.mEntity(outputId).hasBaseUsable = true
  model.outputs.mEntity(outputId).usableX = x
  model.outputs.mEntity(outputId).usableY = y
  model.outputs.mEntity(outputId).usableW = max(0'i32, w)
  model.outputs.mEntity(outputId).usableH = max(0'i32, h)
  model.outputs.mEntity(outputId).hasUsable = true
  true

proc setOutputEffectiveUsable*(
    model: var Model, outputId: OutputId, x, y, w, h: int32
): bool =
  if model.outputs.entity(outputId).isNone:
    return false
  model.outputs.mEntity(outputId).usableX = x
  model.outputs.mEntity(outputId).usableY = y
  model.outputs.mEntity(outputId).usableW = max(0'i32, w)
  model.outputs.mEntity(outputId).usableH = max(0'i32, h)
  model.outputs.mEntity(outputId).hasUsable = true
  true

proc clearVisibleTagOutside*(model: var Model, tagId: TagId, outputId: OutputId): bool =
  var duplicateOutputs: seq[OutputId] = @[]
  for mappedOutputId, mappedTagId in model.outputTags.pairs:
    if mappedOutputId != outputId and mappedTagId == tagId:
      duplicateOutputs.add(mappedOutputId)
  for mappedOutputId in duplicateOutputs:
    model.outputTags.del(mappedOutputId)
    if model.outputs.entity(mappedOutputId).isSome and
        model.outputs.mEntity(mappedOutputId).currentTag == tagId:
      model.outputs.mEntity(mappedOutputId).currentTag = NullTagId
    result = true

proc setOutputTag*(model: var Model, outputId: OutputId, tagId: TagId): bool =
  if model.outputs.entity(outputId).isNone or model.tags.entity(tagId).isNone:
    return false

  model.autoDefaultWorkspaceOutputs.del(tagId)
  if not model.tagHomeOutputPinned.contains(tagId):
    model.tagHomeOutputTargets.del(tagId)
  discard model.clearVisibleTagOutside(tagId, outputId)
  model.outputTags[outputId] = tagId
  model.outputs.mEntity(outputId).currentTag = tagId
  if model.activeTag == tagId:
    model.activeOutput = outputId
  true

proc clearOutputTag*(model: var Model, outputId: OutputId): bool =
  if model.outputs.entity(outputId).isNone or (
    not model.outputTags.hasKey(outputId) and
    model.outputs.mEntity(outputId).currentTag == NullTagId
  ):
    return false
  model.outputs.mEntity(outputId).currentTag = NullTagId
  model.outputTags.del(outputId)
  true

proc setActiveOutput*(model: var Model, outputId: OutputId): bool =
  if outputId == NullOutputId or model.outputs.entity(outputId).isNone:
    return false
  if model.activeOutput == outputId:
    return false
  model.activeOutput = outputId
  true

proc setTagOutput*(model: var Model, tagId: TagId, outputId: OutputId): bool =
  if model.tags.entity(tagId).isNone or model.outputs.entity(outputId).isNone:
    return false
  model.autoDefaultWorkspaceOutputs.del(tagId)
  if model.tagOutputs.getOrDefault(tagId, NullOutputId) == outputId:
    return false
  model.tagOutputs[tagId] = outputId
  true

proc clearTagOutput*(model: var Model, tagId: TagId): bool =
  if not model.tagOutputs.hasKey(tagId):
    return false
  model.tagOutputs.del(tagId)
  model.manualWorkspaceOutputs.excl(tagId)
  model.manualWorkspaceOutputTargets.del(tagId)
  model.autoDefaultWorkspaceOutputs.del(tagId)
  true

proc setManualWorkspaceOutputTarget*(
    model: var Model, tagId: TagId, target: string
): bool =
  if model.tags.entity(tagId).isNone:
    return false
  let normalized = target.strip()
  if normalized.len == 0:
    return false
  let oldManual = model.manualWorkspaceOutputs.contains(tagId)
  let oldTarget = model.manualWorkspaceOutputTargets.getOrDefault(tagId, "")
  model.manualWorkspaceOutputs.incl(tagId)
  model.manualWorkspaceOutputTargets[tagId] = normalized
  not oldManual or oldTarget != normalized

proc clearManualWorkspaceOutputTarget*(model: var Model, tagId: TagId): bool =
  result =
    model.manualWorkspaceOutputs.contains(tagId) or
    model.manualWorkspaceOutputTargets.hasKey(tagId)
  model.manualWorkspaceOutputs.excl(tagId)
  model.manualWorkspaceOutputTargets.del(tagId)

proc setTagHomeOutput*(
    model: var Model, tagId: TagId, target: string, pinned: bool
): bool =
  if model.tags.entity(tagId).isNone:
    return false
  let normalized = target.strip()
  if normalized.len == 0:
    return false
  let oldTarget = model.tagHomeOutputTargets.getOrDefault(tagId, "")
  let oldPinned = model.tagHomeOutputPinned.contains(tagId)
  model.tagHomeOutputTargets[tagId] = normalized
  if pinned:
    model.tagHomeOutputPinned.incl(tagId)
  else:
    model.tagHomeOutputPinned.excl(tagId)
  model.tagHomeOutputLost.excl(tagId)
  oldTarget != normalized or oldPinned != pinned

proc clearTagHomeOutput*(model: var Model, tagId: TagId): bool =
  result =
    model.tagHomeOutputTargets.hasKey(tagId) or model.tagHomeOutputPinned.contains(
      tagId
    )
  model.tagHomeOutputTargets.del(tagId)
  model.tagHomeOutputPinned.excl(tagId)
  model.tagHomeOutputLost.excl(tagId)

proc forgetTagOutput*(model: var Model, tagId: TagId): bool =
  ## The output of this workspace went away. Only a configured pin outlasts it.
  result = model.clearTagOutput(tagId)
  result = model.clearManualWorkspaceOutputTarget(tagId) or result
  if model.tagHomeOutputPinned.contains(tagId):
    model.tagHomeOutputLost.incl(tagId)
  else:
    result = model.clearTagHomeOutput(tagId) or result

proc destroyOutput*(model: var Model, outputId: OutputId): bool =
  let outputOpt = model.outputs.entity(outputId)
  if outputOpt.isNone:
    return false
  let externalId = outputOpt.get().externalId
  if externalId != NullExternalOutputId:
    model.externalOutputIds.del(externalId)
  model.outputTags.del(outputId)
  var mappedTags: seq[TagId] = @[]
  for tagId, mappedOutputId in model.tagOutputs.pairs:
    if mappedOutputId == outputId:
      mappedTags.add(tagId)
  for tagId in mappedTags:
    model.tagOutputs.del(tagId)
  if model.activeOutput == outputId:
    model.activeOutput = NullOutputId
  if model.primaryOutput == outputId:
    model.primaryOutput = NullOutputId
  model.outputs.delete(outputId)
