import Foundation
#if canImport(DrawThingsCLILib)
import DrawThingsCLILib
#endif

struct StepClock {
  private var timeline = SamplingTimeline()
  var intervals: [Double] { timeline.intervals }
  private(set) var lines = ["seconds,event,pass,step,interval_seconds"]

  mutating func mark(_ event:String, seconds:Double, pass:Int = 0, index:Int = 0) {
    guard seconds.isFinite, seconds >= 0 else { return }
    let interval = timeline.mark(pass:pass,index:index,at:seconds).map { String($0) } ?? ""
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
  struct Window {
    let pass, step: Int
    let start, end: Double
    var duration: Double { end - start }
    var gpu: Double?
    var pressureCount = 0
    var pressureReadings = 0
    var peakMetal, peakRSS, peakNonfree, peakCompressed: Double?
    var peakFootprint: Double?
    var swapRise: Double?
  }
  var windows: [Window] = []
  var intervals: [Double] { windows.map(\.duration) }
  var reconstructed = false
  var initialSwap: Double?
  var swapRise: Double? {
    guard let initialSwap, let peakSwap else { return nil }
    return peakSwap - initialSwap
  }
  var measuredMean: Double? {
    windows.isEmpty ? nil : intervals.reduce(0,+) / Double(windows.count)
  }
  var measuredMedian: Double? {
    let values = intervals.sorted()
    guard !values.isEmpty else { return nil }
    let m = values.count / 2
    return values.count.isMultiple(of:2) ? (values[m-1] + values[m])/2 : values[m]
  }

  private struct Reading {
    let time: Double
    let gpu, pressure, footprint, swap, metal, rss, nonfree, compressed: Double?
  }

  // Older CLI output has a timestamp and ANSI cursor movements before each progress label.
  // Only a complete run of N labels followed by its first Finishing event proves N intervals.
  private static func legacyWindows(_ log: String) -> [Window] {
    var times = [Double](), expected = 0
    var result = [Window]()
    for line in log.split(whereSeparator:\.isNewline) {
      guard line.first == "[", let bracket = line.firstIndex(of:"]"),
        let time = Double(line[..<bracket].dropFirst()), time.isFinite, time >= 0 else { continue }
      let text = line[line.index(after:bracket)...].replacingOccurrences(of:"\u{1B}[1A",with:"")
        .replacingOccurrences(of:"\u{1B}[K",with:"").trimmingCharacters(in:.whitespaces)
      if text.hasPrefix("Sampling... ") {
        let fields = text.split(separator:" ")
        guard fields.count >= 4, let step = Int(fields[1]), fields[2] == "/",
          let total = Int(fields[3]), (1...10000).contains(total), (1...total).contains(step)
        else { times.removeAll(); continue }
        if step == 1 { times.removeAll(); expected = total }
        guard total == expected, step == times.count+1, time > (times.last ?? -1)
        else { times.removeAll(); continue }
        times.append(time)
      } else if text.hasPrefix("Finishing...") {
        defer { times.removeAll() }
        guard let last = times.last, times.count == expected, time > last else { continue }
        times.append(time)
        for i in 0..<expected {
          result.append(Window(pass:0,step:i+1,start:times[i],end:times[i+1]))
        }
      } else if text.hasPrefix("Processing...") || text.hasPrefix("Starting...") || text.hasPrefix("Generated") {
        times.removeAll()
      }
    }
    return result
  }

  private mutating func correlate(_ readings:[Reading]) {
    var cursor = 0
    for i in windows.indices {
      let start = windows[i].start, end = windows[i].end
      var sum = 0.0, count = 0
      while cursor < readings.count && readings[cursor].time < end {
        let r = readings[cursor]
        cursor += 1
        guard r.time >= start else { continue }
        if let gpu = r.gpu { sum += gpu; count += 1 }
        if let pressure = r.pressure, [1,2,4].contains(pressure) {
          windows[i].pressureReadings += 1
          if pressure > 1 { windows[i].pressureCount += 1 }
        }
        if let value = r.metal { windows[i].peakMetal = max(windows[i].peakMetal ?? 0,value) }
        if let value = r.rss { windows[i].peakRSS = max(windows[i].peakRSS ?? 0,value) }
        if let value = r.nonfree { windows[i].peakNonfree = max(windows[i].peakNonfree ?? 0,value) }
        if let value = r.compressed { windows[i].peakCompressed = max(windows[i].peakCompressed ?? 0,value) }
        if let value = r.footprint { windows[i].peakFootprint = max(windows[i].peakFootprint ?? 0,value) }
        if let swap = r.swap, let initialSwap {
          windows[i].swapRise = max(windows[i].swapRise ?? 0,swap-initialSwap)
        }
      }
      if count > 0 { windows[i].gpu = sum / Double(count) }
    }
  }

  // Numeric run indices keep filenames, descriptions, settings and source URLs out of exports.
  static func csv(_ runs:[Self]) -> String {
    var rows = ["run,source,pass,step,start_s,end_s,interval_s,gpu_system_pct,pressure_elevated_samples,pressure_samples,peak_footprint_GB,swap_above_baseline_GB,peak_metal_GB,peak_rss_GB,peak_mac_nonfree_GB,peak_compressed_GB"]
    func field(_ value:Double?) -> String { value.map { String($0) } ?? "" }
    for (offset,run) in runs.enumerated() {
      for w in run.windows {
        let fields = [String(offset+1),run.reconstructed ? "log" : "events",w.pass == 0 ? "" : String(w.pass),
          String(w.step),field(w.start),field(w.end),field(w.duration),field(w.gpu),
          String(w.pressureCount),String(w.pressureReadings),field(w.peakFootprint),field(w.swapRise),
          field(w.peakMetal),field(w.peakRSS),field(w.peakNonfree),field(w.peakCompressed)]
        rows.append(fields.joined(separator:","))
      }
    }
    return rows.joined(separator:"\n")+"\n"
  }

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
    var readings: [Reading] = []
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
      let swap = value(legacy ? "swap_MB" : "swap_GB",scale:legacy ? 1048576/1e9 : 1)
      if result.count == 1 { result.initialSwap = swap }
      result.peakSwap = maximum(result.peakSwap,swap)
      let rawGPU = value(legacy ? "gpu_pct" : "gpu_system_pct")
      readings.append(Reading(time:time,gpu:rawGPU.flatMap { $0 <= 100 ? $0 : nil },pressure:value("pressure"),
        footprint:value(legacy ? "phys_footprint_bytes" : "footprint_GB",scale:scale),swap:swap,
        metal:value("metal_GB"),rss:value(legacy ? "rss_bytes" : "rss_GB",scale:scale),
        nonfree:value(legacy ? "mac_nonfree_bytes" : "mac_nonfree_GB",scale:scale),
        compressed:value("compressed_GB")))
      result.pressure = maximum(result.pressure,value("pressure"))
      if let gpu = value(legacy ? "gpu_pct" : "gpu_system_pct"), gpu <= 100 {
        utilization += gpu
        gpuCount += 1
      }
    }
    guard result.count > 0 else { throw CocoaError(.fileReadCorruptFile) }
    if gpuCount > 0 { result.gpu = utilization/Double(gpuCount) }
    if let log = try? content("motor.log",tail:true) {
      if legacy {
        result.windows = legacyWindows(log)
        result.reconstructed = !result.windows.isEmpty
      }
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
      var marks = SamplingTimeline()
      var windows = [Window]()
      for line in events.split(whereSeparator:\.isNewline).dropFirst() {
        let fields = line.split(separator:",",omittingEmptySubsequences:false)
        guard fields.count == 5, fields[1] == "sample", let end = Double(fields[0]),
          let pass = Int(fields[2]), let step = Int(fields[3])
        else { marks.breakSequence(); continue }
        if let delta = marks.mark(pass:pass,index:step,at:end),
          end-delta >= (windows.last?.end ?? 0) - 0.000001 {
          windows.append(Window(pass:pass,step:step,start:end-delta,end:end))
        }
      }
      if !windows.isEmpty { result.windows = windows; result.reconstructed = false }
    }
    result.correlate(readings)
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
