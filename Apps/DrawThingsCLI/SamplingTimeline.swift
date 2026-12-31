/// The first callback starts an interval. The terminal callback closes the final step.
/// Avoid charging preparation, decoding or a different pass to the sampler.
public struct SamplingTimeline {
  private var last: (pass: Int, index: Int, time: Double)?
  public private(set) var intervals: [Double] = []
  public init() {}

  public mutating func breakSequence() { last = nil }

  @discardableResult
  public mutating func mark(pass: Int, index: Int, at time: Double) -> Double? {
    guard time.isFinite, time >= 0, pass > 0, index >= 0 else {
      breakSequence()
      return nil
    }
    defer { last = (pass, index, time) }
    guard let last, last.pass == pass, index > 0, index - 1 == last.index, time > last.time
    else { return nil }
    let duration = time - last.time
    intervals.append(duration)
    return duration
  }
}
