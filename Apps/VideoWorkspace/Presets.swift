import Foundation

struct Preset: Codable, Identifiable {
  var id = UUID()
  var name: String
  var model: String
  var settings: Data
  var negative: String?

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
    var values = try Self.fields(JSONEncoder().encode(flow))
    if !keepSeed { values["seed"] = nil; values["seedSequence"] = nil }
    settings = try JSONSerialization.data(withJSONObject:values,options:.sortedKeys)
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
    if updates["seed"] != nil && updates["seedSequence"] == nil { values["seedSequence"] = nil }
    if updates["seed"] == nil, checkpoint.modes.contains(current.mode) {
      updates["mode"] = current.mode.rawValue
      updates["soundtrack"] = current.soundtrack
    }
    values.merge(updates) { _, new in new }
    var next = try JSONDecoder().decode(Workflow.self,from:JSONSerialization.data(withJSONObject:values))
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
    return rows.compactMap { row -> Preset? in
      guard let name = row["name"] as? String, let c = row["configuration"] as? [String:Any],
        let model = c["model"] as? String, validFile(model),
        let steps = c["steps"] as? Int, let sampler = c["sampler"] as? Int,
        (c["controls"] as? [Any] ?? []).isEmpty else { return nil }
      var w = Workflow()
      w.checkpoint.file = model
      w.turbo = false
      w.steps = steps
      w.sampler = sampler
      w.guidance = c["guidanceScale"] as? Double
      w.strength = c["strength"] as? Double
      w.dynamicShift = c["resolutionDependentShift"] as? Bool
      w.shift = c["shift"] as? Double
      w.tiles = c["tiledDecoding"] as? Bool
      w.diffusionTiles = c["tiledDiffusion"] as? Bool
      if let width = c["decodingTileWidth"] as? Int, let height = c["decodingTileHeight"] as? Int,
        let overlap = c["decodingTileOverlap"] as? Int {
        w.decodeGeometry = .init(width:width,height:height,overlap:overlap)
      }
      w.maskBlur = c["maskBlur"] as? Double
      w.maskOutset = c["maskBlurOutset"] as? Int
      w.preserve = c["preserveOriginalAfterInpaint"] as? Bool
      w.controls = [:]
      w.adapters = [:]
      w.adapterModes = [:]
      for item in c["loras"] as? [[String:Any]] ?? [] {
        guard let file = item["file"] as? String, let weight = item["weight"] as? Double,
          w.adapters?[file] == nil else { return nil }
        w.adapters?[file] = weight
        w.adapterModes?[file] = item["mode"] as? String
      }
      w.extras = try? JSONDecoder().decode(EngineOptions.self,from:JSONSerialization.data(withJSONObject:c))
      guard w.validParameters, var preset = try? Preset(w,name:name,keepSeed:false),
        var values = try? fields(preset.settings) else { return nil }
      values["mode"] = nil
      values["soundtrack"] = nil
      values["width"] = c["width"]
      values["height"] = c["height"]
      values["frames"] = c["numFrames"]
      guard let encoded = try? JSONSerialization.data(withJSONObject:values) else { return nil }
      preset.settings = encoded
      preset.negative = row["negative"] as? String
      return preset
    }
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
  var snapback, expandPromptToJson, separateClipL, separateOpenClipG, separateT5: Bool?
  var aestheticScore, negativeAestheticScore, stochasticSamplingGamma, sharpness: Double?
  var compressionArtifacts: String?
  var compressionArtifactsQuality, teaCacheThreshold: Double?
  var originalImageWidth, originalImageHeight, targetImageWidth, targetImageHeight: UInt16?
  var negativeOriginalImageWidth, negativeOriginalImageHeight, cropLeft, cropTop: UInt16?
  var valid: Bool {
    refinerModel.map(Preset.validFile) != false && (0...3).contains(seedMode ?? 0) && (1...12).contains(clipSkip ?? 1)
      && (1...120).contains(fps ?? 24) && (0...1).contains(refinerStart ?? 0)
      && (0...1).contains(hiresFixStrength ?? 0) && (0...30).contains(shiftForAudio ?? 1)
      && (0...50).contains(guidanceEmbed ?? 1)
      && [hiresFixWidth,hiresFixHeight].compactMap { $0 }.allSatisfy { (64...4096).contains($0) && $0 % 64 == 0 }
      && ["disabled","h264"].contains(compressionArtifacts ?? "disabled")
  }
}
