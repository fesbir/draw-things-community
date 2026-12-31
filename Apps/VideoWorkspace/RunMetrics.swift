import Foundation

struct StepClock {
  private var last: (pass:Int,index:Int,time:Double)?
  private(set) var intervals: [Double] = []
  private(set) var lines = ["seconds,event,pass,step,interval_seconds"]

  mutating func mark(_ event:String, seconds:Double, pass:Int = 0, index:Int = 0) {
    guard seconds.isFinite, seconds >= 0 else { return }
    var interval = ""
    if pass > 0 {
      if let last, last.pass == pass, last.index+1 == index, seconds > last.time {
        let delta = seconds-last.time
        intervals.append(delta)
        interval = String(delta)
      }
      last = (pass,index,seconds)
    } else { last = nil }
    lines.append("\(seconds),\(event),\(pass),\(index),\(interval)")
  }
  func save(to folder:URL) throws {
    try (lines.joined(separator:"\n")+"\n").write(to:folder.appendingPathComponent("etapas.csv"),
      atomically:true,encoding:.utf8)
  }
}

struct RunMetrics: Identifiable {
  var id: URL
  var name: String { id.lastPathComponent }
  var count = 0
  var elapsed = 0.0
  var engine: Double?
  var average: Double?
  var median: Double?
  var peakMetal: Double?
  var peakRSS: Double?
  var peakFootprint: Double?
  var peakNonfree: Double?
  var peakSwap: Double?
  var pressure: Double?
  var gpu: Double?
  var intervals: [Double] = []

  static func seconds(_ token:Substring) -> Double? {
    let parts = token.split(separator:" ")
    guard parts.count >= 2, let value = Double(parts[0]), value.isFinite, value >= 0 else { return nil }
    switch parts[1] {
    case "s": return value
    case "ms": return value/1000
    default: return nil
    }
  }

  static func read(_ folder:URL) throws -> Self {
    func content(_ name:String, tail:Bool = false) throws -> String {
      let file = folder.appendingPathComponent(name)
      let attrs = try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
      guard attrs.isRegularFile == true, attrs.isSymbolicLink == false, let size = attrs.fileSize else {
        throw CocoaError(.fileReadCorruptFile)
      }
      let handle = try FileHandle(forReadingFrom:file)
      defer { try? handle.close() }
      if tail { try handle.seek(toOffset:UInt64(max(0,size-32768))) }
      else if size > 32*1024*1024 { throw CocoaError(.fileReadTooLarge) }
      return String(decoding:try handle.readToEnd() ?? Data(),as:UTF8.self)
    }
    let rows = try content("medidas.csv").split(whereSeparator:\.isNewline)
    guard let header = rows.first else { throw CocoaError(.fileReadCorruptFile) }
    let keys = header.split(separator:",")
    let legacy = keys.contains("gpu_pct")
    guard keys.contains("seconds"),keys.contains("step"),keys.contains("pressure"),
      legacy || keys.contains("gpu_system_pct") else { throw CocoaError(.fileReadCorruptFile) }
    var result = Self(id:folder)
    var utilization = 0.0, gpuCount = 0
    func maximum(_ current:Double?,_ reading:Double?) -> Double? {
      guard let reading else { return current }
      return max(current ?? reading,reading)
    }
    for row in rows.dropFirst() {
      let fields = row.split(separator:",",omittingEmptySubsequences:false)
      func value(_ name:Substring, scale:Double = 1) -> Double? {
        guard let i = keys.firstIndex(of:name), fields.indices.contains(i),
          let number = Double(fields[i]), number.isFinite, number >= 0 else { return nil }
        return number*scale
      }
      guard fields.count == keys.count, let time = value("seconds"), time >= result.elapsed else { continue }
      result.count += 1
      result.elapsed = time
      let scale = legacy ? 1e-9 : 1
      result.peakMetal = maximum(result.peakMetal,value("metal_GB"))
      result.peakRSS = maximum(result.peakRSS,value(legacy ? "rss_bytes" : "rss_GB",scale:scale))
      result.peakFootprint = maximum(result.peakFootprint,value(legacy ? "phys_footprint_bytes" : "footprint_GB",scale:scale))
      result.peakNonfree = maximum(result.peakNonfree,value(legacy ? "mac_nonfree_bytes" : "mac_nonfree_GB",scale:scale))
      result.peakSwap = maximum(result.peakSwap,value(legacy ? "swap_MB" : "swap_GB",scale:legacy ? 1048576/1e9 : 1))
      result.pressure = maximum(result.pressure,value("pressure"))
      if let gpu = value(legacy ? "gpu_pct" : "gpu_system_pct"), gpu <= 100 {
        utilization += gpu
        gpuCount += 1
      }
    }
    guard result.count > 0 else { throw CocoaError(.fileReadCorruptFile) }
    if gpuCount > 0 { result.gpu = utilization/Double(gpuCount) }
    if let log = try? content("motor.log",tail:true) {
      for line in log.split(whereSeparator:\.isNewline) {
        if let label = line.range(of:"Total generation time (including model loading): ") {
          result.engine = seconds(line[label.upperBound...])
        } else if line.contains("Sampling step time ("), let a = line.range(of:"avg "),
          let b = line.range(of:", median "), a.upperBound <= b.lowerBound {
          result.average = seconds(line[a.upperBound..<b.lowerBound])
          result.median = seconds(line[b.upperBound...])
        }
      }
    }
    if let events = try? content("etapas.csv") {
      for line in events.split(whereSeparator:\.isNewline).dropFirst() {
        let fields = line.split(separator:",",omittingEmptySubsequences:false)
        if fields.count == 5, let seconds = Double(fields[4]), seconds.isFinite, seconds > 0 {
          result.intervals.append(seconds)
        }
      }
    }
    return result
  }
}

// Capture signposts on the callback thread. UI work may run later than the event.
final class RunClock: @unchecked Sendable {
  private let lock = NSLock()
  private let start = ProcessInfo.processInfo.systemUptime
  private var clock = StepClock()
  var elapsed: Double { ProcessInfo.processInfo.systemUptime - start }

  @discardableResult func mark(_ event:String,pass:Int = 0,index:Int = 0) -> [Double] {
    lock.lock()
    defer { lock.unlock() }
    clock.mark(event,seconds:elapsed,pass:pass,index:index)
    return clock.intervals
  }
  func save(to folder:URL) throws {
    lock.lock()
    let snapshot = clock
    lock.unlock()
    try snapshot.save(to:folder)
  }
}
