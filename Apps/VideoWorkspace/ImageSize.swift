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
