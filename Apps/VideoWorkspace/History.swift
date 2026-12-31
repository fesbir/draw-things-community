import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

struct Revision: Identifiable, Codable {
  var id = UUID()
  var date = Date()
  var flow: Workflow
  var output: URL?
  var parent: UUID?
  var action: String?
  var initial: Bool?
  var isGeneration: Bool { output != nil && action != "Renombrado" && action != "Duplicado" }

  func duplicate(named name: String) -> Revision {
    var copy = flow
    copy.id = UUID()
    copy.name = name
    return Revision(flow:copy,output:output,action:"Duplicado")
  }

  func locatingResult(at url:URL) async throws -> Revision {
    guard let output, url.isFileURL, url.pathExtension.lowercased() == output.pathExtension.lowercased()
    else { throw CocoaError(.fileReadCorruptFile) }
    try ProjectArchive.check(url)
    switch url.pathExtension.lowercased() {
    case "png":
      guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
        CGImageSourceGetType(source) as String? == UTType.png.identifier,
        CGImageSourceCreateThumbnailAtIndex(source,0,[
          kCGImageSourceCreateThumbnailFromImageAlways:true,
          kCGImageSourceThumbnailMaxPixelSize:128] as CFDictionary) != nil
      else { throw CocoaError(.fileReadCorruptFile) }
    case "mp4":
      let asset = AVURLAsset(url:url)
      guard try await asset.load(.isPlayable), try await !asset.loadTracks(withMediaType:.video).isEmpty
      else { throw CocoaError(.fileReadCorruptFile) }
    default: throw CocoaError(.fileReadUnknown)
    }
    var repaired = self
    repaired.output = url
    return repaired
  }

  var title: String { action ?? (output == nil ? "Configuración" : "Generación") }
}

enum RevisionFilter: Int, CaseIterable {
  case edits, recent, generated
  var title: String {
    switch self {
    case .edits: return "Ediciones anteriores"
    case .recent: return "Más reciente"
    case .generated: return "Imagen generada"
    }
  }
  var symbol: String {
    switch self {
    case .edits: return "clock.arrow.circlepath"
    case .recent: return "line.diagonal"
    case .generated: return "cup.and.saucer"
    }
  }
  func heading(_ entries: [Revision]) -> String {
    let count = entries.filter { $0.initial != true }.count
    if self == .generated { return "\(count) " + (count == 1 ? "Generación" : "Generaciones") }
    return "\(count) " + (count == 1 ? "Edición" : "Ediciones")
  }
}

enum GalleryStep {
  case left, right, up, down
  static let columns = 3

  func destination(from index:Int,count:Int) -> Int? {
    guard (0..<count).contains(index) else { return nil }
    let col = index % Self.columns
    switch self {
    case .left: return col > 0 ? index - 1 : index
    case .right: return col + 1 < Self.columns && index + 1 < count ? index + 1 : index
    case .up: return index >= Self.columns ? index - Self.columns : index
    case .down:
      guard index - col + Self.columns < count else { return index }
      return min(index + Self.columns,count - 1)
    }
  }
}

struct HistoryRow: Identifiable {
  let revision: Revision
  let depth: Int
  let fork: Bool
  var id: UUID { revision.id }
}

// Newest first in storage. The tree follows each branch from its parent.
struct ProjectHistory {
  let entries: [Revision]
  init(_ versions: [Revision], project: UUID) {
    entries = versions.filter { $0.flow.id == project }
  }

  // Follow actual parents, even if neighboring records belong to another branch.
  func ancestry(of id: UUID?) -> [Revision] {
    let byID = Dictionary(entries.map { ($0.id,$0) },uniquingKeysWith:{ first,_ in first })
    var seen = Set<UUID>()
    var result: [Revision] = []
    var node = id
    while let current = node, seen.insert(current).inserted, let entry = byID[current] {
      result.append(entry)
      node = entry.parent
    }
    return result
  }

  func gallery(_ filter: RevisionFilter) -> [Revision] {
    switch filter {
    case .edits: return entries
    case .recent: return ancestry(of:entries.first?.id)
    case .generated: return entries.filter(\.isGeneration)
    }
  }

  func timeline(current: UUID?, head: UUID?) -> [Revision] {
    if entries.allSatisfy({ $0.parent == nil }) { return entries.reversed() }
    let path = ancestry(of:head ?? entries.first?.id)
    if let current, !path.contains(where:{ $0.id == current }) {
      return ancestry(of:current).reversed()
    }
    return path.reversed()
  }

  func rows(_ filter: Int) -> [HistoryRow] {
    if filter != 1 {
      return entries.filter { filter == 0 || $0.isGeneration }
        .map { HistoryRow(revision:$0,depth:0,fork:false) }
    }
    let ids = Set(entries.map(\.id))
    let children = Dictionary(grouping: entries.reversed(), by: { $0.parent })
    let roots = entries.filter { entry in entry.parent.map { !ids.contains($0) } ?? true }
    var pending = roots.map { HistoryRow(revision:$0,depth:0,fork:false) }
    var result = [HistoryRow]()
    var seen = Set<UUID>()
    while let row = pending.popLast() {
      guard seen.insert(row.id).inserted else { continue }
      result.append(row)
      let next = children[row.id] ?? []
      for child in next.reversed() {
        pending.append(HistoryRow(revision:child,depth:row.depth + (next.count > 1 ? 1 : 0),
          fork:next.count > 1))
      }
    }
    return result
  }

  func snapshot(_ flow: Workflow, after current: UUID?, output: URL?, action: String) -> Revision? {
    let parent = entries.first { $0.id == current }
    if output == nil, parent?.flow == flow { return nil }
    let result = action == "Renombrado" ? parent?.output : output
    return Revision(flow:flow,output:result,parent:parent?.id,action:action)
  }
}

struct RevisionStore {
  let folder: URL
  static var local: RevisionStore {
    let base = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
    return RevisionStore(folder:base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "VideoWorkspace")
      .appendingPathComponent("History"))
  }
  func write(_ entry: Revision) throws {
    let dir = folder.appendingPathComponent(entry.flow.id.uuidString)
    try write(entry,in:dir)
  }
  func write(_ entry:Revision,in dir:URL) throws {
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    let data = try JSONEncoder().encode(entry)
    let compressed = try (data as NSData).compressed(using:.lzfse)
    try compressed.write(to:dir.appendingPathComponent(entry.id.uuidString + ".revision"),options:.atomic)
  }
  func read() throws -> (entries:[Revision], failed:Int) {
    let fm = FileManager.default
    guard fm.fileExists(atPath:folder.path) else { return ([],0) }
    var entries = [Revision]()
    var failed = 0
    for dir in try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
      where UUID(uuidString:dir.lastPathComponent) != nil {
      let files = try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)
      for url in files where url.pathExtension == "revision" {
        do {
          let data = try NSData(contentsOf:url,options:[]).decompressed(using:.lzfse)
          let entry = try JSONDecoder().decode(Revision.self,from:data as Data)
          guard entry.id.uuidString == url.deletingPathExtension().lastPathComponent,
            entry.flow.id.uuidString == dir.lastPathComponent else { failed += 1; continue }
          entries.append(entry)
        } catch { failed += 1 }
      }
    }
    return (entries.sorted { $0.date > $1.date },failed)
  }
}

// Distinguish legacy projects with equal names without rewriting saved revisions.
struct ProjectLabels {
  private let titles:[UUID:String]

  init(_ items:[Workflow]) {
    var names = [UUID:String]()
    for (name,group) in Dictionary(grouping:items,by:\.name) where group.count > 1 {
      var length = 5
      let ids = Set(group.map(\.id))
      while length < 36 && Set(ids.map { $0.uuidString.prefix(length) }).count < ids.count { length += 1 }
      for id in ids { names[id] = name + " · " + id.uuidString.prefix(length) }
    }
    titles = names
  }

  func title(_ item:Workflow) -> String { titles[item.id] ?? item.name }
}
