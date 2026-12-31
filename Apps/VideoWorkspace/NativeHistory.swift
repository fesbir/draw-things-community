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
  func texts(until edit:Int64? = nil) throws -> PromptPair? {
    let changes = try rows(5)
    let first = try long(2)
    guard first >= 0, first < Int64.max-512 else { throw Self.invalid }
    let count = (edit ?? (first + Int64(changes.count))) - first
    guard count >= 0, count <= changes.count else { return nil }
    var pair = PromptPair(positive:try string(3) ?? "",negative:try string(4) ?? "")
    for change in changes.prefix(Int(count)) {
      let negative = try change.byte(0) == 1
      let text = (negative ? pair.negative : pair.positive) as NSString
      guard let pos = try change.field(1) else { throw Self.invalid }
      let start = Int(try Self.read(data,pos,UInt32.self))
      let size = Int(try Self.read(data,pos+4,UInt32.self))
      guard start + size <= text.length else { throw Self.invalid }
      let result = text.replacingCharacters(in:NSRange(location:start,length:size),with:try change.string(2) ?? "")
      guard result.utf8.count <= 256_000 else { throw Self.invalid }
      if negative { pair.negative = result } else { pair.positive = result }
    }
    return pair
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
    if rows.isEmpty, let text = texts.last, let pair = try text.texts() {
      var w = Workflow.emptyCanvas()
      w.id = project; w.name = title; w.texts = pair
      entries.append(Revision(flow:w,action:"Texto importado"))
    }
    struct Key:Hashable { let lineage:Int64; let time:Int64 }
    var layers = [Key:[Int64]](), maskIds = [Key:[Int64]]()
    for item in try db.rows("tensordata","ORDER BY __pk0, __pk1, __pk2") {
      let key = try Key(lineage:item.long(0),time:item.long(1))
      let id = try item.long(8)
      if id > 0 { layers[key,default:[]].append(id) }
      let mask = try item.long(9)
      if mask > 0 { maskIds[key,default:[]].append(mask) }
      if try item.number(3) != 0 || item.number(4) != 0 { warnings.insert("desplazamientos") }
    }
    var ids = Set(layers.values.flatMap { $0 })
    var maskSet = Set(maskIds.values.flatMap { $0 })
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
    var parents = [Key:UUID](), latest = [Int64:UUID]()
    var active:UUID?, highest:Int64 = -1
    var bytes = 0
    for row in rows {
      let line = try row.long(0), time = try row.long(1)
      guard line >= 0, time >= 0 else { throw HistoryBuffer.invalid }
      var w = try configuration(row)
      w.name = title; w.id = project
      let edit = try row.long(12,-1), textLine = try row.long(13,-1)
      var pair:PromptPair?
      if edit >= 0 {
        let candidates = textIndex[textLine] ?? (textLine < 0 ? texts : [])
        if let segment = try candidates.last(where:{ try $0.long(2) <= edit }) {
          pair = try segment.texts(until:edit)
        }
      }
      let positive = try row.string(98), negative = try row.string(99)
      w.prompt = positive ?? pair?.positive ?? ""
      w.negative = negative ?? pair?.negative ?? ""
      bytes += w.prompt.utf8.count + w.negative.utf8.count
      guard bytes <= ProjectArchive.limit else { throw CocoaError(.fileReadTooLarge) }
      if edit > 0 && pair == nil && positive == nil { warnings.insert("ediciones de texto") }
      let key = Key(lineage:line,time:time)
      let main = try row.long(9)
      let sources = layers[key] ?? (main > 0 ? [main] : [])
      let files = sources.compactMap { images[$0] }
      if files.count < sources.count { warnings.insert("imágenes ausentes") }
      let mask = try row.long(10)
      let selections = maskIds[key] ?? (mask > 0 ? [mask] : [])
      if selections.count == 1, let id = selections.first, let url = masks[id], files.count == 1 {
        w.maskImage = url
      } else if !selections.isEmpty { warnings.insert("máscaras") }
      if try row.number(40) > 0 && layers[key] == nil { warnings.insert("capas sin imagen") }
      if try row.long(100,-1) >= 0 { warnings.insert("montaje de video y audio") }
      if try row.number(58) > 0 { warnings.insert("tablero de referencias") }
      let generated = try row.byte(23,1) != 0
      let actions = ["Edición","Generación","Imagen importada","Pincel","Máscara","Boceto","Referencias","Profundidad","Lienzo borrado"]
      let reason = try row.number(108)
      let action = actions.indices.contains(reason) && reason > 0 ? actions[reason] : (generated ? "Generación" : "Edición")
      w.image = files.first
      if files.count > 1 {
        w.layers = files.dropFirst().map { Workflow.Layer(url:$0) }
        warnings.insert("posición de capas")
      }
      let parent = parents[Key(lineage:line,time:time-1)] ?? latest[time-1]
      var entry = Revision(flow:w,output:generated ? files.first : nil,parent:parent,action:action)
      let stamp = try row.long(11)
      if stamp > 0 { entry.date = Date(timeIntervalSince1970:Double(stamp)/1_000_000) }
      parents[key] = entry.id
      latest[time] = entry.id
      if line >= highest { highest = line; active = entry.id }
      entries.append(entry)
    }
    guard let selected = active ?? entries.last?.id else { throw HistoryBuffer.invalid }
    try ProjectArchive(active:selected,entries:entries.reversed()).export(to:destination)
    let suffix = warnings.isEmpty ? "" : " · Sin recuperar por completo · " + warnings.sorted().joined(separator:", ")
    return "Proyecto importado · \(entries.count) versiones" + suffix
  }
}
