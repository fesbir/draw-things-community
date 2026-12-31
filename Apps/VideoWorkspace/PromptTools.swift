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

struct PromptHistory {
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
  mutating func move(_ target:Int) -> PromptPair {
    index = max(0,min(target,items.count-1))
    return items[index]
  }
}

// Jobs are sequential so each iteration releases its engine context and telemetry handles.
struct BatchPlan {
  let base: Workflow
  let count: Int
  private(set) var dispatched = 0
  private(set) var cancelled = false
  init?(_ flow:Workflow) {
    let count = flow.repetitions ?? 1
    guard (1...32).contains(count), (0...2147483647).contains(flow.seed) else { return nil }
    self.count = count
    base = flow
  }
  mutating func cancel() { cancelled = true }
  mutating func next() -> Workflow? {
    guard !cancelled, dispatched < count else { return nil }
    var request = base
    request.seed = (base.seed + dispatched) % 2147483648
    request.repetitions = nil
    dispatched += 1
    return request
  }
}
