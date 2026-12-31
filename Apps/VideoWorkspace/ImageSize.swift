import Foundation

struct ImageSize: Hashable {
  let width: Int
  let height: Int
  init(_ width: Int, _ height: Int) {
    self.width = width
    self.height = height
  }
  var label: String { "\(width)x\(height)" }
  var ratio: String {
    var a = width, b = height
    while b > 0 { (a,b) = (b,a % b) }
    guard a > 0 else { return "" }
    return "\(width/a):\(height/a)"
  }
  var valid: Bool { [width,height].allSatisfy { (128...4096).contains($0) && $0 % 64 == 0 } }
  var flipped: Self { Self(height,width) }
  static let ratios = [Self(2,3),Self(3,4),Self(4,5),Self(1,1),Self(5,4),
                       Self(4,3),Self(3,2),Self(2,1),Self(16,9),Self(9,16)]
  var aspect: Double { Double(width) / Double(max(1,height)) }
  var side: Double { sqrt(Double(max(1,width)) * Double(max(1,height))) }
  var nearestRatio: Self {
    Self.ratios.min { abs(log($0.aspect/aspect)) < abs(log($1.aspect/aspect)) } ?? Self(1,1)
  }
  var dimensionRange:ClosedRange<Double> {
    128...(max(width,height) > 2048 ? 4096 : 2048)
  }

  func changing(width horizontal:Bool, to value:Double) -> Self {
    horizontal ? Self(Self.snap(value),height) : Self(width,Self.snap(value))
  }

  static func snap(_ value: Double) -> Int {
    Int((min(4096,max(128,value))/64).rounded()) * 64
  }
  // Keep pixel count near the requested area while respecting the engine grid.
  func scaled(to side: Double) -> Self {
    if width < height { return flipped.scaled(to:side).flipped }
    // Prefer exact ratios when the nearest grid multiple is close in area.
    if Self.ratios.contains(self) {
      let units = max(1,Int((side / (self.side*64)).rounded()))
      let exact = Self(width*units*64,height*units*64)
      if exact.valid, abs(exact.side-side) <= side*0.20 { return exact }
    }
    let factor = sqrt(max(0.001,aspect))
    let bounded = min(side,4096/max(factor,1/factor))
    return Self(Self.snap(bounded*factor),Self.snap(bounded/factor))
  }

  enum Tier: String, CaseIterable {
    case small = "Pequeña", normal = "Normal", large = "Grande"
    func side(_ base: Int) -> Double {
      Double(base) * (self == .small ? 0.75 : self == .large ? 1.5 : 1)
    }
  }
  func closestTier(_ base: Int) -> Tier {
    Tier.allCases.min { abs($0.side(base)-side) < abs($1.side(base)-side) } ?? .normal
  }
}

extension Workflow {
  var imageSize: ImageSize {
    get { ImageSize(width,height) }
    set {
      guard newValue.valid else { return }
      width = newValue.width
      height = newValue.height
    }
  }
}

extension Workflow {
  var firstPass:ImageSize? {
    guard let width = extras?.hiresFixWidth, let height = extras?.hiresFixHeight else { return nil }
    return ImageSize(Int(width),Int(height))
  }

  func firstPassFits(_ size:ImageSize) -> Bool {
    size.width >= 64 && size.height >= 64 && size.width < width && size.height < height
      && size.width % 64 == 0 && size.height % 64 == 0
  }

  func suggestedPass(scale:Double = 2) -> ImageSize {
    func dimension(_ pixels:Int) -> Int {
      min(max(64,pixels-64),max(64,Int((Double(pixels)/scale/64).rounded())*64))
    }
    return ImageSize(dimension(width),dimension(height))
  }

  var passScale:String? {
    guard let size = firstPass else { return nil }
    if size.width*2 == width && size.height*2 == height { return "2" }
    if size.width*3 == width*2 && size.height*3 == height*2 { return "1.5" }
    return nil
  }

  mutating func setFirstPass(_ size:ImageSize) {
    guard firstPassFits(size) else { return }
    var options = extras ?? EngineOptions()
    options.hiresFixWidth = UInt16(size.width)
    options.hiresFixHeight = UInt16(size.height)
    options.hiresFixStrength = options.hiresFixStrength ?? 0.7
    options.hiresFix = true
    extras = options
  }

  mutating func setHighResolution(_ enabled:Bool) {
    if enabled {
      if let size = firstPass, firstPassFits(size) { setFirstPass(size) }
      else { setFirstPass(suggestedPass()) }
    } else { extras?.hiresFix = false }
  }

  var passWarning:String? {
    guard extras?.hiresFix == true else { return nil }
    if masked && mode == .still { return "La máscara utiliza otra ruta del motor. La segunda pasada puede omitirse." }
    if !fixedStrength && (strength ?? 1) < 1 {
      return "Con fuerza inferior al 100 % el motor puede omitir la segunda pasada."
    }
    guard let firstPass, firstPassFits(firstPass) else {
      return "Ambas dimensiones iniciales deben ser menores que las de salida."
    }
    if (extras?.hiresFixStrength ?? 0.7) >= 1 { return "Al 100 % el motor puede omitir la primera pasada." }
    if (extras?.hiresFixStrength ?? 0.7) == 0 { return "Al 0 % no se añade ruido en la segunda pasada." }
    return nil
  }
}
