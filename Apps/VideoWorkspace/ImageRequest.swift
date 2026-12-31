import Foundation
import ImageIO

// Only these settings cross from the project to the HTTP worker.
struct ImageDefaults: Codable {
  let model: String?
  let width, height, steps: Int
  let guidance: Double?
  let sampler: Int?

  init(_ flow: Workflow) {
    let still = flow.mode == .still && flow.checkpoint.kind == "image"
    model = still ? flow.model : nil
    width = still ? flow.width : 512
    height = still ? flow.height : 512
    steps = still ? flow.steps : 20
    guidance = still ? flow.guidance : nil
    sampler = still ? flow.sampler : nil
  }
}

struct ImageRequest {
  struct Invalid: Error {
    let message: String
    init(_ message:String) { self.message = message }
  }
  let flow: Workflow
  let input: Data?

  init(data:Data, imageToImage:Bool, defaults:ImageDefaults, installed:[Checkpoint],
       directory:URL) throws {
    guard var values = try JSONSerialization.jsonObject(with:data) as? [String:Any] else {
      throw Invalid("Expected a JSON object")
    }
    func take<T:Decodable>(_ keys:String...) throws -> T? {
      let present = keys.filter { values[$0] != nil }
      guard let key = present.first else { return nil }
      guard present.count == 1, let raw = values.removeValue(forKey:key),
        let bytes = try? JSONSerialization.data(withJSONObject:raw,options:.fragmentsAllowed),
        let decoded = try? JSONDecoder().decode(T.self,from:bytes)
      else { throw Invalid("Invalid or conflicting value for " + keys[0]) }
      return decoded
    }
    var next = Workflow.emptyCanvas()
    let requested: String? = try take("model","sd_model_checkpoint")
    guard let name = requested ?? defaults.model,
      let model = installed.first(where:{ $0.kind == "image" && ($0.file == name || $0.name == name) }),
      Preset.validFile(model.file) else { throw Invalid("Select an installed image model") }
    next.models = directory
    next.select(model)
    next.prompt = try take("prompt") ?? ""
    next.negative = try take("negative_prompt") ?? ""
    next.width = try take("width") ?? defaults.width
    next.height = try take("height") ?? defaults.height
    next.steps = try take("steps") ?? defaults.steps
    next.guidance = try take("cfg_scale","guidance_scale") ?? defaults.guidance
    next.shift = try take("shift")
    next.restoreFace = try take("restore_faces")
    let seed: Int = try take("seed") ?? -1
    next.seed = seed == -1 ? Int.random(in:Workflow.seedRange) : seed
    let count: Int = try take("n_iter","batch_count") ?? 1
    let batch: Int = try take("batch_size") ?? 1
    guard count == 1 && batch == 1 else { throw Invalid("Only single images are supported") }
    if let index:Int = try take("sampler_index") {
      next.sampler = index
    } else if let sampler:String = try take("sampler","sampler_name") {
      guard let index = Workflow.samplers.firstIndex(where:{ $0.caseInsensitiveCompare(sampler) == .orderedSame })
      else { throw Invalid("Unknown sampler") }
      next.sampler = index
    } else { next.sampler = defaults.sampler }
    if let skip:UInt16 = try take("clip_skip") { next.extras = EngineOptions(clipSkip:skip) }
    let strength:Double? = try take("strength","denoising_strength")
    next.strength = imageToImage ? strength ?? 0.75 : 1
    guard next.validParameters, !next.prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
      next.prompt.utf8.count <= 65536, next.negative.utf8.count <= 65536 else {
      throw Invalid("Invalid prompt, dimensions or sampling settings")
    }
    if imageToImage {
      guard let images:[String] = try take("init_images"), images.count == 1 else {
        throw Invalid("Expected one init_images entry")
      }
      let image = images[0]
      let encoded = image.hasPrefix("data:image/") ? String(image.split(separator:",",maxSplits:1).last ?? "") : image
      guard let bytes = Data(base64Encoded:encoded),
        let source = CGImageSourceCreateWithData(bytes as CFData,nil),
        CGImageSourceGetCount(source) == 1,
        let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
        properties[kCGImagePropertyPixelWidth] as? Int == next.width,
        properties[kCGImagePropertyPixelHeight] as? Int == next.height,
        let decoded = CGImageSourceCreateImageAtIndex(source,0,nil),
        decoded.width == next.width, decoded.height == next.height
      else { throw Invalid("Input must be a single image matching width and height") }
      input = bytes
    } else { input = nil }
    guard values.isEmpty else { throw Invalid("Unsupported or duplicate parameters") }
    flow = next
  }

  func arguments(in temporary:URL) throws -> [String] {
    var request = flow
    if let input {
      let url = temporary.appendingPathComponent("input.png")
      try input.write(to:url,options:.atomic)
      request.image = url
    }
    var arguments = try request.arguments(output:temporary.appendingPathComponent("output.png"))
    // Bind client text as option values even if it begins with a dash.
    for key in ["--prompt","--negative-prompt"] {
      if let i = arguments.firstIndex(of:key) {
        let text = arguments.remove(at:i+1)
        arguments[i] = key + "=" + text
      }
    }
    return arguments
  }
}
