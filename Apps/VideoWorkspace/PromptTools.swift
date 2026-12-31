import Foundation

struct PromptPair: Equatable, Codable {
  var positive: String
  var negative: String
  var empty: Bool { positive.isEmpty && negative.isEmpty }
}

extension Workflow {
  var texts: PromptPair {
    get { PromptPair(positive:prompt,negative:negative) }
    set { prompt = newValue.positive; negative = newValue.negative }
  }
}

struct PromptStyle: Identifiable, Codable {
  var id = UUID()
  var name: String
  var texts: PromptPair
  var symbol = "text.quote"

  func apply(to input:PromptPair) -> PromptPair {
    func expand(_ template:String, _ source:String) -> String {
      template.replacingOccurrences(of:"{prompt}",with:source)
        .trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:",")))
    }
    return PromptPair(positive:expand(texts.positive,input.positive),negative:expand(texts.negative,input.negative))
  }

  static let presets: [PromptStyle] = [
    ("Cine","{prompt}, cinematic still, layered composition, practical lighting, subtle film grain","{prompt}, oversharpening, clipped highlights","film"),
    ("Fotografía analógica","{prompt}, 35mm color negative, soft daylight, candid photograph","{prompt}, digital artifacts, waxy texture","camera"),
    ("Acuarela","{prompt}, transparent watercolor washes, soft pigment edges, cold press paper","{prompt}, hard outlines, gloss","paintbrush"),
    ("Modelo 3D","{prompt}, detailed 3D render, soft studio key light, ambient occlusion","{prompt}, flat shading, mesh artifacts","cube"),
    ("Ilustración","{prompt}, editorial illustration, clean ink contours, limited color palette","{prompt}, photographic noise, lettering","pencil.tip"),
    ("Neón","{prompt}, neon reflections, magenta rim light, deep blue shadows","{prompt}, washed out colors","lightbulb"),
    ("Arcilla","{prompt}, miniature sculpted in clay, fingerprints, tabletop lighting","{prompt}, chrome, glass","hand.raised"),
    ("Monocromo","{prompt}, silver gelatin print, rich blacks, fine tonal gradation","{prompt}, saturated colors","circle.lefthalf.filled")
  ].map { PromptStyle(name:$0.0,texts:PromptPair(positive:$0.1,negative:$0.2),symbol:$0.3) }
}

struct PromptHistory: Codable {
  var valid:Bool { (1...100).contains(items.count) && items.indices.contains(index) }
  private(set) var items: [PromptPair]
  private(set) var index: Int
  init(_ initial:PromptPair) { items = [initial]; index = 0 }
  mutating func append(_ pair:PromptPair) {
    guard items[index] != pair else { return }
    items.removeSubrange((index+1)..<items.count)
    items.append(pair)
    if items.count > 100 { items.removeFirst() }
    index = items.count - 1
  }
  // Include the edit still waiting for the typing debounce when scrubbing or undoing.
  func including(_ draft:PromptPair) -> PromptHistory {
    var result = self
    result.append(draft)
    return result
  }

  mutating func move(_ target:Int) -> PromptPair {
    index = max(0,min(target,items.count-1))
    return items[index]
  }
}

struct PromptSplit {
  let available:CGFloat
  let positive:CGFloat
  var negative:CGFloat { available-positive }
  var ratio:CGFloat { positive / available }

  init(height:CGFloat,ratio:CGFloat,translation:CGFloat = 0) {
    available = max(80,height-14)
    positive = min(available-40,max(40,available*ratio+translation))
  }
}

// Jobs are sequential so each iteration releases its engine context and telemetry handles.
struct BatchPlan {
  let base: Workflow
  let seeds: [Int]
  var count: Int { seeds.count }
  private(set) var dispatched = 0
  private(set) var cancelled = false
  init?(_ flow:Workflow) {
    seeds = flow.plannedSeeds
    guard !seeds.isEmpty else { return nil }
    base = flow
  }
  mutating func cancel() { cancelled = true }
  mutating func next() -> Workflow? {
    guard !cancelled, dispatched < count else { return nil }
    var request = base
    request.seed = seeds[dispatched]
    request.repetitions = nil
    dispatched += 1
    return request
  }
}

enum PromptEncoder:String,CaseIterable,Identifiable {
  case clipL,openClipG,t5
  var id:String { rawValue }
  var title:String {
    switch self {
    case .clipL: return "CLIP-L"
    case .openClipG: return "OpenCLIP-G"
    case .t5: return "T5"
    }
  }
  var flag:String {
    switch self {
    case .clipL: return "separateClipL"
    case .openClipG: return "separateOpenClipG"
    case .t5: return "separateT5"
    }
  }
  // Match the actual overrides read by LocalImageGenerator.tokenize.
  static func supported(_ version:String?) -> [Self] {
    switch version {
    case "flux1","hunyuanVideo": return [.clipL]
    case "sd3","sd3Large": return [.clipL,.openClipG]
    case "hiDreamI1": return allCases
    default: return []
    }
  }
}

struct EncoderPrompts:Codable,Equatable {
  struct Draft:Codable,Equatable {
    var text:String
    var enabled:Bool
  }
  var clipL,openClipG,t5:Draft?
  subscript(_ encoder:PromptEncoder) -> Draft? {
    get {
      switch encoder {
      case .clipL: return clipL
      case .openClipG: return openClipG
      case .t5: return t5
      }
    }
    set {
      switch encoder {
      case .clipL: clipL = newValue
      case .openClipG: openClipG = newValue
      case .t5: t5 = newValue
      }
    }
  }
  var byteCount:Int {
    PromptEncoder.allCases.reduce(0) { $0 + (self[$1]?.text.utf8.count ?? 0) }
  }
  var valid:Bool {
    PromptEncoder.allCases.allSatisfy { (self[$0]?.text.utf8.count ?? 0) <= 256_000 }
  }
}

extension Workflow {
  mutating func setEncoder(_ key:PromptEncoder,enabled:Bool) {
    var texts = encoderPrompts ?? EncoderPrompts()
    texts[key] = .init(text:texts[key]?.text ?? prompt,enabled:enabled)
    encoderPrompts = texts
  }

  // Only the local inference request receives these texts. Settings exports use engineSettings.
  func inferenceSettings() throws -> [String:Any] {
    var settings = try engineSettings()
    for encoder in PromptEncoder.allCases {
      guard let draft = encoderPrompts?[encoder] else { continue }
      settings[encoder.flag] = draft.enabled
      if draft.enabled { settings[encoder.rawValue+"Text"] = draft.text }
    }
    return settings
  }
}
