import Foundation

struct Preset: Codable, Identifiable {
  var id = UUID()
  var name: String
  var model: String
  var settings: Data
  var negative: String?
  var omitted:[String]?

  // Use the same allowlist on both sides. A clipboard payload never owns project resources.
  private static let keys: Set<String> = [
    "mode","width","height","frames","steps","seed","noiseMode","seedSequence","repetitions","turbo","soundtrack",
    "guidance","shift","dynamicShift","sampler","strength","turboWeight","adapters","controls",
    "controlSettings","tiles","decodeGeometry","diffusionTiles","diffusionGeometry","upscaler",
    "upscaleFactor","restoreFace","preserve","maskBlur","maskOutset","extras","adapterModes"
  ]
  private static func fields(_ data: Data) throws -> [String:Any] {
    guard data.count <= 512_000, let values = try JSONSerialization.jsonObject(with:data) as? [String:Any]
    else { throw CocoaError(.fileReadCorruptFile) }
    return values.filter { keys.contains($0.key) }
  }

  init(_ flow: Workflow, name: String, keepSeed: Bool = true) throws {
    self.name = name
    model = flow.model
    guard let object = try JSONSerialization.jsonObject(with:JSONEncoder().encode(flow)) as? [String:Any]
      else { throw CocoaError(.fileWriteUnknown) }
    var values = object.filter { Self.keys.contains($0.key) }
    if !keepSeed { values["seed"] = nil; values["seedSequence"] = nil }
    settings = try JSONSerialization.data(withJSONObject:values,options:.sortedKeys)
    guard settings.count <= 512_000 else { throw CocoaError(.fileWriteUnknown) }
  }

  func applying(to current: Workflow, checkpoint: Checkpoint, includeNegative: Bool = false) throws -> Workflow {
    guard model == checkpoint.file else { throw CocoaError(.fileReadCorruptFile) }
    var base = current
    base.select(checkpoint)
    base.controlImage = current.controlImage
    base.depthImage = current.depthImage
    base.depthDisabled = current.depthDisabled
    let data = try JSONEncoder().encode(base)
    guard var values = try JSONSerialization.jsonObject(with:data) as? [String:Any] else {
      throw CocoaError(.fileReadCorruptFile)
    }
    var updates = try Self.fields(settings)
    let external = updates["mode"] == nil
    if !external && updates["seed"] != nil && updates["seedSequence"] == nil { values["seedSequence"] = nil }
    if external, checkpoint.modes.contains(current.mode) {
      updates["mode"] = current.mode.rawValue
      updates["soundtrack"] = current.soundtrack
    }
    values.merge(updates) { _, new in new }
    var next = try JSONDecoder().decode(Workflow.self,from:JSONSerialization.data(withJSONObject:values))
    if external, checkpoint.kind == "ref2va",
      let weight = next.adapters?.removeValue(forKey:Workflow.turboFile) {
      next.turbo = true
      next.turboWeight = weight
    }
    if includeNegative, let negative { next.negative = negative }
    guard next.validParameters, next.checkpoint.modes.contains(next.mode),
      next.mode == .still || next.frameChoices.contains(next.frames)
    else { throw CocoaError(.fileReadCorruptFile) }
    return next
  }

  static func community(_ data: Data) throws -> [Preset] {
    guard data.count <= 4_000_000,
      let rows = try JSONSerialization.jsonObject(with:data) as? [[String:Any]] else {
      throw CocoaError(.fileReadCorruptFile)
    }
    return rows.compactMap { try? imported($0,community:true) }
  }

  // ConfigurationZoo uses arrays of named specifications. Scripts and the CLI
  // also accept the unwrapped JSGenerationConfiguration dictionary.
  static func exchange(_ data:Data) throws -> [Preset] {
    guard data.count <= 4_000_000 else { throw CocoaError(.fileReadTooLarge) }
    let payload = try JSONSerialization.jsonObject(with:data)
    if let row = payload as? [String:Any] { return [try imported(row)] }
    guard let rows = payload as? [[String:Any]], (1...512).contains(rows.count) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    return try rows.map { try imported($0) }
  }

  static func exportSettings(_ flow:Workflow,named name:String? = nil) throws -> Data {
    guard validFile(flow.model), flow.validParameters else { throw CocoaError(.fileWriteUnknown) }
    var c = try flow.engineSettings()
    c["model"] = flow.model
    c["width"] = flow.width
    c["height"] = flow.height
    c["steps"] = flow.steps
    c["seed"] = flow.seed
    c["batchCount"] = flow.repetitions ?? 1
    c["batchSize"] = 1
    if flow.mode != .still { c["numFrames"] = flow.frames }
    if let guidance = flow.guidance { c["guidanceScale"] = guidance }
    if flow.checkpoint.kind == "avatar" { c["guidanceScale"] = 1 }
    c["strength"] = flow.fixedStrength ? 1 : flow.strength ?? 1
    for (key,tile) in [("decoding",flow.decodeGeometry),("diffusion",flow.diffusionGeometry)] {
      if let tile {
        c[key+"TileWidth"] = tile.width
        c[key+"TileHeight"] = tile.height
        c[key+"TileOverlap"] = tile.overlap
      }
    }
    c["maskBlur"] = flow.maskBlur
    c["maskBlurOutset"] = flow.maskOutset
    c["preserveOriginalAfterInpaint"] = flow.preserve
    if c["loras"] == nil { c["loras"] = [] }
    if c["controls"] == nil { c["controls"] = [] }
    let payload:Any
    if let name { payload = [["configuration":c,"name":name]] }
    else { payload = c }
    let result = try JSONSerialization.data(withJSONObject:payload,options:[.prettyPrinted,.sortedKeys])
    guard result.count <= 800_000 else { throw CocoaError(.fileWriteUnknown) }
    return result
  }

  private struct Adapter:Decodable {
    let file:String
    let weight:Double
    var mode:String?
  }

  private struct Guide:Decodable {
    let file:String
    let weight:Double
    var guidanceStart,guidanceEnd,downSamplingRate:Double?
    var noPrompt,globalAveragePooling:Bool?
    var controlImportance,inputOverride:String?
    var targetBlocks:[String]?
  }

  private static func imported(_ row:[String:Any],community:Bool = false) throws -> Preset {
    let invalid = CocoaError(.fileReadCorruptFile)
    let c:[String:Any]
    if let nested = row["configuration"] {
      guard let value = nested as? [String:Any] else { throw invalid }
      c = value
    } else { c = row }
    guard let model = c["model"] as? String, validFile(model),
      c["steps"] != nil || c["sampler"] != nil || c["width"] != nil else { throw invalid }
    let name = row["name"] as? String ?? model
    guard !name.isEmpty, name.utf8.count <= 1024, (row["negative"] as? String)?.utf8.count ?? 0 <= 128_000 else {
      throw invalid
    }
    let decoder = JSONDecoder()
    func read<T:Decodable>(_ key:String) throws -> T? {
      guard let value = c[key], !(value is NSNull) else { return nil }
      return try decoder.decode(T.self,from:JSONSerialization.data(withJSONObject:value,options:.fragmentsAllowed))
    }
    var w = Workflow()
    w.checkpoint.file = model
    w.turbo = false
    w.adapters = [:]
    w.adapterModes = [:]
    w.controls = [:]
    w.controlSettings = [:]
    let loras:[Adapter] = try read("loras") ?? []
    let controls:[Guide] = try read("controls") ?? []
    guard loras.count <= 128, controls.count <= 128 else { throw invalid }
    for entry in loras {
      guard validFile(entry.file),w.adapters?[entry.file] == nil else { throw invalid }
      w.adapters?[entry.file] = entry.weight
      w.adapterModes?[entry.file] = entry.mode
    }
    for entry in controls {
      guard validFile(entry.file),w.controls?[entry.file] == nil,
        let priority = ControlSettings.Priority(rawValue:entry.controlImportance?.lowercased() ?? "balanced")
      else { throw invalid }
      var guide = ControlSettings()
      guide.start = entry.guidanceStart ?? 0
      guide.end = entry.guidanceEnd ?? 1
      guide.priority = priority
      guide.noPrompt = entry.noPrompt
      guide.pooling = entry.globalAveragePooling ?? false
      guide.downsampling = entry.downSamplingRate ?? 1
      guide.input = entry.inputOverride?.lowercased() ?? ""
      guide.originalTargets = entry.targetBlocks
      guide.blocks = entry.targetBlocks?.joined(separator:", ") ?? ""
      w.controls?[entry.file] = entry.weight
      w.controlSettings?[entry.file] = guide
    }
    w.sampler = try read("sampler")
    w.guidance = try read("guidanceScale")
    w.strength = try read("strength")
    w.dynamicShift = try read("resolutionDependentShift")
    w.shift = try read("shift")
    w.tiles = try read("tiledDecoding")
    w.diffusionTiles = try read("tiledDiffusion")
    func geometry(_ key:String,_ enabled:Bool?) throws -> Workflow.TileGeometry? {
      let width:Int? = try read(key+"TileWidth")
      let height:Int? = try read(key+"TileHeight")
      let overlap:Int? = try read(key+"TileOverlap")
      if width == nil && height == nil && overlap == nil { return nil }
      if enabled != true && width == 0 && height == 0 { return nil }
      guard let width,let height,let overlap else { throw invalid }
      return .init(width:width,height:height,overlap:overlap)
    }
    w.decodeGeometry = try geometry("decoding",w.tiles)
    w.diffusionGeometry = try geometry("diffusion",w.diffusionTiles)
    w.maskBlur = try read("maskBlur")
    w.maskOutset = try read("maskBlurOutset")
    w.preserve = try read("preserveOriginalAfterInpaint")
    w.upscaler = try read("upscaler")
    if w.upscaler == "" { w.upscaler = nil }
    let factor:Int = try read("upscalerScaleFactor") ?? 0
    w.upscaleFactor = factor == 0 ? nil : factor
    if let file:String = try read("faceRestoration"), !file.isEmpty {
      guard file == Workflow.restorationFiles[0] else { throw invalid }
      w.restoreFace = true
    }
    var extras = try decoder.decode(EngineOptions.self,from:JSONSerialization.data(withJSONObject:c))
    if extras.refinerModel == "" { extras.refinerModel = nil }
    if extras.hiresFix != true {
      if extras.hiresFixWidth == 0 { extras.hiresFixWidth = nil }
      if extras.hiresFixHeight == 0 { extras.hiresFixHeight = nil }
    }
    w.extras = extras
    let steps:Int? = try read("steps")
    let frames:Int? = try read("numFrames")
    let seed:Int? = try read("seed")
    let width:Int? = try read("width")
    let height:Int? = try read("height")
    let batch:Int = try read("batchSize") ?? 1
    guard batch == 1, frames.map({ (1...362).contains($0) }) != false else { throw invalid }
    if let steps { w.steps = steps }
    if let frames { w.frames = frames }
    if let width { w.width = width }
    if let height { w.height = height }
    if let seed,seed != -1 { w.seed = seed }
    w.repetitions = try read("batchCount")
    guard w.validParameters else { throw invalid }
    var preset = try Preset(w,name:name,keepSeed:false)
    var values = try fields(preset.settings)
    values["mode"] = nil
    values["soundtrack"] = nil
    values["steps"] = steps
    values["width"] = width
    values["height"] = height
    values["frames"] = frames
    if !community, let seed,seed != -1 { values["seed"] = seed }
    preset.settings = try JSONSerialization.data(withJSONObject:values,options:.sortedKeys)
    guard preset.settings.count <= 512_000 else { throw invalid }
    preset.negative = row["negative"] as? String
    let recognized:Set<String> = ["model","width","height","numFrames","steps","seed","sampler",
      "batchCount","batchSize","guidanceScale","strength","shift","resolutionDependentShift",
      "loras","controls","maskBlur","maskBlurOutset","preserveOriginalAfterInpaint","tiledDecoding",
      "tiledDiffusion","decodingTileWidth","decodingTileHeight","decodingTileOverlap","diffusionTileWidth",
      "diffusionTileHeight","diffusionTileOverlap","upscaler","upscalerScaleFactor","faceRestoration","id"]
    let optionKeys = try JSONSerialization.jsonObject(with:JSONEncoder().encode(extras)) as? [String:Any] ?? [:]
    let omitted = Set(c.keys).subtracting(recognized).subtracting(optionKeys.keys)
    if !omitted.isEmpty { preset.omitted = omitted.sorted() }
    return preset
  }

  static func validFile(_ file: String) -> Bool {
    file.hasSuffix(".ckpt") && !file.hasPrefix(".") && !file.contains("/") && !file.contains("\0")
  }
}

// Typed options only, never pass arbitrary keys from downloaded or imported JSON to the CLI.
struct EngineOptions: Codable, Equatable {
  var refinerModel: String?
  var refinerStart, shiftForAudio, guidanceEmbed, hiresFixStrength: Double?
  var seedMode, clipSkip, fps, hiresFixWidth, hiresFixHeight: UInt16?
  var speedUpWithGuidanceEmbed, zeroNegativePrompt, hiresFix, teaCache, t5TextEncoder: Bool?
  var snapback, expandPromptToJson: Bool?
  var aestheticScore, negativeAestheticScore, stochasticSamplingGamma, sharpness: Double?
  var teaCacheStart, teaCacheEnd, teaCacheMaxSkipSteps, causalInference, causalInferencePad: Int32?
  var compressionArtifacts: String?
  var compressionArtifactsQuality, teaCacheThreshold: Double?
  var originalImageWidth, originalImageHeight, targetImageWidth, targetImageHeight: UInt16?
  var negativeOriginalImageWidth, negativeOriginalImageHeight: UInt16?
  var cropLeft, cropTop:Int32?
  var imageGuidanceScale, clipWeight, guidingFrameNoise, startFrameGuidance:Double?
  var negativePromptForImagePrior, usesSolAttention, snapbackShadeMatch, cfgZeroStar:Bool?
  var motionScale, imagePriorSteps, stage2Steps:UInt32?
  var stage2Guidance, stage2Shift, solAttentionTau:Double?
  var snapbackPixelDifference, snapbackBlur, snapbackFeather:Double?
  var solAttentionStart, cfgZeroInitSteps:Int32?
  var colorCalibration:String?
  var valid: Bool {
    guard (0...1).contains(teaCacheThreshold ?? 0.06), (0...4).contains(solAttentionTau ?? 0.5),
      (0...10000).contains(teaCacheStart ?? 0), (-1...10000).contains(teaCacheEnd ?? -1),
      (0...10000).contains(teaCacheMaxSkipSteps ?? 0), (0...4096).contains(causalInference ?? 0),
      (0...4096).contains(causalInferencePad ?? 0) else { return false }
    guard (0...1000).contains(imagePriorSteps ?? 0),(0...1000).contains(stage2Steps ?? 0),
      (-1...10000).contains(solAttentionStart ?? 0),(0...10000).contains(cfgZeroInitSteps ?? 0),
      (0...65535).contains(motionScale ?? 0), (0...100).contains(compressionArtifactsQuality ?? 0),
      ["none","lab"].contains(colorCalibration ?? "none"),
      [imageGuidanceScale,stage2Guidance,startFrameGuidance,stage2Shift].compactMap({$0})
        .allSatisfy({ (0...100).contains($0) }),
      [snapbackPixelDifference,snapbackBlur,snapbackFeather].compactMap({$0})
        .allSatisfy({ (0...4096).contains($0) }) else { return false }
    return refinerModel.map(Preset.validFile) != false && (0...3).contains(seedMode ?? 0) && (1...12).contains(clipSkip ?? 1)
      && (1...120).contains(fps ?? 24) && (0...1).contains(refinerStart ?? 0)
      && (0...1).contains(hiresFixStrength ?? 0) && (0...30).contains(shiftForAudio ?? 1)
      && (0...50).contains(guidanceEmbed ?? 1)
      && [hiresFixWidth,hiresFixHeight].compactMap { $0 }.allSatisfy { (64...4096).contains($0) && $0 % 64 == 0 }
      && ["disabled","h264","h265","jpeg"].contains(compressionArtifacts ?? "disabled")
  }
}

// The same architecture check drives the inspector and the settings preview.
enum ModelSampling:String, CaseIterable {
  case cascade = "wurstchenStageC", kandinsky = "kandinsky21", svd = "svdI2v"

  func reset(_ flow:inout Workflow) {
    guard var options = flow.extras else { return }
    switch self {
    case .cascade:
      options.stage2Steps = nil
      options.stage2Guidance = nil
      options.stage2Shift = nil
    case .kandinsky:
      options.imagePriorSteps = nil
      options.clipWeight = nil
      options.negativePromptForImagePrior = nil
    case .svd:
      options.motionScale = nil
      options.guidingFrameNoise = nil
      options.startFrameGuidance = nil
    }
    flow.extras = options == EngineOptions() ? nil : options
  }

  func summary(_ options:EngineOptions) -> String {
    switch self {
    case .cascade:
      return "Etapa B · \(options.stage2Steps ?? 10) pasos · guía \((options.stage2Guidance ?? 1).formatted()) · desplazamiento \((options.stage2Shift ?? 1).formatted())"
    case .kandinsky:
      let negative = options.negativePromptForImagePrior ?? true
      return "Etapa previa · \(options.imagePriorSteps ?? 5) pasos · CLIP \((options.clipWeight ?? 1).formatted(.percent)) · " + (negative ? "con descripción negativa" : "sin descripción negativa")
    case .svd:
      return "Movimiento \((options.motionScale ?? 127)) · ruido \((options.guidingFrameNoise ?? 0.02).formatted(.percent)) · guía inicial \((options.startFrameGuidance ?? 1).formatted())"
    }
  }
}
