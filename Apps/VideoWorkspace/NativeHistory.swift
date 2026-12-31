import Foundation
import SQLite3
import DrawThingsCLILib

// Bounds-checked view of the Dflat payload in column p. Slot numbers follow
// Libraries/History/Sources/*.fbs, including deprecated slots.
private struct HistoryBuffer {
  let data:Data
  let base:Int
  let table:Int
  let length:Int
  static let invalid = TrainingError("Registro de historial incompleto o incompatible.")

  private static func read<T:FixedWidthInteger>(_ bytes:Data,_ pos:Int,_ type:T.Type) throws -> T {
    guard pos >= 0, pos <= bytes.count - MemoryLayout<T>.size else { throw invalid }
    return bytes.withUnsafeBytes { T(littleEndian:$0.loadUnaligned(fromByteOffset:pos,as:T.self)) }
  }
  init(_ data:Data,at offset:Int = 0) throws {
    self.data = data
    base = offset + Int(try Self.read(data,offset,UInt32.self))
    table = base - Int(try Self.read(data,base,Int32.self))
    length = Int(try Self.read(data,table,UInt16.self))
    guard base >= 4, length >= 4, table + length <= data.count else { throw Self.invalid }
  }
  func field(_ index:Int) throws -> Int? {
    let offset = 4 + index*2
    guard offset + 2 <= length else { return nil }
    let delta = Int(try Self.read(data,table + offset,UInt16.self))
    return delta == 0 ? nil : base + delta
  }
  func value<T:FixedWidthInteger>(_ index:Int,_ fallback:T) throws -> T {
    guard let pos = try field(index) else { return fallback }
    return try Self.read(data,pos,T.self)
  }
  func byte(_ i:Int,_ defaultValue:UInt8 = 0) throws -> Int { Int(try value(i,defaultValue)) }
  func number(_ i:Int,_ d:UInt32 = 0) throws -> Int { Int(try value(i,d)) }
  func long(_ i:Int,_ d:Int64 = 0) throws -> Int64 { try value(i,d) }
  func pixels(_ i:Int,_ d:UInt16 = 0) throws -> Int { 64 * Int(try value(i,d)) }
  func real(_ i:Int,_ d:Float = 0) throws -> Double {
    let v = Float(bitPattern:try value(i,d.bitPattern))
    guard v.isFinite else { throw Self.invalid }
    return Double(v)
  }
  func vector(_ i:Int) throws -> (Int,Int)? {
    guard let start = try field(i) else { return nil }
    let pos = start + Int(try Self.read(data,start,UInt32.self))
    let n = Int(try Self.read(data,pos,UInt32.self))
    guard pos + 4 + n <= data.count else { throw Self.invalid }
    return (pos+4,n)
  }
  func string(_ i:Int) throws -> String? {
    guard let (start,n) = try vector(i) else { return nil }
    guard n <= 256_000, let result = String(data:data[start..<start+n],encoding:.utf8) else { throw Self.invalid }
    return result
  }
  func rows(_ i:Int) throws -> [Self] {
    guard let (start,n) = try vector(i) else { return [] }
    guard n <= 512, start + 4*n <= data.count else { throw Self.invalid }
    return try (0..<n).map { try Self(data,at:start+4*$0) }
  }
  func texts(until edit:Int64? = nil) throws -> [PromptPair]? {
    let changes = try rows(5)
    let first = try long(2)
    guard first >= 0, first < Int64.max-512 else { throw Self.invalid }
    if let edit, edit < first { return nil }
    let count = (edit ?? (first + Int64(changes.count))) - first
    guard count >= 0, count <= changes.count else { return nil }
    var pair = PromptPair(positive:try string(3) ?? "",negative:try string(4) ?? "")
    var history = [pair]
    for change in changes.prefix(Int(count)) {
      let kind = try change.byte(0)
      guard kind <= 1 else { throw Self.invalid }
      let negative = kind == 1
      let text = (negative ? pair.negative : pair.positive) as NSString
      guard let pos = try change.field(1) else { throw Self.invalid }
      let start = Int(try Self.read(data,pos,UInt32.self))
      let size = Int(try Self.read(data,pos+4,UInt32.self))
      guard start + size <= text.length else { throw Self.invalid }
      let result = text.replacingCharacters(in:NSRange(location:start,length:size),with:try change.string(2) ?? "")
      guard result.utf8.count <= 256_000 else { throw Self.invalid }
      if negative { pair.negative = result } else { pair.positive = result }
      history.append(pair)
      if history.count > 100 { history.removeFirst() }
    }
    return history
  }
}

private final class HistoryDatabase {
  private var db:OpaquePointer?
  init(_ file:URL) throws {
    guard sqlite3_open_v2(file.path,&db,SQLITE_OPEN_READONLY,nil) == SQLITE_OK else {
      sqlite3_close(db); db = nil
      throw TrainingError("No se puede leer la copia SQLite.")
    }
    sqlite3_limit(db,SQLITE_LIMIT_LENGTH,16 << 20)
    sqlite3_exec(db,"PRAGMA trusted_schema=OFF; PRAGMA query_only=ON",nil,nil,nil)
  }
  deinit { sqlite3_close(db) }

  func contains(_ name:String) -> Bool {
    var stmt:OpaquePointer?
    defer { sqlite3_finalize(stmt) }
    return sqlite3_prepare_v2(db,"SELECT 1 FROM sqlite_master WHERE type='table' AND name='\(name)'",-1,&stmt,nil) == SQLITE_OK
      && sqlite3_step(stmt) == SQLITE_ROW
  }
  func rows(_ table:String,_ order:String = "ORDER BY __pk0, __pk1") throws -> [HistoryBuffer] {
    guard contains(table) else { return [] }
    var stmt:OpaquePointer?
    defer { sqlite3_finalize(stmt) }
    guard sqlite3_prepare_v2(db,"SELECT p FROM \(table) \(order)",-1,&stmt,nil) == SQLITE_OK
    else { throw HistoryBuffer.invalid }
    var entries = [HistoryBuffer](), total = 0
    while true {
      let code = sqlite3_step(stmt)
      if code == SQLITE_DONE { return entries }
      guard code == SQLITE_ROW, let raw = sqlite3_column_blob(stmt,0) else { throw HistoryBuffer.invalid }
      let count = Int(sqlite3_column_bytes(stmt,0))
      total += count
      guard entries.count < 50000, total <= ProjectArchive.limit else { throw CocoaError(.fileReadTooLarge) }
      entries.append(try HistoryBuffer(Data(bytes:raw,count:count)))
    }
  }
}

struct NativeHistory:Codable,LocalImportRequest {
  let source:URL
  let destination:URL
  let catalog:[Checkpoint]

  static func run() -> Int32 {
    do {
      let request = try JSONDecoder().decode(Self.self,from:FileHandle.standardInput.readDataToEndOfFile())
      print(try request.convert())
      return 0
    } catch { print(error.localizedDescription); return 1 }
  }

  private func configuration(_ row:HistoryBuffer) throws -> Workflow {
    var w = Workflow.emptyCanvas()
    if let file = try row.string(8), !file.isEmpty {
      guard Preset.validFile(file) else { throw HistoryBuffer.invalid }
      w.select(catalog.first { $0.file == file } ?? Checkpoint(file:file,name:file,kind:"still"))
    }
    w.turbo = false
    let size = try ImageSize(row.pixels(2),row.pixels(3))
    if size.width != 0 || size.height != 0 {
      guard size.valid else { throw TrainingError("Tamaño de lienzo no compatible · " + size.label) }
      w.imageSize = size
    }
    w.seed = try row.number(4)
    w.steps = max(1,try row.number(5))
    w.guidance = try row.real(6)
    w.strength = try row.real(7)
    w.sampler = try row.byte(15)
    w.noiseMode = try Workflow.NoiseMode(rawValue:row.byte(25))
    w.maskBlur = try row.real(32)
    w.maskOutset = Int(try row.value(64,Int32(0)))
    w.shift = try row.real(66,1)
    w.dynamicShift = try row.byte(89,1) != 0
    w.preserve = try row.byte(75,1) != 0
    w.tiles = try row.byte(70) != 0
    w.diffusionTiles = try row.byte(76) != 0
    w.decodeGeometry = try .init(width:row.pixels(71,10),height:row.pixels(72,10),overlap:row.pixels(73,2))
    w.diffusionGeometry = try .init(width:row.pixels(77,16),height:row.pixels(78,16),overlap:row.pixels(79,2))
    if w.mode != .still { w.frames = try row.number(63,14) }
    var extras = EngineOptions()
    extras.clipSkip = UInt16(exactly:try row.number(26,1))
    extras.hiresFix = try row.byte(16) != 0
    extras.hiresFixStrength = try row.real(19,0.7)
    extras.refinerModel = try row.string(45)
    extras.refinerStart = try row.real(55)
    extras.zeroNegativePrompt = try row.byte(54) != 0
    extras.sharpness = try row.real(65)
    extras.stochasticSamplingGamma = try row.real(74,0.3)
    extras.t5TextEncoder = try row.byte(82,1) != 0
    extras.speedUpWithGuidanceEmbed = try row.byte(87,1) != 0
    extras.guidanceEmbed = try row.real(88,3.5)
    extras.teaCache = try row.byte(94) != 0
    extras.teaCacheThreshold = try row.real(93,0.06)
    extras.expandPromptToJson = try row.byte(113) != 0
    extras.shiftForAudio = try row.real(114,3)
    w.extras = extras
    w.upscaler = try row.string(20)
    if let upscaler = w.upscaler, !Preset.validFile(upscaler) { throw HistoryBuffer.invalid }
    let factor = try row.byte(80)
    if factor != 0 { w.upscaleFactor = factor }
    w.adapters = [:]; w.adapterModes = [:]
    for item in try row.rows(30) {
      let mode = try item.byte(2)
      guard let file = try item.string(0), mode < 3 else { throw HistoryBuffer.invalid }
      w.adapters?[file] = try item.real(1,0.6)
      w.adapterModes?[file] = ["all","base","refiner"][mode]
    }
    w.controls = [:]; w.controlSettings = [:]
    for item in try row.rows(27) {
      guard let file = try item.string(0) else { throw HistoryBuffer.invalid }
      w.controls?[file] = try item.real(1,1)
      let mode = try item.byte(7)
      guard mode < 3 else { throw HistoryBuffer.invalid }
      w.controlSettings?[file] = try ControlSettings(start:item.real(2),end:item.real(3,1),
        priority:ControlSettings.Priority.allCases[mode],pooling:item.byte(5,1) != 0,downsampling:item.real(6,1))
    }
    guard w.validParameters else { throw TrainingError("Hay parámetros fuera del intervalo admitido en Video Workspace.") }
    return w
  }

  private func convert() throws -> String {
    let fm = FileManager.default
    try ProjectArchive.check(source)
    guard !fm.fileExists(atPath:source.path+"-wal"), !fm.fileExists(atPath:source.path+"-journal")
    else { throw TrainingError("Selecciona una copia cerrada y consolidada del proyecto.") }
    let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:folder) }
    let copy = folder.appendingPathComponent("project.sqlite3")
    try fm.copyItem(at:source,to:copy)
    let db = try HistoryDatabase(copy)
    let rows = try db.rows("tensorhistorynode", "ORDER BY __pk1, __pk0")
    let texts = try db.rows("texthistorynode")
    guard !rows.isEmpty || !texts.isEmpty else { throw TrainingError("No se encontró un historial de Draw Things compatible.") }
    let title = source.deletingPathExtension().lastPathComponent
    let project = UUID()
    var entries = [Revision]()
    var warnings = Set<String>()
    var textIndex = [Int64:[HistoryBuffer]]()
    for text in texts { textIndex[try text.long(0),default:[]].append(text) }
    if rows.isEmpty, let text = texts.last, let newest = try text.texts() {
      var w = Workflow.emptyCanvas()
      w.id = project; w.name = title; w.texts = newest[newest.count-1]
      var trail = newest
      // Only join contiguous segments from the same lineage.
      var start = try text.long(2)
      for segment in (textIndex[try text.long(0)] ?? []).dropLast().reversed() {
        guard start > 0, trail.count < 100, let earlier = try segment.texts(until:start),
          earlier.last == trail.first else { break }
        trail = Array((Array(earlier.dropLast()) + trail).suffix(100))
        start = try segment.long(2)
      }
      var entry = Revision(flow:w,action:"Texto importado")
      if trail.count > 1 { entry.promptEdits = Array(trail.dropLast()) }
      entries.append(entry)
    }
    struct Key:Hashable { let lineage:Int64; let time:Int64 }
    struct Plane {
      let id:Int64
      let mask:Int64
      let placement:TensorPlacement?
    }
    var layers = [Key:[Plane]]()
    var ids = Set<Int64>(), maskSet = Set<Int64>()
    for item in try db.rows("tensordata","ORDER BY __pk0, __pk1, __pk2") {
      let key = try Key(lineage:item.long(0),time:item.long(1))
      let placement = try TensorPlacement(
        origin:CGPoint(x:Int(item.value(3,Int32(0))),y:Int(item.value(4,Int32(0)))),
        pixels:CGSize(width:Int(item.value(5,Int32(0))),height:Int(item.value(6,Int32(0)))),
        scale:item.value(7,Int32(120)))
      let plane = try Plane(id:item.long(8),mask:item.long(9),placement:placement)
      layers[key,default:[]].append(plane)
      if plane.id > 0 { ids.insert(plane.id) }
      if plane.mask > 0 { maskSet.insert(plane.mask) }
      for slot in 10...14 where try item.long(slot) > 0 { warnings.insert("mapas auxiliares") }
    }
    for row in rows {
      ids.insert(try row.long(9))
      maskSet.insert(try row.long(10))
    }
    maskSet.remove(0)
    let masks = !maskSet.isEmpty && db.contains("tensors")
      ? try DrawThingsCLI.historyMasks(database:copy,folder:folder,ids:maskSet) : [:]
    ids.remove(0)
    let images = !ids.isEmpty && db.contains("tensors")
      ? try DrawThingsCLI.historyImages(database:copy,folder:folder,ids:ids) : [:]
    var clips = [Int64:ClipFrame](), audioIDs = [Int64:Int64]()
    var clipIndices = [Int64:Set<Int>]()
    for clip in try db.rows("clip","ORDER BY __pk0") {
      let id = try clip.long(0)
      let fps = Double(bitPattern:try clip.value(2,UInt64(0)))
      let frame = try ClipFrame(group:UUID(),index:0,count:clip.number(1),fps:fps)
      guard id >= 0, frame.valid else { warnings.insert("metadatos de clip"); continue }
      clips[id] = frame
      let audio = try clip.long(5)
      if audio > 0 { audioIDs[id] = audio }
    }
    var parents = [Key:UUID](), latest = [Int64:UUID]()
    var active:UUID?, highest:Int64 = -1
    var bytes = 0
    var priorText = [UUID:(line:Int64,edit:Int64)]()
    for row in rows {
      let line = try row.long(0), time = try row.long(1)
      guard line >= 0, time >= 0 else { throw HistoryBuffer.invalid }
      var w = try configuration(row)
      w.name = title; w.id = project
      let edit = try row.long(12,-1), textLine = try row.long(13,-1)
      var trail = [PromptPair]()
      var firstEdit:Int64 = 0
      if edit >= 0 {
        let candidates = textIndex[textLine] ?? (textLine < 0 ? texts : [])
        if let segment = try candidates.last(where:{ try $0.long(2) <= edit }) {
          trail = try segment.texts(until:edit) ?? []
          firstEdit = edit - Int64(trail.count) + (trail.isEmpty ? 0 : 1)
        }
      }
      let pair = trail.last
      let positive = try row.string(98), negative = try row.string(99)
      w.prompt = positive ?? pair?.positive ?? ""
      w.negative = negative ?? pair?.negative ?? ""
      bytes += w.prompt.utf8.count + w.negative.utf8.count
      guard bytes <= ProjectArchive.limit else { throw CocoaError(.fileReadTooLarge) }
      if edit > 0 && pair == nil && positive == nil { warnings.insert("ediciones de texto") }
      let key = Key(lineage:line,time:time)
      let main = try row.long(9)
      let mask = try row.long(10)
      let sources = layers[key] ?? [Plane(id:main,mask:mask,placement:nil)]
      let offset = try CGPoint(x:Int(row.value(42,Int32(0))),y:Int(row.value(43,Int32(0))))
      let zoom = try row.value(44,Int32(120))
      let unit = CGRect(x:0,y:0,width:1,height:1)
      var planes = [Workflow.Layer](), selections = [(URL,CGRect)]()
      var incomplete = false
      for (index,source) in sources.enumerated() {
        let name = "Capa " + String(index+1)
        let rect = try source.placement?.rect(canvas:w.imageSize,offset:offset,zoom:zoom)
        if let url = images[source.id] {
          if let rect {
            planes.append(Workflow.Layer(url:url,x:rect.midX-0.5,y:rect.midY-0.5,nativeExtent:rect.size,name:name))
          } else if planes.isEmpty && w.image == nil { w.image = url }
          else { planes.append(Workflow.Layer(url:url,name:name)) }
        } else if source.id > 0 {
          incomplete = true
          warnings.insert("imágenes ausentes")
        }
        if let url = masks[source.mask] { selections.append((url,rect ?? unit)) }
        else if source.mask > 0 { warnings.insert("máscaras") }
      }
      if !planes.isEmpty { w.layers = planes }
      if selections.count == 1, selections[0].1 == unit { w.maskImage = selections[0].0 }
      else if !selections.isEmpty {
        let url = folder.appendingPathComponent(UUID().uuidString + ".png")
        try TensorPlacement.mask(selections,canvas:w.imageSize).write(to:url)
        w.maskImage = url
      }
      if try row.number(40) > sources.count || (row.number(40) > 0 && layers[key] == nil) {
        incomplete = true
        warnings.insert("capas ausentes")
      }
      if try row.number(58) > 0 { warnings.insert("tablero de referencias") }
      let generated = try row.byte(23,1) != 0
      let actions = ["Edición","Generación","Imagen importada","Pincel","Máscara","Boceto","Referencias","Profundidad","Lienzo borrado"]
      let reason = try row.number(108)
      let action = actions.indices.contains(reason) && reason > 0 ? actions[reason] : (generated ? "Generación" : "Edición")
      var result:URL?
      if generated && !incomplete && w.hasReference {
        if planes.isEmpty { result = w.image }
        else {
          let url = folder.appendingPathComponent(UUID().uuidString + ".png")
          try autoreleasepool { try TensorPlacement.render(w).write(to:url) }
          result = url
        }
      }
      let parent = parents[Key(lineage:line,time:time-1)] ?? latest[time-1]
      var entry = Revision(flow:w,output:result,parent:parent,action:action)
      if textLine >= 0, !trail.isEmpty {
        let previous = parent.flatMap { priorText[$0] }
        if let previous, previous.line == textLine, previous.edit >= firstEdit {
          // The parent already owns all edits through its cursor.
          let drop = previous.edit >= edit ? trail.count : Int(previous.edit-firstEdit+1)
          trail = Array(trail.dropFirst(drop))
        }
        if trail.last == w.texts { trail.removeLast() }
        if !trail.isEmpty {
          entry.promptEdits = Array(trail.suffix(99))
          for text in entry.promptEdits ?? [] {
            bytes += text.positive.utf8.count + text.negative.utf8.count
          }
          guard bytes <= ProjectArchive.limit else { throw CocoaError(.fileReadTooLarge) }
        }
        priorText[entry.id] = (textLine,edit)
      }
      let clipID = try row.long(100,-1)
      if clipID >= 0 {
        if var clip = clips[clipID] {
          if let audio = audioIDs.removeValue(forKey:clipID) {
            if db.contains("tensors") {
              clip.audio = try? DrawThingsCLI.historyAudio(database:copy,folder:folder,id:audio,
                model:w.model,duration:clip.duration)
            }
            if clip.audio == nil { warnings.insert("audio del clip") }
            clips[clipID] = clip
          }
          clip.index = try row.number(101)
          if clip.valid && clipIndices[clipID,default:[]].insert(clip.index).inserted {
            entry.clip = clip
          } else { warnings.insert("índices de cuadro") }
        } else { warnings.insert("metadatos de clip") }
      }
      let stamp = try row.long(11)
      if stamp > 0 { entry.date = Date(timeIntervalSince1970:Double(stamp)/1_000_000) }
      parents[key] = entry.id
      latest[time] = entry.id
      if line >= highest { highest = line; active = entry.id }
      entries.append(entry)
    }
    for (id,indices) in clipIndices where indices.count != clips[id]?.count {
      warnings.insert("cuadros ausentes")
    }
    guard let selected = active ?? entries.last?.id else { throw HistoryBuffer.invalid }
    try ProjectArchive(active:selected,entries:entries.reversed()).export(to:destination)
    let suffix = warnings.isEmpty ? "" : " · Sin recuperar por completo · " + warnings.sorted().joined(separator:", ")
    return "Proyecto importado · \(entries.count) versiones" + suffix
  }
}
