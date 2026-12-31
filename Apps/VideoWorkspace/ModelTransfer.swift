import Foundation
import CryptoKit

enum ModelTransferError: LocalizedError, Equatable {
  case address, digest, response, space, incomplete, format, mismatch, exists, changed
  var errorDescription: String? {
    switch self {
    case .address: return "Introduce una URL HTTPS sin credenciales ni fragmentos."
    case .digest: return "El SHA-256 debe tener exactamente 64 caracteres hexadecimales."
    case .response: return "El servidor no devolvió un archivo completo por HTTPS."
    case .space: return "No hay espacio suficiente en la carpeta elegida."
    case .incomplete: return "La descarga se interrumpió antes de recibir el archivo completo."
    case .format: return "El contenido no es un archivo SafeTensors compatible o está incompleto."
    case .mismatch: return "El SHA-256 no coincide. Se descartó la descarga."
    case .exists: return "Ya existe un archivo con ese nombre. Elige otro destino."
    case .changed: return "El archivo cambió desde el análisis. Vuelve a analizarlo."
    }
  }
}

struct ModelTransfer {
  let url: URL
  let expected: String?
  var filename: String {
    let name = url.lastPathComponent
    guard url.pathExtension.lowercased() == "safetensors", !name.hasPrefix("."),
      !name.contains("/"), !name.contains("\\") else { return "modelo.safetensors" }
    return name
  }
  init(address:String, digest:String) throws {
    let text = address.trimmingCharacters(in:.whitespacesAndNewlines)
    guard let url = URL(string:text), Self.allowed(url) else { throw ModelTransferError.address }
    self.url = url
    let hash = digest.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
    guard hash.isEmpty || (hash.utf8.count == 64 && hash.allSatisfy { $0.isASCII && $0.isHexDigit })
    else { throw ModelTransferError.digest }
    expected = hash.isEmpty ? nil : hash
  }

  static func allowed(_ url:URL) -> Bool {
    url.scheme?.lowercased() == "https" && url.host?.isEmpty == false &&
      url.user == nil && url.password == nil && url.fragment == nil
  }

  // Validate ranges against the payload, not the total file (which includes the header).
  static func validate(_ file:URL) throws {
    let handle = try FileHandle(forReadingFrom:file)
    defer { try? handle.close() }
    let size = try handle.seekToEnd()
    try handle.seek(toOffset:0)
    guard let prefix = try handle.read(upToCount:8), prefix.count == 8 else { throw ModelTransferError.format }
    let length = prefix.withUnsafeBytes { UInt64(littleEndian:$0.loadUnaligned(as:UInt64.self)) }
    guard length > 0, length < 10 * 1024 * 1024, size > 8 + length,
      let header = try handle.read(upToCount:Int(length)), header.count == length, header.first == 123,
      var entries = try? JSONSerialization.jsonObject(with:header) as? [String:Any]
    else { throw ModelTransferError.format }
    entries.removeValue(forKey:"__metadata__")
    var ranges = [Range<Int>]()
    var floating = false
    let widths = ["BOOL":1,"U8":1,"I8":1,"F8_E4M3":1,"F8_E5M2":1,
      "F16":2,"BF16":2,"U16":2,"I16":2,"I32":4,"U32":4,"F32":4,"I64":8,"U64":8,"F64":8]
    for entry in entries.values {
      try Task.checkCancellation()
      guard let row = entry as? [String:Any], let dtype = row["dtype"] as? String,
        var bytes = widths[dtype], let shape = row["shape"] as? [Int],
        let offsets = row["data_offsets"] as? [Int], offsets.count == 2,
        offsets[0] >= 0, offsets[1] >= offsets[0], UInt64(offsets[1]) <= size-8-length
      else { throw ModelTransferError.format }
      for dimension in shape.reversed() {
        let product = bytes.multipliedReportingOverflow(by:dimension)
        guard dimension >= 0, !product.overflow else { throw ModelTransferError.format }
        bytes = product.partialValue
      }
      guard offsets[1]-offsets[0] == bytes else { throw ModelTransferError.format }
      if bytes > 0 {
        ranges.append(offsets[0]..<offsets[1])
        if dtype.hasPrefix("F") || dtype == "BF16" { floating = true }
      }
    }
    var end = 0
    for range in ranges.sorted(by:{ $0.lowerBound < $1.lowerBound }) {
      guard range.lowerBound == end else { throw ModelTransferError.format }
      end = range.upperBound
    }
    guard floating, UInt64(end) == size-8-length else { throw ModelTransferError.format }
  }

  struct Receipt {
    let file:URL
    let digest:String
    let bytes:Int64
  }

  func download(to destination:URL, configuration:URLSessionConfiguration = .ephemeral,
    progress:@escaping @Sendable (Int64,Int64) -> Void) async throws -> Receipt {
    let fm = FileManager.default
    guard destination.isFileURL, destination.pathExtension.lowercased() == "safetensors"
    else { throw ModelTransferError.format }
    guard !fm.fileExists(atPath:destination.path) else { throw ModelTransferError.exists }
    let parent = destination.deletingLastPathComponent()
    let temp = parent.appendingPathComponent(".\(UUID().uuidString).partial")
    guard fm.createFile(atPath:temp.path,contents:nil,attributes:[.posixPermissions:0o600])
    else { throw CocoaError(.fileWriteNoPermission) }
    defer { try? fm.removeItem(at:temp) }
    let handle = try FileHandle(forWritingTo:temp)
    defer { try? handle.close() }
    let writer = ModelStream(handle:handle,folder:parent,progress:progress)
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    let session = URLSession(configuration:configuration,delegate:writer,delegateQueue:nil)
    defer { session.invalidateAndCancel() }
    var request = URLRequest(url:url)
    request.setValue("identity",forHTTPHeaderField:"Accept-Encoding")
    try Task.checkCancellation()
    let task = session.dataTask(with:request)
    let receipt = try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        writer.begin(task,continuation)
      }
    } onCancel: { writer.cancel(task) }
    try Task.checkCancellation()
    try handle.close()
    if let expected, receipt.digest != expected { throw ModelTransferError.mismatch }
    try Self.validate(temp)
    try Task.checkCancellation()
    try fm.moveItem(at:temp,to:destination)
    return Receipt(file:destination,digest:receipt.digest,bytes:receipt.bytes)
  }
}

// URLSession serializes the callbacks. Keep a single incremental digest and write each chunk to disk.
private final class ModelStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  typealias Result = (digest:String,bytes:Int64)
  private let file:FileHandle
  private let folder:URL
  private let progress:@Sendable (Int64,Int64) -> Void
  private var continuation:CheckedContinuation<Result,Error>?
  private var failure:Error?
  private var hasher = SHA256()
  private var received:Int64 = 0
  private var length:Int64 = -1
  private var last = 0.0

  init(handle:FileHandle,folder:URL,progress:@escaping @Sendable (Int64,Int64) -> Void) {
    self.file = handle
    self.folder = folder
    self.progress = progress
  }
  private let lock = NSLock()
  private var cancelled = false
  func cancel(_ task:URLSessionDataTask) {
    lock.lock()
    cancelled = true
    if continuation != nil { task.cancel() }
    lock.unlock()
  }
  func begin(_ task:URLSessionDataTask,_ callback:CheckedContinuation<Result,Error>) {
    lock.lock()
    defer { lock.unlock() }
    guard !cancelled else { callback.resume(throwing:CancellationError()); return }
    continuation = callback
    task.resume()
  }
  func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?) -> Void) {
    completionHandler(request.url.map(ModelTransfer.allowed) == true ? request : nil)
  }
  func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,
    completionHandler:@escaping (URLSession.ResponseDisposition) -> Void) {
    guard (response as? HTTPURLResponse)?.statusCode == 200, response.url.map(ModelTransfer.allowed) == true,
      response.mimeType != "text/html", response.expectedContentLength != 0
    else { failure = ModelTransferError.response; completionHandler(.cancel); return }
    length = response.expectedContentLength
    let available = try? folder.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey])
      .volumeAvailableCapacityForImportantUsage
    // Some restricted processes get zero for the system's purgeable-space estimate.
    let free = available.flatMap { $0 > 0 ? $0 : nil } ??
      (try? FileManager.default.attributesOfFileSystem(forPath:folder.path)[.systemFreeSize] as? NSNumber)?.int64Value
    if let free, length > free {
      failure = ModelTransferError.space
      completionHandler(.cancel)
      return
    }
    completionHandler(.allow)
  }
  func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive data:Data) {
    guard failure == nil else { return }
    do {
      try file.write(contentsOf:data)
      hasher.update(data:data)
      received += Int64(data.count)
      let now = ProcessInfo.processInfo.systemUptime
      if now-last >= 0.15 || received == length { progress(received,length); last = now }
    } catch { failure = error; dataTask.cancel() }
  }
  func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?) {
    lock.lock()
    defer { continuation = nil; lock.unlock() }
    if let error = failure ?? error { continuation?.resume(throwing:error); return }
    guard received > 0, length < 0 || received == length
    else { continuation?.resume(throwing:ModelTransferError.incomplete); return }
    let digest = hasher.finalize().map { String(format:"%02x",$0) }.joined()
    continuation?.resume(returning:(digest,received))
  }
}
