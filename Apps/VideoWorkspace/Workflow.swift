import Foundation

struct Checkpoint: Codable, Identifiable, Hashable {
  var file: String
  var name: String
  var kind: String
  var miniMaxVideo: Bool? = nil
  var videoFamily: String?
  var fps: Double?
  var textVideo: Bool?
  var id: String { file }
  var modes: [Workflow.Mode] {
    switch kind {
    case "ref2va": return [.voice, .motion, .joint, .animate, .textVideo]
    case "avatar": return [.voice]
    case "video":
      guard textVideo == true else { return [.animate] }
      return ["wan21_1_3b","wan21_14b","hunyuanVideo"].contains(videoFamily ?? "") ? [.textVideo, .animate] : [.animate, .textVideo]
    default: return [.still]
    }
  }
  static let disabled = Checkpoint(file:"",name:"Desactivado",kind:"disabled")
  static let initial = Checkpoint(file: "minimax_h3_ref2va_i4x.ckpt", name: "MiniMax H3 · 4 bits", kind: "ref2va")
}

struct Workflow: Codable, Identifiable, Equatable {
  enum Mode: String, CaseIterable, Codable {
    case voice = "Imagen + audio"
    case motion = "Imagen + video"
    case joint = "Imagen + video + voz (beta)"
    case textVideo = "Texto a video"
    case animate = "Imagen a video"
    case still = "Texto a imagen"
  }
  var id = UUID()
  var name = "Nueva toma"
  var mode = Mode.voice
  var image: URL?
  var video: URL?
  var audio: URL?
  var motionStart: Double?
  var audioStart: Double?
  var hasOffsets: Bool { (motionStart ?? 0) != 0 || (audioStart ?? 0) != 0 }
  var validOffsets: Bool {
    [motionStart, audioStart].compactMap { $0 }.allSatisfy { $0.isFinite && $0 >= 0 }
  }
  var models = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Models")
  var prompt = ""
  var negative = ""
  var encoderPrompts:EncoderPrompts?
  var checkpoint = Checkpoint.initial
  var width = 384
  var height = 704
  var frames = 56
  var steps = 8
  enum NoiseMode: Int, Codable, CaseIterable {
    case legacy = 0, torchCPU = 1, scaleAlike = 2, nvidiaGPU = 3
    var label: String {
      switch self {
      case .legacy: return "Legacy"
      case .torchCPU: return "Compatible con Torch CPU"
      case .scaleAlike: return "Scale Alike"
      case .nvidiaGPU: return "Compatible con NVIDIA GPU"
      }
    }
  }
  enum SeedSequence: String, Codable, CaseIterable {
    case derived, incremental, fixed
    var label: String {
      switch self {
      case .derived: return "Seudoaleatoria reproducible"
      case .incremental: return "Incrementar en uno"
      case .fixed: return "Mantener la semilla"
      }
    }
    func next(_ value: UInt32) -> UInt32 {
      switch self {
      case .fixed: return value
      case .incremental: return value &+ 1
      case .derived:
        // Match xorshift in LocalImageGenerator's Scale Alike batch noise.
        var x: UInt32 = value == 0 ? 0xbad_5eed : value
        x ^= x &<< 13
        x ^= x &>> 17
        x ^= x &<< 5
        return x
      }
    }
  }
  static let seedRange = 0...Int(UInt32.max)
  var seed = 1503
  var noiseMode: NoiseMode?
  var effectiveNoiseMode: NoiseMode? {
    get { noiseMode ?? extras?.seedMode.flatMap { NoiseMode(rawValue:Int($0)) } }
    set {
      noiseMode = newValue
      extras?.seedMode = nil
    }
  }
  var seedSequence: SeedSequence? = .derived
  var sequence: SeedSequence { seedSequence ?? .incremental }
  var plannedSeeds: [Int] {
    guard let initial = UInt32(exactly:seed), (1...32).contains(repetitions ?? 1) else { return [] }
    var value = initial
    return (0..<(repetitions ?? 1)).map { _ in
      defer { value = sequence.next(value) }
      return Int(value)
    }
  }
  var repetitions: Int?
  var optimizeH3Memory: Bool?
  var h3MemoryEnabled: Bool {
    (checkpoint.kind == "ref2va" || checkpoint.miniMaxVideo == true) && optimizeH3Memory != false
  }
  var turbo = true
  var soundtrack = true
  // Optional additions keep previously saved workflows decodable.
  var guidance: Double?
  var shift: Double?
  var dynamicShift: Bool?
  var sampler: Int?
  var strength: Double?
  var turboWeight: Double?
  var extras: EngineOptions?
  var adapterModes: [String:String]?
  var adapters: [String: Double]?
  var controls: [String: Double]?
  var controlSettings: [String:ControlSettings]?
  var controlImage: URL?
  var controlImageDisabled:Bool?
  var activeControlImage:URL? { controlImageDisabled == true ? nil : controlImage }
  mutating func setControlImage(_ url:URL?) {
    controlImage = url
    controlImageDisabled = nil
  }
  struct Sketch: Codable, Equatable {
    var image:URL?
    var lines:[Stroke] = []
    var enabled = true
    var hasContent:Bool { image != nil || lines.contains { !$0.erase } }
  }
  var pose:PoseGuide?
  var hasPose:Bool { pose?.enabled == true && pose?.valid == true }
  var palette:ColorGrid?
  var hasPalette:Bool { palette?.enabled == true && palette?.valid == true }
  var sketch:Sketch?
  var activeSketch:Sketch? {
    guard let sketch, sketch.enabled && sketch.hasContent else { return nil }
    return sketch
  }
  var depthImage: URL?
  var depthDisabled: Bool?
  var activeDepth: URL? { depthDisabled == true ? nil : depthImage }
  struct Mood: Identifiable, Codable, Equatable {
    var id = UUID()
    var url:URL
    var weight:Double = 1
    var enabled = true
  }
  var moodboard:[Mood]?
  var boardValid:Bool {
    let items = moodboard ?? []
    return Set(items.map(\.id)).count == items.count &&
      items.allSatisfy { (0...2).contains($0.weight) }
  }
  var activeMoods:[Mood] { (moodboard ?? []).filter { $0.enabled && $0.weight > 0 } }
  var boardInputs:[(URL,Float)] { activeMoods.map { ($0.url,Float($0.weight)) } }
  mutating func moveMood(_ id:UUID,by step:Int) {
    guard var items = moodboard, let i = items.firstIndex(where:{ $0.id == id }),
      items.indices.contains(i+step) else { return }
    items.swapAt(i,i+step)
    moodboard = items
  }
  var tiles: Bool?
  var decodeGeometry: TileGeometry?
  var diffusionTiles: Bool?
  var diffusionGeometry: TileGeometry?
  var upscaler: String?
  var upscaleFactor: Int?
  var restoreFace: Bool?
  var preserve: Bool?
  var maskBlur: Double?
  var maskOutset: Int?
  static let restorationFiles = ["restoreformer_v1.0_f16.ckpt","parsenet_v1.0_f16.ckpt"]
  var effectFiles: [String] {
    (upscaler.map { [$0] } ?? []) + (restoreFace == true ? Self.restorationFiles : [])
  }
  struct TileGeometry: Codable, Equatable {
    var width: Int
    var height: Int
    var overlap: Int
    var valid: Bool {
      [width,height].allSatisfy { (256...2048).contains($0) && $0 % 64 == 0 } &&
        (0...min(width,height)/3).contains(overlap) && overlap % 64 == 0
    }
    static let decoding = TileGeometry(width:640,height:640,overlap:128)
    static let diffusion = TileGeometry(width:1024,height:1024,overlap:128)
  }
  var effectsValid: Bool {
    guard effectFiles.allSatisfy({ !$0.hasPrefix(".") && $0.hasSuffix(".ckpt") && ($0 as NSString).lastPathComponent == $0 }),
      [2,4].contains(upscaleFactor ?? 2), (0...64).contains(maskBlur ?? 0),
      (-64...64).contains(maskOutset ?? 0), decodeGeometry?.valid != false,
      diffusionGeometry?.valid != false else { return false }
    return true
  }
  var layers: [Layer]?
  var maskImage: URL? { didSet { if maskImage == nil { packedMask = nil } } }
  var packedMask: Bool?
  var strokes: [Stroke]?
  // Absent settings preserve the appearance of projects saved before plane controls.
  enum Plane: String, CaseIterable, Codable {
    case mask = "Máscara de generación", paint = "Trazos", base = "Imagen base"
  }
  struct PlaneSettings: Codable, Equatable {
    var visible = true
    var opacity = 1.0
  }
  var basePlane: PlaneSettings?
  var paintPlane: PlaneSettings?
  var maskPlane: PlaneSettings?
  subscript(_ plane: Plane) -> PlaneSettings {
    get {
      switch plane {
      case .base: return basePlane ?? PlaneSettings()
      case .paint: return paintPlane ?? PlaneSettings()
      case .mask: return maskPlane ?? PlaneSettings()
      }
    }
    set {
      switch plane {
      case .base: basePlane = newValue
      case .paint: paintPlane = newValue
      case .mask: maskPlane = newValue
      }
    }
  }
  func contains(_ plane: Plane) -> Bool {
    switch plane {
    case .base: return image != nil
    case .paint: return strokes?.contains { !$0.mask && !$0.erase } == true
    case .mask: return maskImage != nil || strokes?.contains { $0.mask && !$0.erase } == true
    }
  }
  var hasPaint: Bool { self[.paint].visible && self[.paint].opacity > 0 && contains(.paint) }
  var hasBase: Bool { self[.base].visible && self[.base].opacity > 0 && image != nil }
  var hasReference: Bool { hasBase || hasPaint || layers?.contains(where: { $0.visible && $0.opacity > 0 }) == true }
  var masked: Bool { mode == .still && self[.mask].visible && contains(.mask) }
  var needsComposite: Bool {
    hasPaint || masked || layers?.isEmpty == false || !hasBase || self[.base].opacity < 1
  }
  mutating func removePlane(_ plane: Plane) {
    switch plane {
    case .base: image = nil; basePlane = nil
    case .paint: strokes?.removeAll { !$0.mask }; paintPlane = nil
    case .mask: strokes?.removeAll { $0.mask }; maskImage = nil; maskPlane = nil
    }
  }
  var hasActiveControls: Bool { controls?.values.contains(where:{ $0 > 0 }) == true }
  var usesCanvas: Bool {
    if mode == .textVideo { return false }
    return mode != .still || masked || (strength ?? 1) < 1 || (hasActiveControls && activeControlImage == nil && (hasReference || (activeMoods.isEmpty && activeDepth == nil && activeSketch == nil && !hasPose && !hasPalette)))
  }
  struct Stroke: Codable, Equatable {
    var points: [CGPoint]
    var width: CGFloat
    var red: Double
    var green: Double
    var blue: Double
    var erase: Bool
    var mask: Bool
    // A selection is a shared, immutable grayscale asset, independent of the generation mask.
    var clip: URL?
  }
  struct Layer: Identifiable, Codable, Equatable {
    var id = UUID()
    var url: URL
    var visible = true
    var opacity = 1.0
    var scale: Double?
    var angle: Double?
    var x: Double?
    var y: Double?
    // Explicit size in canvas units for a native tensor. Nil preserves aspect fit.
    var nativeExtent: CGSize?
    var name:String?
    var title:String { name ?? url.lastPathComponent }

    var validGeometry:Bool {
      guard (scale ?? 1) > 0, (scale ?? 1) <= 100, abs(angle ?? 0) <= 36000,
        abs(x ?? 0) <= 1000, abs(y ?? 0) <= 1000 else { return false }
      guard let extent = nativeExtent else { return true }
      return extent.width > 0 && extent.height > 0 && extent.width <= 1000 && extent.height <= 1000
    }

    func displaySize(in canvas:CGSize,source:CGSize) -> CGSize {
      if let extent = nativeExtent {
        return CGSize(width:canvas.width*extent.width,height:canvas.height*extent.height)
      }
      guard source.width > 0, source.height > 0 else { return .zero }
      let fit = min(canvas.width/source.width,canvas.height/source.height)
      return CGSize(width:source.width*fit,height:source.height*fit)
    }

    func moved(by delta:CGSize,in canvas:CGSize) -> Self {
      guard canvas.width > 0, canvas.height > 0 else { return self }
      var layer = self
      layer.x = min(1000,max(-1000,(x ?? 0) + delta.width/canvas.width))
      layer.y = min(1000,max(-1000,(y ?? 0) + delta.height/canvas.height))
      return layer
    }
  }
  static let turboFile = "minimax_h3_ref2v_turbo_8step_v1.1_768p_bf16_externa_lora_f16.ckpt"
  static let samplers = ["DPM++ 2M Karras", "Euler a", "DDIM", "PLMS", "DPM++ SDE Karras",
    "UniPC", "LCM", "Euler a Substep", "DPM++ SDE Substep", "TCD", "Euler a Trailing",
    "DPM++ SDE Trailing", "DPM++ 2M AYS", "Euler a AYS", "DPM++ SDE AYS",
    "DPM++ 2M Trailing", "DDIM Trailing", "UniPC Trailing", "UniPC AYS", "TCD Trailing"]
  var frameChoices: [Int] {
    if checkpoint.kind == "ref2va" || checkpoint.miniMaxVideo == true {
      return Array(stride(from:mode == .motion || mode == .joint ? 22 : 5,through:362,by:17))
    }
    if checkpoint.kind == "avatar" { return Array(stride(from:5,through:257,by:4)) }
    switch checkpoint.videoFamily {
    case "wan21_1_3b", "wan21_14b", "wan22_5b", "hunyuanVideo":
      return Array(stride(from:5,through:257,by:4))
    case "ltx2", "ltx2_3":
      return Array(stride(from:9,through:257,by:8))
    default: return Array(2...257)
    }
  }
  var fixedStrength: Bool { mode == .textVideo || mode == .motion || mode == .joint || mode == .voice }
  var model: String { checkpoint.file }
  var modelDisabled: Bool { checkpoint == .disabled }
  mutating func assignUntitledName(excluding names:Set<String>) {
    let bytes = id.uuid
    var number = Int(bytes.0) * 256 + Int(bytes.1)
    while names.contains("Untitled-" + String(number)) { number += 1 }
    name = "Untitled-" + String(number)
  }

  static func emptyCanvas() -> Workflow {
    var canvas = Workflow()
    canvas.assignUntitledName(excluding:[])
    canvas.select(.disabled)
    canvas.width = 512
    canvas.height = 512
    return canvas
  }
  mutating func configureProfileI(_ model:Checkpoint) {
    guard model.file == Checkpoint.initial.file, model.kind == "ref2va" else { return }
    select(model)
    width = 768
    height = 1408
    seed = 1503
    guidance = 1
  }
  mutating func changeModel(to next: Checkpoint) {
    guard checkpoint != next else { return }
    let previousMode = mode
    let previousFrames = frames
    let previousSoundtrack = soundtrack
    let previousStrength = strength
    select(next)
    if previousMode != .still && next.modes.contains(previousMode) {
      mode = previousMode
      if frameChoices.contains(previousFrames) { frames = previousFrames }
      soundtrack = previousSoundtrack
    }
    if mode == .still { strength = previousStrength }
  }
  var validParameters: Bool {
    guard validOffsets, encoderPrompts?.valid != false, boardValid, pose?.valid != false, palette?.valid != false, (1...32).contains(repetitions ?? 1), effectsValid, extras?.valid != false,
      Self.seedRange.contains(seed), (1...100).contains(steps),
      imageSize.valid else { return false }
    guard (0...30).contains(shift ?? 1), (0...1).contains(strength ?? 1), (0...50).contains(guidance ?? 1),
      Self.samplers.indices.contains(sampler ?? 0) else { return false }
    for (file,weight) in controls ?? [:] {
      guard (0...2).contains(weight), controlSettings?[file]?.valid != false else { return false }
    }
    for (file,weight) in adapterWeights(control:false) {
      guard Preset.validFile(file), (-2...2).contains(weight),
        ["base","refiner","all"].contains(adapterModes?[file] ?? "all") else { return false }
    }
    return (controls ?? [:]).keys.allSatisfy(Preset.validFile)
  }
  var ready: Bool {
    guard !model.isEmpty, validParameters, checkpoint.modes.contains(mode),
      !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    if mode == .still { return !usesCanvas || hasReference }
    guard frameChoices.contains(frames) else { return false }
    if mode == .textVideo { return !hasActiveControls || activeControlImage != nil || activeDepth != nil || activeSketch != nil || hasPose || hasPalette || !activeMoods.isEmpty }
    guard hasReference else { return false }
    if mode == .joint { return video != nil && audio != nil && frames >= 22 }
    if mode == .motion { return video != nil && frames >= 22 }
    return mode != .voice || audio != nil
  }
  mutating func select(_ next: Checkpoint) {
    if next.file != model { encoderPrompts = nil }
    repetitions = nil
    guidance = nil
    shift = nil
    dynamicShift = nil
    sampler = nil
    noiseMode = nil
    strength = nil
    turboWeight = nil
    upscaler = nil
    upscaleFactor = nil
    restoreFace = nil
    preserve = nil
    maskBlur = nil
    maskOutset = nil
    tiles = nil
    decodeGeometry = nil
    diffusionTiles = nil
    diffusionGeometry = nil
    extras = nil
    adapterModes = nil
    adapters = nil
    controls = nil
    controlSettings = nil
    checkpoint = next
    mode = next.modes.first ?? .still
    turbo = next.kind == "ref2va"
    steps = turbo ? 8 : 20
    frames = turbo ? 56 : next.miniMaxVideo == true ? 124 : next.kind == "avatar" ? 93 : 49
    soundtrack = mode == .voice
  }
  func arguments(output: URL) throws -> [String] {
    guard ready, !model.isEmpty, (model as NSString).lastPathComponent == model else {
      throw CocoaError(.fileReadUnknown)
    }
    var files = [models.appendingPathComponent(model)]
    files += activeMoods.map(\.url)
    if hasActiveControls, let activeDepth { files.append(activeDepth) }
    if hasActiveControls, let activeControlImage { files.append(activeControlImage) }
    var args = ["generate", "--local", "--offline", "--no-download-missing", "--models-dir", models.path,
      "--model", model, "--width", String(width), "--height", String(height),
      "--steps", String(steps), "--seed", String(seed), "--prompt", prompt, "--output", output.path]
    if checkpoint.kind == "avatar" { args += ["--cfg", "1"] }
    else if let guidance { args += ["--cfg", String(guidance)] }
    if usesCanvas && image == nil { throw CocoaError(.fileReadNoSuchFile) }
    if mode == .still, let image, usesCanvas {
      let strength = strength ?? 1
      files.append(image)
      args += ["--image", image.path, "--crop", "--strength", String(strength)]
    }
    if !negative.isEmpty { args += ["--negative-prompt", negative] }
    if mode != .still {
      args += ["--frames", String(frames), "--strength", fixedStrength ? "1" : String(strength ?? 1)]
      if usesCanvas, let image {
        files.append(image)
        args += ["--image", image.path]
        if checkpoint.kind == "avatar" { args.append("--crop") }
      }
      if mode == .voice || mode == .joint, let audio { files.append(audio); args += ["--audio", audio.path] }
      if mode == .motion || mode == .joint, let video { files.append(video); args += ["--video", video.path] }
      if mode == .joint { args.append("--experimental-joint-references") }
      if soundtrack, let audio { files.append(audio) }
    }
    let config = try inferenceSettings()
    if let file = extras?.refinerModel { files.append(models.appendingPathComponent(file)) }
    files += effectFiles.map { models.appendingPathComponent($0) }
    for control in [false,true] {
      files += adapterWeights(control:control).keys.map { models.appendingPathComponent($0) }
    }
    if !config.isEmpty {
      let json = try JSONSerialization.data(withJSONObject: config, options: [.sortedKeys])
      args += ["--config-json", String(decoding: json, as: UTF8.self)]
    }
    for url in files where !url.isFileURL || !FileManager.default.isReadableFile(atPath: url.path) {
      throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
    }
    return args
  }

  // Shared by the local CLI and settings exchange. No prompts, project paths or media.
  func engineSettings() throws -> [String:Any] {
    var config = [String: Any]()
    if let extras {
      config = try JSONSerialization.jsonObject(with:JSONEncoder().encode(extras)) as? [String:Any] ?? [:]
    }
    if let effectiveNoiseMode { config["seedMode"] = effectiveNoiseMode.rawValue }
    if let sampler { config["sampler"] = sampler }
    if let shift { config["shift"] = shift }
    if let dynamicShift { config["resolutionDependentShift"] = dynamicShift }
    if let tiles { config["tiledDecoding"] = tiles }
    if let diffusionTiles { config["tiledDiffusion"] = diffusionTiles }
    for (key,geometry) in [("decoding",tiles == true ? decodeGeometry : nil),
      ("diffusion",diffusionTiles == true ? diffusionGeometry : nil)] {
      guard let geometry else { continue }
      config[key + "TileWidth"] = geometry.width
      config[key + "TileHeight"] = geometry.height
      config[key + "TileOverlap"] = geometry.overlap
    }
    if let upscaler {
      config["upscaler"] = upscaler
      config["upscalerScaleFactor"] = upscaleFactor ?? 0
    }
    if restoreFace == true { config["faceRestoration"] = Self.restorationFiles[0] }
    if mode == .still {
      if let preserve { config["preserveOriginalAfterInpaint"] = preserve }
      if let maskBlur { config["maskBlur"] = maskBlur }
      if let maskOutset { config["maskBlurOutset"] = maskOutset }
    }
    let loras = adapterWeights(control:false)
    if turbo && checkpoint.kind == "ref2va" {
      config["guidanceScale"] = guidance ?? 1
    }
    for (key, entries) in [("loras", loras), ("controls", controls ?? [:])] where !entries.isEmpty || extras != nil {
      config[key] = try entries.keys.sorted().map { file -> [String: Any] in
        guard file.hasSuffix(".ckpt"), (file as NSString).lastPathComponent == file,
          let weight = entries[file], (-2...2).contains(weight) else { throw CocoaError(.fileReadUnknown) }
        var item: [String: Any] = ["file": file, "weight": weight]
        if key == "loras" { item["mode"] = adapterModes?[file] }
        if file == Self.turboFile { item["version"] = "minimax_h3" }
        if key == "controls" {
          let settings = controlSettings?[file] ?? ControlSettings()
          item.merge(settings.parameters) { a, _ in a }
        }
        return item
      }
    }
    return config
  }
}

extension Workflow {
  mutating func setRefiner(_ file:String?) {
    guard file != extras?.refinerModel else { return }
    var settings = extras ?? EngineOptions()
    settings.refinerModel = file
    if file == nil {
      settings.refinerStart = nil
      adapterModes = nil
    } else if settings.refinerStart == nil {
      settings.refinerStart = 0.85
    }
    extras = settings == EngineOptions() ? nil : settings
  }

  mutating func setAdapterStage(_ stage:String,for file:String) {
    guard adapterWeights(control:false)[file] != nil,
      ["base","refiner","all"].contains(stage) else { return }
    if adapterModes == nil { adapterModes = [:] }
    adapterModes?[file] = stage
  }

  func adapterWeights(control: Bool) -> [String:Double] {
    if control { return controls ?? [:] }
    var result = adapters ?? [:]
    if turbo && checkpoint.kind == "ref2va" { result[Self.turboFile] = turboWeight ?? 0.0625 }
    return result
  }

  mutating func updateAdapter(control: Bool, replacing old: String?, with file: String?, weight: Double? = nil) {
    var entries = adapterWeights(control:control)
    if let old { entries[old] = nil }
    if let file {
      let value = weight ?? entries[file] ?? (file == Self.turboFile ? turboWeight ?? 0.0625 : 1)
      entries[file] = min(2,max(control ? 0 : -2,value))
    }
    if control {
      if let old, file != old { controlSettings?[old] = nil }
      controls = entries
      return
    }
    if let old, old != file { adapterModes?[old] = nil }
    if checkpoint.kind == "ref2va" {
      turbo = entries[Self.turboFile] != nil
      if let value = entries.removeValue(forKey:Self.turboFile) { turboWeight = value }
    }
    adapters = entries
  }
}

struct ControlSettings: Codable, Equatable {
  enum Priority: String, Codable, CaseIterable { case balanced, prompt, control }
  var start = 0.0
  var end = 1.0
  var priority = Priority.balanced
  var input = ""
  var pooling = false
  var downsampling = 1.0
  var blocks = ""
  var noPrompt:Bool?
  // A native target may itself contain a comma. Keep exact names until edited.
  var originalTargets:[String]?

  var valid: Bool {
    (0...1).contains(start) && (start...1).contains(end) && (1...8).contains(downsampling)
  }

  var parameters: [String:Any] {
    let targets = blocks.split(separator:",").map {
      $0.trimmingCharacters(in:.whitespacesAndNewlines)
    }.filter { !$0.isEmpty }
    let preserved = originalTargets.flatMap { $0.joined(separator:", ") == blocks ? $0 : nil }
    return ["guidanceStart":start,"guidanceEnd":end,"noPrompt":noPrompt ?? false,
      "globalAveragePooling":pooling,"downSamplingRate":downsampling,
      "controlImportance":priority.rawValue,"inputOverride":input,"targetBlocks":preserved ?? targets]
  }
}

enum ParameterNumber {
  static func parse(_ draft:String,percent:Bool,range:ClosedRange<Double>) -> Double? {
    var text = draft.trimmingCharacters(in:.whitespacesAndNewlines)
    if percent && text.hasSuffix("%") {
      text.removeLast()
      text = text.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    text = text.replacingOccurrences(of:",",with:".").replacingOccurrences(of:"−",with:"-")
    guard text.allSatisfy({ "0123456789.-+".contains($0) }),
      let number = Double(text), number.isFinite else { return nil }
    let result = percent ? number / 100 : number
    return range.contains(result) ? result : nil
  }
}
