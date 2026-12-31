import Foundation

struct Workflow: Codable, Identifiable {
  enum Mode: String, CaseIterable, Codable {
    case voice = "Imagen + audio"
    case motion = "Imagen + video"
  }
  var id = UUID()
  var name = "Nueva toma"
  var mode = Mode.voice
  var image: URL?
  var video: URL?
  var audio: URL?
  var models = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Models")
  var prompt = ""
  var large = false
  var eightBit = false
  var seed = 1503
  var soundtrack = true
  var width: Int { large ? 768 : 384 }
  var height: Int { large ? 1408 : 704 }
  var model: String { "minimax_h3_ref2va_i" + (eightBit ? "8" : "4") + "x.ckpt" }
  var ready: Bool {
    image != nil && (mode == .voice ? audio != nil : video != nil)
      && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && (0...2147483647).contains(seed)
  }
  func arguments(output: URL) throws -> [String] {
    guard ready, let image, let guide = (mode == .voice ? audio : video) else {
      throw CocoaError(.fileReadUnknown)
    }
    let lora = "minimax_h3_ref2v_turbo_8step_v1.1_768p_bf16_externa_lora_f16.ckpt"
    var files = [image, guide, models.appendingPathComponent(model), models.appendingPathComponent(lora)]
    if soundtrack, let audio { files.append(audio) }
    for url in files where !url.isFileURL || !FileManager.default.isReadableFile(atPath: url.path) {
      throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
    }
    let config: [String: Any] = ["guidanceScale": 1, "loras": [
      ["file": lora, "weight": 0.0625, "version": "minimax_h3"] as [String: Any]]]
    let json = try JSONSerialization.data(withJSONObject: config)
    return ["generate", "--local", "--offline", "--no-download-missing", "--models-dir", models.path,
      "--model", model, "--config-json", String(decoding: json, as: UTF8.self),
      "--width", String(width), "--height", String(height), "--frames", "56", "--steps", "8",
      "--seed", String(seed), "--strength", "1", "--image", image.path,
      mode == .voice ? "--audio" : "--video", guide.path, "--prompt", prompt, "--output", output.path]
  }
}
