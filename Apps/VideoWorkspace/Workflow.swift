import Foundation

struct Checkpoint: Codable, Identifiable, Hashable {
  var file: String
  var name: String
  var kind: String
  var id: String { file }
  var modes: [Workflow.Mode] {
    switch kind {
    case "ref2va": return [.voice, .motion, .joint, .animate]
    case "avatar": return [.voice]
    case "video": return [.animate]
    default: return [.still]
    }
  }
  static let initial = Checkpoint(file: "minimax_h3_ref2va_i4x.ckpt", name: "MiniMax H3 · 4 bits", kind: "ref2va")
}

struct Workflow: Codable, Identifiable {
  enum Mode: String, CaseIterable, Codable {
    case voice = "Imagen + audio"
    case motion = "Imagen + video"
    case joint = "Imagen + video + voz (beta)"
    case animate = "Imagen a video"
    case still = "Texto a imagen"
  }
  var id = UUID()
  var name = "Nueva toma"
  var mode = Mode.voice
  var image: URL?
  var video: URL?
  var audio: URL?
  var models = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Models")
  var prompt = ""
  var negative = ""
  var checkpoint = Checkpoint.initial
  var width = 384
  var height = 704
  var frames = 56
  var steps = 8
  var seed = 1503
  var turbo = true
  var soundtrack = true
  var model: String { checkpoint.file }
  var ready: Bool {
    guard checkpoint.modes.contains(mode), !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      (0...2147483647).contains(seed), (1...100).contains(steps),
      [width,height].allSatisfy({ (128...2048).contains($0) && $0 % 64 == 0 }) else { return false }
    if mode == .still { return true }
    guard image != nil, (2...257).contains(frames) else { return false }
    if mode == .joint { return video != nil && audio != nil && frames >= 22 }
    if mode == .motion { return video != nil && frames >= 22 }
    return mode != .voice || audio != nil
  }
  mutating func select(_ next: Checkpoint) {
    checkpoint = next
    mode = next.modes.first ?? .still
    turbo = next.kind == "ref2va"
    steps = turbo ? 8 : 20
    frames = turbo ? 56 : 49
    soundtrack = mode == .voice
  }
  func arguments(output: URL) throws -> [String] {
    guard ready, !model.isEmpty, (model as NSString).lastPathComponent == model else {
      throw CocoaError(.fileReadUnknown)
    }
    var files = [models.appendingPathComponent(model)]
    var args = ["generate", "--local", "--offline", "--no-download-missing", "--models-dir", models.path,
      "--model", model, "--width", String(width), "--height", String(height),
      "--steps", String(steps), "--seed", String(seed), "--prompt", prompt, "--output", output.path]
    if checkpoint.kind == "avatar" { args += ["--cfg", "1"] }
    if !negative.isEmpty { args += ["--negative-prompt", negative] }
    if mode != .still, let image {
      files.append(image)
      args += ["--frames", String(frames), "--strength", "1", "--image", image.path]
      if mode == .voice || mode == .joint, let audio { files.append(audio); args += ["--audio", audio.path] }
      if mode == .motion || mode == .joint, let video { files.append(video); args += ["--video", video.path] }
      if mode == .joint { args.append("--experimental-joint-references") }
      if soundtrack, let audio { files.append(audio) }
    }
    if turbo && checkpoint.kind == "ref2va" {
      let lora = "minimax_h3_ref2v_turbo_8step_v1.1_768p_bf16_externa_lora_f16.ckpt"
      files.append(models.appendingPathComponent(lora))
      let config: [String: Any] = ["guidanceScale": 1, "loras": [
        ["file": lora, "weight": 0.0625, "version": "minimax_h3"] as [String: Any]]]
      let json = try JSONSerialization.data(withJSONObject: config)
      args += ["--config-json", String(decoding: json, as: UTF8.self)]
    }
    for url in files where !url.isFileURL || !FileManager.default.isReadableFile(atPath: url.path) {
      throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
    }
    return args
  }
}
