import Foundation
import UniformTypeIdentifiers

extension Workflow {
  var media: [URL] {
    var seen = Set<URL>()
    let items = [image,video,audio,maskImage,controlImage,depthImage].compactMap { $0 } + (layers ?? []).map(\.url)
    let board = (moodboard ?? []).map(\.url) + [sketch?.image].compactMap { $0 } + (sketch?.lines ?? []).compactMap(\.clip)
    return (items + board + (strokes ?? []).compactMap(\.clip)).filter { seen.insert($0).inserted }
  }

  mutating func mapMedia(_ convert:(URL) throws -> URL) rethrows {
    image = try image.map(convert)
    video = try video.map(convert)
    audio = try audio.map(convert)
    if var guide = sketch {
      guide.image = try guide.image.map(convert)
      for i in guide.lines.indices { guide.lines[i].clip = try guide.lines[i].clip.map(convert) }
      sketch = guide
    }
    depthImage = try depthImage.map(convert)
    maskImage = try maskImage.map(convert)
    controlImage = try controlImage.map(convert)
    if var board = moodboard {
      for i in board.indices { board[i].url = try convert(board[i].url) }
      moodboard = board
    }
    if var lines = strokes {
      for i in lines.indices { lines[i].clip = try lines[i].clip.map(convert) }
      strokes = lines
    }
    if var items = layers {
      for i in items.indices { items[i].url = try convert(items[i].url) }
      layers = items
    }
  }

  func relinked(_ replacements:[URL:URL]) -> Workflow {
    var next = self
    next.mapMedia { replacements[$0] ?? $0 }
    return next
  }
}

// Keep imported cursors separate from the revision payloads. Never replace a
// generation's original prompts with a text edit made after that generation.
struct ImportedPosition: Codable {
  let active:UUID
  let head:UUID?
  let editor:PromptHistory?
  let count:Int

  func write(_ history:ProjectHistory,store:RevisionStore) throws {
    guard let project = history.entries.first?.flow.id, count == history.entries.count,
      editor?.valid != false,
      history.ancestry(of:head ?? active).contains(where:{ $0.id == active })
    else { throw CocoaError(.fileWriteUnknown) }
    let directory = store.folder.appendingPathComponent(project.uuidString)
    let data = try JSONEncoder().encode(self)
    guard data.count <= ProjectArchive.limit else { throw CocoaError(.fileWriteOutOfSpace) }
    try data.write(to:directory.appendingPathComponent("Position.json"),options:.atomic)
  }

  static func read(_ history:ProjectHistory,store:RevisionStore) -> Self? {
    guard let project = history.entries.first?.flow.id else { return nil }
    let url = store.folder.appendingPathComponent(project.uuidString).appendingPathComponent("Position.json")
    guard let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size <= ProjectArchive.limit,
      let data = try? Data(contentsOf:url), data.count <= ProjectArchive.limit,
      let value = try? JSONDecoder().decode(Self.self,from:data),
      value.count == history.entries.count, value.editor?.valid != false,
      history.ancestry(of:value.head ?? value.active).contains(where:{ $0.id == value.active })
    else { return nil }
    return value
  }
}

// A project is an ordinary directory. Its manifest uses opaque asset names,
// never file paths from the exporting Mac. Model weights stay external.
struct ProjectArchive: Codable {
  var format = 1
  var active: UUID
  var entries: [Revision]
  var head: UUID?
  var editor: PromptHistory?

  static func check(_ url: URL) throws {
    let values = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
    guard url.isFileURL, values.isRegularFile == true, values.isSymbolicLink != true else {
      throw CocoaError(.fileReadCorruptFile)
    }
  }

  static func copy(_ source: URL, to directory: URL) throws -> URL {
    try check(source)
    let ext = source.pathExtension.lowercased()
    // PNG is also the format of the local tensor decoder. Its output remains
    // portable when the helper has no access to Launch Services.
    let type = UTType(filenameExtension:ext)
    guard ext == "png" || ext == "wav" || type?.conforms(to:.image) == true ||
      type?.conforms(to:.audio) == true || type?.conforms(to:.movie) == true
    else { throw CocoaError(.fileReadUnsupportedScheme) }
    let name = UUID().uuidString + "." + ext
    try FileManager.default.copyItem(at:source,to:directory.appendingPathComponent(name))
    return URL(string:name)!
  }

  func export(to directory:URL) throws {
    let fm = FileManager.default
    guard !fm.fileExists(atPath:directory.path) else { throw CocoaError(.fileWriteFileExists) }
    let staging = directory.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString)
    try fm.createDirectory(at:staging,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:staging) }
    var mapped = [URL:URL]()
    func portable(_ url:URL) throws -> URL {
      if let value = mapped[url] { return value }
      let local = try Self.copy(url,to:staging)
      mapped[url] = local
      return local
    }
    var archive = self
    // Older readers ignore unknown stroke fields, which would remove the clipping boundary.
    archive.format = entries.contains { !$0.flow.clipFiles().isEmpty } ? 2 : 1
    if entries.contains(where:{ $0.flow.layers?.contains(where:{ $0.nativeExtent != nil }) == true }) {
      archive.format = 3
    }
    if entries.contains(where:{ $0.clip != nil }) { archive.format = 4 }
    if entries.contains(where:{ $0.flow.moodboard?.isEmpty == false }) { archive.format = 5 }
    if entries.contains(where:{ $0.flow.depthImage != nil }) { archive.format = 6 }
    if entries.contains(where:{ $0.flow.controlImageDisabled == true }) { archive.format = 7 }
    if entries.contains(where:{ $0.flow.sketch != nil }) { archive.format = 8 }
    if entries.contains(where:{ $0.flow.palette != nil }) { archive.format = 9 }
    if entries.contains(where:{ $0.flow.pose != nil }) { archive.format = 10 }
    if entries.contains(where:{ $0.flow.packedMask == true }) { archive.format = 11 }
    if entries.contains(where:{ $0.flow.hasOffsets }) { archive.format = 12 }
    for i in archive.entries.indices {
      if var frame = archive.entries[i].clip {
        frame.audio = try frame.audio.map(portable)
        archive.entries[i].clip = frame
      }
      archive.entries[i].flow.models = URL(string:"models")!
      try archive.entries[i].flow.mapMedia(portable)
      archive.entries[i].output = try archive.entries[i].output.map(portable)
    }
    let json = try JSONEncoder().encode(archive)
    guard json.count <= Self.limit else { throw CocoaError(.fileReadTooLarge) }
    try json.write(to:staging.appendingPathComponent("Project.json"),options:.atomic)
    try fm.moveItem(at:staging,to:directory)
  }

  static let limit = 128 * 1024 * 1024

  static func load(from directory:URL, models:URL, store:RevisionStore) throws -> ProjectArchive {
    let fm = FileManager.default
    let manifest = directory.appendingPathComponent("Project.json")
    try check(manifest)
    guard let bytes = try manifest.resourceValues(forKeys:[.fileSizeKey]).fileSize,
      bytes <= limit else { throw CocoaError(.fileReadTooLarge) }
    var archive = try JSONDecoder().decode(Self.self,from:Data(contentsOf:manifest))
    let ids = Set(archive.entries.map(\.id))
    guard (1...12).contains(archive.format), ids.contains(archive.active), ids.count == archive.entries.count,
      Set(archive.entries.map(\.flow.id)).count == 1 else { throw CocoaError(.fileReadCorruptFile) }
    let project = UUID()
    let newIDs = Dictionary(uniqueKeysWithValues:ids.map { ($0,UUID()) })
    let staging = store.folder.appendingPathComponent(".import-" + project.uuidString)
    let final = store.folder.appendingPathComponent(project.uuidString)
    let assets = staging.appendingPathComponent("Assets")
    try fm.createDirectory(at:assets,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:staging) }
    var mapped = [URL:URL]()
    func local(_ key:URL) throws -> URL {
      if let existing = mapped[key] { return existing }
      let name = key.absoluteString
      guard key.scheme == nil, name == key.lastPathComponent,
        UUID(uuidString:key.deletingPathExtension().lastPathComponent) != nil,
        key.pathExtension.allSatisfy({ $0.isLetter || $0.isNumber })
      else { throw CocoaError(.fileReadCorruptFile) }
      let asset = try Self.copy(directory.appendingPathComponent(name),to:assets)
      let url = final.appendingPathComponent("Assets").appendingPathComponent(asset.lastPathComponent)
      mapped[key] = url
      return url
    }
    guard archive.editor?.valid != false else { throw CocoaError(.fileReadCorruptFile) }
    if let head = archive.head {
      guard let mappedHead = newIDs[head] else { throw CocoaError(.fileReadCorruptFile) }
      archive.head = mappedHead
    }
    archive.active = newIDs[archive.active]!
    var parents = [UUID:UUID]()
    var clips = [UUID:ClipFrame]()
    var seenFrames = [UUID:Set<Int>]()
    for i in archive.entries.indices {
      var entry = archive.entries[i]
      let flow = entry.flow
      guard flow.validOffsets, !flow.hasOffsets || archive.format >= 12 else {
        throw CocoaError(.fileReadCorruptFile)
      }
      let files = (flow.modelDisabled ? [] : [flow.model]) + Array((flow.adapters ?? [:]).keys) + Array((flow.controls ?? [:]).keys)
      if flow.packedMask == true {
        guard archive.format >= 11, let mask = flow.maskImage else { throw CocoaError(.fileReadCorruptFile) }
        let localMask = try local(mask)
        _ = try NativeMask(reading:assets.appendingPathComponent(localMask.lastPathComponent))
      }
      guard flow.boardValid, flow.pose?.valid != false, archive.format >= 10 || flow.pose == nil, flow.palette?.valid != false, archive.format >= 9 || flow.palette == nil,
        archive.format >= 8 || flow.sketch == nil,
        flow.sketch?.lines.allSatisfy({ $0.mask }) != false, archive.format >= 7 || flow.controlImageDisabled != true, archive.format >= 6 || flow.depthImage == nil, archive.format >= 5 || flow.moodboard?.isEmpty != false,
        (entry.promptEdits?.count ?? 0) <= 99, (1...32).contains(flow.repetitions ?? 1), flow.effectsValid, flow.imageSize.valid,
        (1...100).contains(flow.steps), (2...257).contains(flow.frames) || flow.frameChoices.contains(flow.frames),
        Workflow.seedRange.contains(flow.seed), Workflow.samplers.indices.contains(flow.sampler ?? 0),
        files.allSatisfy({ $0.hasSuffix(".ckpt") && !$0.hasPrefix(".") && ($0 as NSString).lastPathComponent == $0 }),
        Workflow.Plane.allCases.allSatisfy({ (0...1).contains(flow[$0].opacity) }),
        (flow.layers ?? []).allSatisfy({ (0...1).contains($0.opacity) && $0.validGeometry }),
        Set((flow.layers ?? []).map(\.id)).count == (flow.layers ?? []).count,
        ((flow.strokes ?? []) + (flow.sketch?.lines ?? [])).allSatisfy({ (0...4).contains($0.width) && $0.points.allSatisfy { abs($0.x) < 100 && abs($0.y) < 100 } })
      else { throw CocoaError(.fileReadCorruptFile) }
      if var frame = entry.clip {
        guard archive.format >= 4, frame.valid, seenFrames[frame.group,default:[]].insert(frame.index).inserted,
          frame.audio.map({ $0.pathExtension.lowercased() == "wav" }) != false else { throw CocoaError(.fileReadCorruptFile) }
        if let other = clips[frame.group] {
          guard other.count == frame.count, other.audio == frame.audio, other.fps == frame.fps
          else { throw CocoaError(.fileReadCorruptFile) }
        } else { clips[frame.group] = frame }
        frame.audio = try frame.audio.map(local)
        entry.clip = frame
      }
      entry.id = newIDs[entry.id]!
      if let old = entry.parent {
        guard let parent = newIDs[old] else { throw CocoaError(.fileReadCorruptFile) }
        entry.parent = parent
        parents[entry.id] = parent
      }
      entry.flow.id = project
      entry.flow.models = models
      try entry.flow.mapMedia(local)
      entry.output = try entry.output.map(local)
      archive.entries[i] = entry
      try store.write(entry,in:staging)
    }
    var complete = Set<UUID>()
    for entry in archive.entries {
      var path = Set<UUID>(), node: UUID? = entry.id
      while let id = node, !complete.contains(id) {
        guard path.insert(id).inserted else { throw CocoaError(.fileReadCorruptFile) }
        node = parents[id]
      }
      complete.formUnion(path)
    }
    if let head = archive.head {
      let history = ProjectHistory(archive.entries,project:project)
      guard history.ancestry(of:head).contains(where:{ $0.id == archive.active })
      else { throw CocoaError(.fileReadCorruptFile) }
    }
    // The revision store sorts by date on reopening, which can differ from logical time.
    let position = ImportedPosition(active:archive.active,head:archive.head,editor:archive.editor,count:archive.entries.count)
    try JSONEncoder().encode(position).write(to:staging.appendingPathComponent("Position.json"),options:.atomic)
    try fm.moveItem(at:staging,to:final)
    return archive
  }
}

extension ProjectArchive {
  // A stored frame group and a movie file are different kinds of result.
  // Only the former has one native history address per recorded frame.
  var clipExportProblem:String? {
    var groups = [UUID:ClipFrame]()
    var indices = [UUID:Set<Int>]()
    var sizes = [UUID:ImageSize]()
    for item in entries {
      if let output = item.output, output.pathExtension.lowercased() != "png" {
        return "Guarda los archivos de vídeo con Exportar el proyecto."
      }
      guard let clip = item.clip else {
        if item.flow.mode != .still { return "Usa Exportar el proyecto para guardar los flujos de vídeo." }
        continue
      }
      guard clip.valid, item.output != nil || item.flow.hasReference,
        indices[clip.group,default:[]].insert(clip.index).inserted else {
        return "El clip tiene cuadros ausentes o repetidos."
      }
      if let other = groups[clip.group] {
        guard other.count == clip.count, other.audio == clip.audio, other.fps == clip.fps,
          sizes[clip.group] == item.flow.imageSize else {
          return "Los cuadros del clip tienen dimensiones, tiempos o pistas incompatibles."
        }
      } else {
        groups[clip.group] = clip
        sizes[clip.group] = item.flow.imageSize
      }
    }
    for (id,clip) in groups where indices[id]?.count != clip.count {
      return "Clip incompleto · \(indices[id]?.count ?? 0) de \(clip.count) cuadros."
    }
    return nil
  }
}
