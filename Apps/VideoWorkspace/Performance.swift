import Darwin
import Foundation
import IOKit
import Metal

struct Sample: Identifiable {
  let id: Int
  let gpu: Int?
  let metal, footprint, rss, swap: Double?
  let pressure: Int32?
  let nonfree: Double?
  let compressed: Double?
  static let header = "seconds,step,gpu_system_pct,metal_GB,footprint_GB,rss_GB,swap_GB,pressure,mac_nonfree_GB,compressed_GB"

  private static func memory() -> (Double?,Double?) {
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:stats)/4)
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_,host) }
    let rc = withUnsafeMutablePointer(to:&stats) {
      $0.withMemoryRebound(to:integer_t.self,capacity:Int(count)) {
        host_statistics64(host,HOST_VM_INFO64,$0,&count)
      }
    }
    guard rc == KERN_SUCCESS else { return (nil,nil) }
    let page = Double(vm_kernel_page_size)
    let free = Double(stats.free_count) * page
    let total = Double(ProcessInfo.processInfo.physicalMemory)
    return ((total-free)/1e9,Double(stats.compressor_page_count)*page/1e9)
  }
  static func background(_ index: Int, device: MTLDevice?) async -> Sample {
    await Task.detached(priority:.utility) { read(index,device:device) }.value
  }

  static func read(_ index: Int, device: MTLDevice?) -> Sample {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
    let result = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    var swap = xsw_usage()
    var n = MemoryLayout.size(ofValue: swap)
    let hasSwap = sysctlbyname("vm.swapusage", &swap, &n, nil, 0) == 0
    var pressure: Int32 = 0
    n = MemoryLayout.size(ofValue: pressure)
    let hasPressure = sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &n, nil, 0) == 0
    let (nonfree,compressed) = memory()
    return Sample(id: index, gpu: utilization(),
      metal: device.map { Double($0.currentAllocatedSize) / 1e9 },
      footprint: result == KERN_SUCCESS ? Double(info.phys_footprint) / 1e9 : nil,
      rss: result == KERN_SUCCESS ? Double(info.resident_size) / 1e9 : nil,
      swap: hasSwap ? Double(swap.xsu_used) / 1e9 : nil,
      pressure: hasPressure ? pressure : nil,nonfree:nonfree,compressed:compressed)
  }

  // Optional system-wide driver counter. Never substitute a zero for unavailable data.
  private static func utilization() -> Int? {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"),
      &iterator) == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(iterator) }
    while true {
      let service = IOIteratorNext(iterator)
      guard service != 0 else { return nil }
      defer { IOObjectRelease(service) }
      if let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString,
        kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSDictionary,
        let number = stats["Device Utilization %"] as? NSNumber,
        (0...100).contains(number.intValue) { return number.intValue }
    }
  }

  var csv: String {
    let values: [Double?] = [gpu.map { Double($0) }, metal, footprint, rss, swap, pressure.map { Double($0) }, nonfree, compressed]
    return values.map { $0.map { String($0) } ?? "" }.joined(separator: ",")
  }
}
