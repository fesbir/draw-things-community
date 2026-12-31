import Foundation
import CryptoKit

private func tensor(_ shape:String = "[2]", offsets:String = "[0,4]") -> Data {
  let header = Data("{\"blocks.47.audio_cross_attn.kv_linear.weight\":{\"shape\":\(shape),\"data_offsets\":\(offsets),\"dtype\":\"F16\"}}".utf8)
  var length = UInt64(header.count).littleEndian
  return withUnsafeBytes(of:&length) { Data($0) } + header + Data([0,0,0,0])
}

// No outgoing connections. Deliver real chunks to the URLSession delegate.
private final class Fixture: URLProtocol {
  override class func canInit(with request:URLRequest) -> Bool { true }
  override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
  override func startLoading() {
    let url = request.url!
    let key = url.lastPathComponent
    let bytes = key == "invalid" ? Data("not a tensor".utf8) : tensor()
    let headers = ["Content-Length":String(bytes.count + (key == "short" ? 1 : 0)),
      "Content-Type":key == "html" ? "text/html" : "application/octet-stream"]
    let response = HTTPURLResponse(url:url,statusCode:key == "partial" ? 206 : 200,
      httpVersion:"HTTP/1.1",headerFields:headers)!
    client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
    client?.urlProtocol(self,didLoad:bytes.prefix(8))
    if key == "suspended" { return }
    client?.urlProtocol(self,didLoad:bytes.dropFirst(8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

@main struct ModelTransferChecks {
  static func main() async throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at:dir,withIntermediateDirectories:false)
    defer { try? fm.removeItem(at:dir) }
    do {
      let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try fm.createDirectory(at:dir,withIntermediateDirectories:false)
      defer { try? fm.removeItem(at:dir) }
      let file = "test.ckpt"
      let main = dir.appendingPathComponent(file), aux = dir.appendingPathComponent(file+"-tensordata")
      try Data([1]).write(to:main)
      try Data([2]).write(to:aux)
      precondition((try? AdapterStorage.move("../"+file,in:dir,restore:false)) == nil)
      try AdapterStorage.move(file,in:dir,restore:false)
      precondition(AdapterStorage.items(dir) == [file] && !fm.fileExists(atPath:aux.path))
      try fm.createSymbolicLink(at:main,withDestinationURL:aux)
      precondition((try? AdapterStorage.move(file,in:dir,restore:true)) == nil)
      try fm.removeItem(at:main)
      try AdapterStorage.move(file,in:dir,restore:true)
      let a = try Data(contentsOf:main), b = try Data(contentsOf:aux)
      precondition(a == Data([1]) && b == Data([2]) && AdapterStorage.items(dir).isEmpty)
    }
    let url = dir.appendingPathComponent("test.safetensors")
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [Fixture.self]
    let digest = SHA256.hash(data:tensor()).map { String(format:"%02x",$0) }.joined()
    for invalid in ["http://example.invalid/file","file:///tmp/file","https://u:p@example.invalid/f",
      "https://example.invalid/f#fragment",""] {
      precondition((try? ModelTransfer(address:invalid,digest:"")) == nil)
    }
    precondition((try? ModelTransfer(address:"https://example.invalid",digest:"invalid")) == nil)
    for bytes in [tensor("[4]"),tensor("[2]",offsets:"[2,6]"),tensor("[-2]"),
      tensor("[9223372036854775807,8]"),Data(repeating:255,count:12),tensor()+Data([0])] {
      try bytes.write(to:url)
      precondition((try? ModelTransfer.validate(url)) == nil)
    }
    try fm.removeItem(at:url)
    let failures: [String:ModelTransferError] = ["partial":.response,"short":.incomplete,
      "html":.response,"invalid":.format,"mismatch":.mismatch]
    for (key,expected) in failures {
      let job = try ModelTransfer(address:"https://example.invalid/"+key,
        digest:key == "mismatch" ? String(repeating:"0",count:64) : "")
      do {
        _ = try await job.download(to:url,configuration:config) { _,_ in }
        preconditionFailure("Accepted invalid response")
      } catch let error as ModelTransferError { precondition(error == expected) }
      let files = try fm.contentsOfDirectory(atPath:dir.path)
      precondition(files.isEmpty)
    }
    let slow = try ModelTransfer(address:"https://example.invalid/suspended",digest:"")
    for delay in [UInt64(0),50_000_000] {
      let job = Task { try await slow.download(to:url,configuration:config) { _,_ in } }
      if delay > 0 { try await Task.sleep(nanoseconds:delay) }
      job.cancel()
      do { _ = try await job.value; preconditionFailure("Cancellation ignored") }
      catch is CancellationError {}
      catch let error as URLError { precondition(error.code == .cancelled) }
      let files = try fm.contentsOfDirectory(atPath:dir.path)
      precondition(files.isEmpty)
    }
    let valid = try ModelTransfer(address:"https://example.invalid/test.safetensors?signature=sample",
      digest:digest.uppercased())
    precondition(valid.filename == "test.safetensors")
    let receipt = try await valid.download(to:url,configuration:config) { _,_ in }
    let contents = try Data(contentsOf:url)
    precondition(receipt.digest == digest && receipt.bytes == contents.count && contents == tensor())
    do {
      _ = try await valid.download(to:url,configuration:config) { _,_ in }
      preconditionFailure("Overwrote existing file")
    } catch ModelTransferError.exists {}
    var plan = ImportPlan()
    plan.source = url
    if let executable = CommandLine.arguments.dropFirst().first {
      let models = dir.appendingPathComponent("Models")
      try fm.createDirectory(at:models,withIntermediateDirectories:false)
      let process = Process(), output = Pipe()
      process.executableURL = URL(fileURLWithPath:executable)
      process.arguments = ["--workspace-import"] + (try plan.arguments(directory:models,inspect:true))
      process.standardOutput = output
      process.standardError = output
      try process.run()
      let report = String(decoding:output.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
      process.waitUntilExit()
      let written = try fm.contentsOfDirectory(atPath:models.path)
      guard process.terminationStatus == 0, report.contains("Dry run: no files written."),
        report.lowercased().contains("longcat"), written.isEmpty else {
        print(report.prefix(800),written)
        exit(1)
      }
      print("CLI detected synthetic LongCat signature without writing models")
    }
    let first = try plan.stamps()
    try (tensor()+Data([1])).write(to:url)
    let second = try plan.stamps()
    precondition(first != second)
    print("HTTPS, digest, tensor ranges, incomplete transfers, cancellation, cleanup, collision and import stamps OK")
  }
}
