import Foundation
import CryptoKit

enum ComponentCheck: Equatable {
  case verified, mismatch, unknown

  static func check(_ url: URL, expected: String?, progress: (Int64) -> Void) throws -> Self {
    guard let expected, expected.count == 64, expected.allSatisfy({ $0.isHexDigit }) else { return .unknown }
    let handle = try FileHandle(forReadingFrom:url)
    defer { try? handle.close() }
    var hash = SHA256()
    var count: Int64 = 0
    while true {
      try Task.checkCancellation()
      guard let bytes = try handle.read(upToCount:4 << 20), !bytes.isEmpty else { break }
      hash.update(data:bytes)
      count += Int64(bytes.count)
      progress(count)
    }
    let actual = hash.finalize().map { String(format:"%02x",$0) }.joined()
    return actual == expected.lowercased() ? .verified : .mismatch
  }
}

struct ComponentIndex {
  var bytes: [String:Int64] = [:]
  init() {}
  init(directory: URL, files: Set<String>) {
    let fm = FileManager.default
    for file in files where !file.isEmpty && (file as NSString).lastPathComponent == file {
      let url = directory.appendingPathComponent(file)
      guard fm.isReadableFile(atPath:url.path),
        let values = try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),
        values.isRegularFile == true, let size = values.fileSize, size > 0 else { continue }
      bytes[file] = Int64(size)
    }
  }
  func missing(_ names: [String]) -> [String] {
    var seen = Set<String>()
    return names.filter { bytes[$0] == nil && seen.insert($0).inserted }
  }
}

struct ImportPlan: Equatable {
  var source: URL?
  var name = ""
  var trigger = ""
  var pixels = 0
  var encoder: URL?
  var secondEncoder: URL?
  var vae: URL?

  struct Stamp: Equatable {
    let inode: UInt64
    let size: UInt64
    let modified: Date
  }

  func stamps() throws -> [Stamp] {
    try [source,encoder,secondEncoder,vae].compactMap { $0 }.map { url in
      let attrs = try FileManager.default.attributesOfItem(atPath:url.resolvingSymlinksInPath().path)
      guard attrs[.type] as? FileAttributeType == .typeRegular,
        let inode = attrs[.systemFileNumber] as? NSNumber,
        let size = attrs[.size] as? NSNumber, size.uint64Value > 0,
        let date = attrs[.modificationDate] as? Date else { throw CocoaError(.fileReadCorruptFile) }
      return Stamp(inode:inode.uint64Value,size:size.uint64Value,modified:date)
    }
  }

  func arguments(directory: URL, inspect: Bool) throws -> [String] {
    guard let source, source.isFileURL, directory.isFileURL,
      [0,512,768,1024,1536,2048].contains(pixels),
      secondEncoder == nil || encoder != nil else { throw CocoaError(.fileReadInvalidFileName) }
    var args = ["models","import",source.path,"--models-dir",directory.path,"--offline","--no-download-missing"]
    if inspect { args.append("--dry-run") }
    if pixels > 0 { args += ["--scale",String(pixels/64)] }
    if !name.isEmpty { args.append("--name=" + name) }
    if !trigger.isEmpty { args.append("--trigger-word=" + trigger) }
    if let encoder { args += ["--text-encoder",encoder.path] }
    if let secondEncoder { args += ["--text-encoder-2",secondEncoder.path] }
    if let vae { args += ["--autoencoder",vae.path] }
    return args
  }
}

func copyFinalMedia(_ media: URL, to directory: URL) throws {
  let fm = FileManager.default
  guard directory.isFileURL, try directory.resourceValues(forKeys:[.isDirectoryKey]).isDirectory == true,
    ["mp4","png"].contains(media.pathExtension.lowercased()) else { throw CocoaError(.fileWriteUnknown) }
  let id = UUID().uuidString
  let temporary = directory.appendingPathComponent("." + id + ".partial")
  let target = directory.appendingPathComponent("Toma-" + id).appendingPathExtension(media.pathExtension)
  defer { try? fm.removeItem(at:temporary) }
  try fm.copyItem(at:media,to:temporary)
  try fm.moveItem(at:temporary,to:target)
}

// Keep the registry intact so restoring a file also restores its custom settings.
enum AdapterStorage {
  static let bin = ".VideoWorkspace-LoRA-Trash"

  static func valid(_ name:String) -> Bool {
    !name.hasPrefix(".") && !name.contains("/") && !name.utf8.contains(0) && name.hasSuffix(".ckpt")
  }

  static func kind(_ url:URL) throws -> FileAttributeType? {
    do { return try FileManager.default.attributesOfItem(atPath:url.path)[.type] as? FileAttributeType }
    catch let e as CocoaError where e.code == .fileReadNoSuchFile { return nil }
  }

  static func items(_ root:URL) -> [String] {
    let folder = root.appendingPathComponent(bin)
    guard (try? kind(folder)) == .typeDirectory,
      let files = try? FileManager.default.contentsOfDirectory(atPath:folder.path) else { return [] }
    return files.filter { valid($0) && (try? kind(folder.appendingPathComponent($0))) == .typeRegular }.sorted()
  }

  static func requireIdentical(_ name:String,from:URL,to:URL) throws {
    guard valid(name) else { throw CocoaError(.fileReadInvalidFileName) }
    for suffix in ["","-tensordata"] {
      let a = from.appendingPathComponent(name+suffix), b = to.appendingPathComponent(name+suffix)
      let origin = try kind(a), destination = try kind(b)
      if !suffix.isEmpty && origin == nil && destination == nil { continue }
      guard origin == .typeRegular, destination == .typeRegular,
        FileManager.default.contentsEqual(atPath:a.path,andPath:b.path) else {
        throw CocoaError(.fileWriteFileExists,userInfo:[NSFilePathErrorKey:b.path])
      }
    }
  }

  static func transfer(_ name:String,from:URL,to:URL,copy:Bool) throws {
    guard valid(name) else { throw CocoaError(.fileReadInvalidFileName) }
    let fm = FileManager.default
    let a = from.appendingPathComponent(name), b = to.appendingPathComponent(name)
    let extra = from.appendingPathComponent(name+"-tensordata")
    let target = to.appendingPathComponent(name+"-tensordata")
    let side = try kind(extra)
    guard try kind(a) == .typeRegular, side == nil || side == .typeRegular else { throw CocoaError(.fileReadCorruptFile) }
    guard try kind(b) == nil, try kind(target) == nil else { throw CocoaError(.fileWriteFileExists) }
    func send(_ src:URL,_ dst:URL) throws {
      if copy { try fm.copyItem(at:src,to:dst) } else { try fm.moveItem(at:src,to:dst) }
    }
    if side != nil { try send(extra,target) }
    do { try send(a,b) }
    catch {
      if side != nil {
        if copy { try fm.removeItem(at:target) } else { try fm.moveItem(at:target,to:extra) }
      }
      throw error
    }
  }

  static func move(_ name:String,in root:URL,restore:Bool) throws {
    let fd = Darwin.open(root.path,O_RDONLY | O_DIRECTORY)
    guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
    defer { Darwin.close(fd) }
    guard flock(fd,LOCK_EX | LOCK_NB) == 0 else { throw CocoaError(.fileLocking) }
    let folder = root.appendingPathComponent(bin)
    if !restore, try kind(folder) == nil {
      try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    }
    guard try kind(folder) == .typeDirectory else { throw CocoaError(.fileReadCorruptFile) }
    try transfer(name,from:restore ? folder : root,to:restore ? root : folder,copy:false)
  }
}
