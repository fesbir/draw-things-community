#if os(macOS)
import Darwin
import Foundation
import Metal

public struct ServiceMetrics: Codable {
  public var metal, rss, footprint: Double?
  public var active = false
  public var pass = 0
  public var step = 0
  public var intervals = [Double]()
  public static let prefix = "WORKSPACE_METRICS "
}

// Each server samples its own Mach task and Metal device. No request contents cross the pipe.
public final class ServiceReporter: @unchecked Sendable {
  private let lock = NSLock()
  private let device = MTLCreateSystemDefaultDevice()
  private var data = ServiceMetrics()
  private var last: Double?
  private let timer = DispatchSource.makeTimerSource(queue:DispatchQueue(label:"workspace.server.metrics"))

  public init() {
    timer.schedule(deadline:.now(),repeating:1,leeway:.milliseconds(80))
    timer.setEventHandler { [weak self] in self?.publish() }
    timer.resume()
  }
  deinit { timer.cancel() }

  public func begin() {
    lock.lock()
    data = ServiceMetrics()
    data.active = true
    last = nil
    lock.unlock()
  }

  public func sample(pass:Int,index:Int,now:Double = ProcessInfo.processInfo.systemUptime) {
    lock.lock()
    defer { lock.unlock() }
    guard data.active else { return }
    if let last, pass == data.pass, index == data.step + 1, now > last {
      data.intervals.append(now-last)
      if data.intervals.count > 100 { data.intervals.removeFirst() }
    }
    data.pass = pass
    data.step = index
    last = now
  }

  public func end() {
    lock.lock()
    data.active = false
    lock.unlock()
    publish()
  }

  public func snapshot() -> ServiceMetrics {
    lock.lock()
    var sample = data
    lock.unlock()
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:info)/4)
    let result = withUnsafeMutablePointer(to:&info) {
      $0.withMemoryRebound(to:integer_t.self,capacity:Int(count)) {
        task_info(mach_task_self_,task_flavor_t(TASK_VM_INFO),$0,&count)
      }
    }
    if result == KERN_SUCCESS {
      sample.rss = Double(info.resident_size)/1e9
      sample.footprint = Double(info.phys_footprint)/1e9
    }
    sample.metal = device.map { Double($0.currentAllocatedSize)/1e9 }
    return sample
  }

  private func publish() {
    guard let payload = try? JSONEncoder().encode(snapshot()) else { return }
    let line = "\n" + ServiceMetrics.prefix + String(decoding:payload,as:UTF8.self) + "\n"
    try? FileHandle.standardOutput.write(contentsOf:Data(line.utf8))
  }
}
#endif
