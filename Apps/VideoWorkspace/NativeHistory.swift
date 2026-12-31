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
  func strings(_ i:Int) throws -> [String] {
    guard let (start,count) = try vector(i) else { return [] }
    guard count <= 512, start + 4*count <= data.count else { throw Self.invalid }
    var total = 0
    return try (0..<count).map { index in
      let field = start + 4*index
      let pos = field + Int(try Self.read(data,field,UInt32.self))
      let size = Int(try Self.read(data,pos,UInt32.self))
      total += size
      guard pos >= start + 4*count, total <= 256_000, pos + 4 + size < data.count,
        data[pos+4+size] == 0, let text = String(data:data[pos+4..<pos+4+size],encoding:.utf8)
      else { throw Self.invalid }
      return text
    }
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
  // Dflat stores Int as ValueType.longValue, field 5 in dict/dict.fbs.
  func cursors() throws -> [String:Int64] {
    let keys = ["image_seek_to","image_seek_to_lineage","text_seek_to","text_seek_to_lineage"]
    var result = [String:Int64]()
    let selected = "WHERE __pk1 = '' AND __pk0 IN ('" + keys.joined(separator:"','") + "')"
    for value in try rows("dictitem_v_dflat_internal__",selected) {
      guard let name = try value.string(0), keys.contains(name), try value.string(1) == "",
        try value.byte(3) == 1 else { continue }
      result[name] = try value.long(5)
    }
    return result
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

// Index by start_edits so snapshots on segment boundaries work even when the
// next segment is empty. Only traverse contiguous states within a lineage.
private struct NativeTexts {
  var segments = [Int64:[HistoryBuffer]]()
  var aliases = [Int64:Int64]()
  var newest:Int64?

  init(_ db:HistoryDatabase) throws {
    for item in try db.rows("textlineagenode","ORDER BY __pk0") {
      aliases[try item.long(0)] = try item.long(1)
    }
    for node in try db.rows("texthistorynode") {
      let line = try node.long(0), start = try node.long(2)
      guard line >= 0, start >= 0, start < Int64.max-512 else { throw HistoryBuffer.invalid }
      if let last = segments[line]?.last, try last.long(2) >= start { throw HistoryBuffer.invalid }
      segments[line,default:[]].append(node)
      newest = line
    }
  }

  func resolve(_ id:Int64) throws -> Int64 {
    var line = id
    var seen = Set<Int64>()
    while let next = aliases[line] {
      guard seen.insert(line).inserted else { throw HistoryBuffer.invalid }
      line = next
    }
    return line
  }

  func window(line:Int64, edit:Int64, forward:Bool = false) throws -> ([PromptPair],Int)? {
    guard let list = segments[line], edit >= 0 else { return nil }
    var lo = 0, hi = list.count
    while lo < hi {
      let mid = (lo+hi)/2
      if try list[mid].long(2) <= edit { lo = mid+1 } else { hi = mid }
    }
    guard lo > 0, var items = try list[lo-1].texts(until:edit) else { return nil }
    var start = edit - Int64(items.count-1)
    for previous in list.prefix(lo-1).reversed() {
      guard start > 0, items.count < 100, let earlier = try previous.texts(until:start),
        earlier.last == items.first, earlier.count > 1 else { break }
      let prefix = earlier.dropLast().suffix(100-items.count)
      items.insert(contentsOf:prefix,at:0)
      start -= Int64(prefix.count)
    }
    var index = items.count-1
    if forward {
      var next = edit
      for node in list.dropFirst(lo-1) {
        let base = try node.long(2)
        guard base <= next, let states = try node.texts() else { break }
        let end = base + Int64(try node.rows(5).count)
        let first = end - Int64(states.count-1)
        guard next >= first, next <= end, states[Int(next-first)] == items.last else { break }
        let suffix = states.dropFirst(Int(next-first)+1).prefix(99-min(49,index))
        let trim = max(0,items.count + suffix.count - 100)
        guard trim <= index else { break }
        items.removeFirst(trim)
        index -= trim
        items.append(contentsOf:suffix)
        next += Int64(suffix.count)
        if next < end || (index <= 49 && items.count == 100) { break }
      }
    }
    return (items,index)
  }

  func editor(_ cursors:[String:Int64]) throws -> PromptHistory? {
    guard let newest, let last = segments[newest]?.last else { return nil }
    let maximum = try last.long(2) + Int64(last.rows(5).count)
    let seek = cursors["text_seek_to"]
    let explicit = seek == nil ? nil : cursors["text_seek_to_lineage"]
    let edit = explicit == nil ? min(max(0,seek ?? maximum),maximum) : seek ?? maximum
    let line:Int64
    if let explicit { line = try resolve(explicit) }
    else {
      line = try segments.keys.sorted(by:>).first { id in
        guard let first = segments[id]?.first, let end = segments[id]?.last else { return false }
        return try first.long(2) <= edit && end.long(2) + Int64(end.rows(5).count) >= edit
      } ?? newest
    }
    guard let (items,index) = try window(line:line,edit:edit,forward:true) else { return nil }
    var history = PromptHistory(items[0])
    for pair in items.dropFirst().prefix(index) { history.append(pair) }
    let cursor = history.index
    for pair in items.dropFirst(index+1) { history.append(pair) }
    _ = history.move(cursor)
    return history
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

  private func configuration(_ row:HistoryBuffer,warnings:inout Set<String>) throws -> Workflow {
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
    func dimension(_ slot:Int) throws -> UInt16? {
      guard try row.field(slot) != nil else { return nil }
      guard let value = UInt16(exactly:try row.number(slot)) else { throw HistoryBuffer.invalid }
      return value
    }
    extras.clipSkip = UInt16(exactly:try row.number(26,1))
    if try row.field(24) != nil { extras.imageGuidanceScale = try row.real(24) }
    if let face = try row.string(34), !face.isEmpty {
      if face == Workflow.restorationFiles.first { w.restoreFace = true }
      else { warnings.insert("restaurador de caras") }
    }
    extras.originalImageHeight = try dimension(46)
    extras.originalImageWidth = try dimension(47)
    if try row.field(48) != nil { extras.cropTop = try row.value(48,Int32(0)) }
    if try row.field(49) != nil { extras.cropLeft = try row.value(49,Int32(0)) }
    extras.targetImageHeight = try dimension(50)
    extras.targetImageWidth = try dimension(51)
    if try row.field(52) != nil { extras.aestheticScore = try row.real(52) }
    if try row.field(53) != nil { extras.negativeAestheticScore = try row.real(53) }
    extras.negativeOriginalImageHeight = try dimension(56)
    extras.negativeOriginalImageWidth = try dimension(57)
    if try row.field(105) != nil { extras.cfgZeroStar = try row.byte(105) != 0 }
    if try row.field(106) != nil { extras.cfgZeroInitSteps = try row.value(106,Int32(0)) }
    if try row.field(109) != nil {
      let options = ["disabled","h264","h265","jpeg"]
      let value = try row.byte(109)
      guard options.indices.contains(value) else { throw HistoryBuffer.invalid }
      extras.compressionArtifacts = options[value]
    }
    if try row.field(110) != nil { extras.compressionArtifactsQuality = try row.real(110) }
    if try row.field(112) != nil {
      let value = try row.byte(112)
      guard value <= 1 else { throw HistoryBuffer.invalid }
      extras.colorCalibration = value == 1 ? "lab" : "none"
    }
    if try row.field(118) != nil { extras.snapback = try row.byte(118) != 0 }
    if try row.field(119) != nil { extras.snapbackPixelDifference = try row.real(119) }
    if try row.field(120) != nil { extras.snapbackBlur = try row.real(120) }
    if try row.field(121) != nil { extras.snapbackFeather = try row.real(121) }
    if try row.field(122) != nil { extras.snapbackShadeMatch = try row.byte(122) != 0 }
    extras.hiresFix = try row.byte(16) != 0
    let firstWidth = try row.pixels(17), firstHeight = try row.pixels(18)
    if firstWidth > 0 || firstHeight > 0 {
      guard (64...4096).contains(firstWidth), (64...4096).contains(firstHeight) else {
        throw HistoryBuffer.invalid
      }
      extras.hiresFixWidth = UInt16(firstWidth)
      extras.hiresFixHeight = UInt16(firstHeight)
    }
    extras.hiresFixStrength = try row.real(19,0.7)
    extras.refinerModel = try row.string(45)
    extras.refinerStart = try row.real(55)
    extras.zeroNegativePrompt = try row.byte(54) != 0
    extras.clipWeight = try row.real(37,1)
    extras.negativePromptForImagePrior = try row.byte(38,1) != 0
    extras.imagePriorSteps = try row.value(39,UInt32(5))
    extras.motionScale = try row.value(60,UInt32(127))
    extras.guidingFrameNoise = try row.real(61,0.02)
    extras.startFrameGuidance = try row.real(62,1)
    extras.sharpness = try row.real(65)
    extras.stage2Steps = try row.value(67,UInt32(10))
    extras.stage2Guidance = try row.real(68,1)
    extras.stage2Shift = try row.real(69,1)
    extras.stochasticSamplingGamma = try row.real(74,0.3)
    extras.t5TextEncoder = try row.byte(82,1) != 0
    var drafts = EncoderPrompts()
    for (encoder,slot) in [(PromptEncoder.clipL,83),(.openClipG,85),(.t5,95)] {
      let enabled = try row.byte(slot) != 0
      let text = try row.string(slot+1)
      if enabled || text != nil { drafts[encoder] = .init(text:text ?? "",enabled:enabled) }
    }
    if drafts != EncoderPrompts() { w.encoderPrompts = drafts }
    extras.speedUpWithGuidanceEmbed = try row.byte(87,1) != 0
    extras.guidanceEmbed = try row.real(88,3.5)
    extras.teaCacheStart = try row.value(91,Int32(5))
    extras.teaCacheEnd = try row.value(92,Int32(-1))
    extras.teaCache = try row.byte(94) != 0
    extras.teaCacheMaxSkipSteps = try row.value(97,Int32(3))
    let causal = try row.byte(102) != 0
    extras.causalInference = causal ? try row.value(103,Int32(3)) : 0
    extras.causalInferencePad = causal ? try row.value(104,Int32(0)) : 0
    extras.usesSolAttention = try row.byte(115) != 0
    extras.solAttentionStart = try row.value(116,Int32(2))
    extras.solAttentionTau = try row.real(117,0.5)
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
      if w.controls?[file] != nil { warnings.insert("redes de Control repetidas") }
      w.controls?[file] = try item.real(1,1)
      let mode = try item.byte(7)
      guard mode < 3, let input = DrawThingsCLI.historyControlInput(try item.byte(9)) else {
        throw HistoryBuffer.invalid
      }
      let targets = try item.strings(8)
      w.controlSettings?[file] = try ControlSettings(start:item.real(2),end:item.real(3,1),
        priority:ControlSettings.Priority.allCases[mode],input:input,pooling:item.byte(5,1) != 0,
        downsampling:item.real(6,1),blocks:targets.joined(separator:", "),noPrompt:item.byte(4) != 0 ? true : nil,
        originalTargets:targets.isEmpty ? nil : targets)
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
    let texts = try NativeTexts(db)
    guard !rows.isEmpty || texts.newest != nil else { throw TrainingError("No se encontró un historial de Draw Things compatible.") }
    let title = source.deletingPathExtension().lastPathComponent
    let project = UUID()
    var entries = [Revision]()
    var warnings = Set<String>()
    let cursors = try db.cursors()
    var editor:PromptHistory?
    if rows.isEmpty || cursors["text_seek_to"] != nil {
      editor = try texts.editor(cursors)
      if editor == nil {
        warnings.insert("posición del texto")
        if rows.isEmpty { editor = try texts.editor([:]) }
      }
    }
    if rows.isEmpty, let editor {
      var w = Workflow.emptyCanvas()
      w.id = project; w.name = title; w.texts = editor.items[editor.index]
      var entry = Revision(flow:w,action:"Texto importado")
      if editor.index > 0 { entry.promptEdits = Array(editor.items.prefix(editor.index)) }
      entries.append(entry)
    }
    struct Key:Hashable { let lineage:Int64; let time:Int64 }
    struct Plane {
      let id:Int64
      let mask:Int64
      let depth:Int64
      let palette:Int64
      let sketch:Int64
      let custom:Int64
      let placement:TensorPlacement?
      var edit:NativeLayerInfo?
    }
    var boards = [Key:[(id:Int64,weight:Double)]]()
    var moodIDs = Set<Int64>()
    for row in try db.rows("tensormoodboarddata","ORDER BY __pk0, __pk1, __pk2") {
      let key = try Key(lineage:row.long(0),time:row.long(1))
      let id = try row.long(3), weight = try row.real(4)
      guard id > 0, (0...2).contains(weight) else { warnings.insert("pesos del tablero"); continue }
      boards[key,default:[]].append((id,weight))
      moodIDs.insert(id)
    }
    let moods = !moodIDs.isEmpty && db.contains("tensors")
      ? try DrawThingsCLI.historyImages(database:copy,folder:folder,ids:moodIDs,kind:.moodboard) : [:]
    var strokes = [String:NativeStrokes]()
    for value in try db.rows("dictitem_v_dflat_internal__","WHERE __pk1 = 'video_workspace_strokes'") {
      guard try value.string(1) == "video_workspace_strokes", try value.byte(3) == 6,
        let key = try value.string(0), let (start,count) = try value.vector(10), count <= 8 << 20,
        let draft = try? JSONDecoder().decode(NativeStrokes.self,from:value.data[start..<(start+count)]),
        draft.valid else { warnings.insert("trazos editables"); continue }
      strokes[key] = draft
    }
    var edits = [String:NativeLayerInfo]()
    for value in try db.rows("dictitem_v_dflat_internal__","WHERE __pk1 = 'video_workspace_layer'") {
      guard try value.string(1) == "video_workspace_layer", try value.byte(3) == 5,
        let key = try value.string(0), let json = try value.string(9),
        let info = try? JSONDecoder().decode(NativeLayerInfo.self,from:Data(json.utf8)),
        info.image > 0, info.original > 0 else { warnings.insert("ajustes de capa"); continue }
      edits[key] = info
    }
    var layers = [Key:[Plane]]()
    var paletteSet = Set<Int64>()
    var sketchSet = Set<Int64>()
    var ids = Set<Int64>(), maskSet = Set<Int64>(), depthSet = Set<Int64>(), customSet = Set<Int64>()
    for item in try db.rows("tensordata","ORDER BY __pk0, __pk1, __pk2") {
      let key = try Key(lineage:item.long(0),time:item.long(1))
      let placement = try TensorPlacement(
        origin:CGPoint(x:Int(item.value(3,Int32(0))),y:Int(item.value(4,Int32(0)))),
        pixels:CGSize(width:Int(item.value(5,Int32(0))),height:Int(item.value(6,Int32(0)))),
        scale:item.value(7,Int32(120)))
      var plane = try Plane(id:item.long(8),mask:item.long(9),depth:item.long(10),palette:item.long(13),sketch:item.long(11),custom:item.long(14),placement:placement)
      let address = try "\(key.lineage),\(key.time),\(item.long(2))"
      if let info = edits[address], info.image == plane.id, placement.scale == 120,
        info.bounds == CGRect(origin:placement.origin,size:placement.pixels) {
        plane.edit = info
        ids.insert(info.original)
      }
      layers[key,default:[]].append(plane)
      if plane.id > 0 { ids.insert(plane.id) }
      if plane.mask > 0 { maskSet.insert(plane.mask) }
      if plane.depth > 0 { depthSet.insert(plane.depth) }
      if plane.custom > 0 { customSet.insert(plane.custom) }
      if plane.sketch > 0 { sketchSet.insert(plane.sketch) }
      if plane.palette > 0 { paletteSet.insert(plane.palette) }
      if try item.long(12) > 0 { warnings.insert("poses") }
    }
    for row in rows {
      ids.insert(try row.long(9))
      maskSet.insert(try row.long(10))
      depthSet.insert(try row.long(22))
      paletteSet.insert(try row.long(31))
      sketchSet.insert(try row.long(28))
      customSet.insert(try row.long(33))
    }
    paletteSet.remove(0)
    let palettes = !paletteSet.isEmpty && db.contains("tensors")
      ? try DrawThingsCLI.historyImages(database:copy,folder:folder,ids:paletteSet,kind:.palette) : [:]
    sketchSet.remove(0)
    let sketches = !sketchSet.isEmpty && db.contains("tensors")
      ? try DrawThingsCLI.historyMasks(database:copy,folder:folder,ids:sketchSet,sketch:true) : [:]
    customSet.remove(0)
    let customs = !customSet.isEmpty && db.contains("tensors")
      ? try DrawThingsCLI.historyImages(database:copy,folder:folder,ids:customSet,kind:.control) : [:]
    depthSet.remove(0)
    let depths = !depthSet.isEmpty && db.contains("tensors")
      ? try DrawThingsCLI.historyDepths(database:copy,folder:folder,ids:depthSet) : [:]
    maskSet.remove(0)
    var packedMasks = Set<URL>()
    let masks = !maskSet.isEmpty && db.contains("tensors")
      ? try DrawThingsCLI.historyMasks(database:copy,folder:folder,ids:maskSet,packed:{ _,w,h,values in
        let url = try NativeMask(width:w,height:h,bytes:values).write(to:folder)
        packedMasks.insert(url)
        return url
      }) : [:]
    ids.remove(0)
    let images = !ids.isEmpty && db.contains("tensors")
      ? try DrawThingsCLI.historyImages(database:copy,folder:folder,ids:ids) : [:]
    var sampleRates = [Int64:Int]()
    for item in try db.rows("dictitem_v_dflat_internal__","WHERE __pk1 = 'video_workspace_audio_rate'") {
      guard try item.string(1) == "video_workspace_audio_rate", try item.byte(3) == 1,
        let key = try item.string(0), let id = Int64(key), id > 0,
        let rate = Int(exactly:try item.long(5)), (8000...192000).contains(rate)
      else { warnings.insert("frecuencia de audio"); continue }
      sampleRates[id] = rate
    }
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
    // Draw Things resolves the main slider to the highest lineage at each
    // logical time. Process timestamps in order so moved ancestors already exist.
    // Native rows carry no explicit edge at a fork. Video Workspace also
    // saves the parent's lineage in its own Dflat dictionary namespace.
    var origins = [Key:Int64]()
    for value in try db.rows("dictitem_v_dflat_internal__","WHERE __pk1 = 'video_workspace_parent'") {
      guard try value.string(1) == "video_workspace_parent", try value.byte(3) == 1,
        let key = try value.string(0) else { continue }
      let parts = key.split(separator:",",omittingEmptySubsequences:false)
      guard parts.count == 2, let line = Int64(parts[0]), let time = Int64(parts[1]), time > 0 else { continue }
      origins[Key(lineage:line,time:time)] = try value.long(5)
    }
    var parents = [Key:UUID](), latest = [Int64:UUID]()
    var active:UUID?, highest:Int64 = -1, finalTime:Int64 = 0
    var lineHeads = [Int64:UUID]()
    if let first = rows.first, try first.long(1) == 1 {
      var blank = Workflow.emptyCanvas()
      blank.id = project
      blank.name = title
      var root = Revision(flow:blank,action:"Lienzo borrado",initial:true)
      root.date = Date(timeIntervalSince1970:0)
      entries.append(root)
      latest[0] = root.id
      parents[Key(lineage:0,time:0)] = root.id
    }
    var bytes = 0
    var priorText = [UUID:(line:Int64,edit:Int64)]()
    for row in rows {
      let line = try row.long(0), time = try row.long(1)
      guard line >= 0, time >= 0 else { throw HistoryBuffer.invalid }
      var w = try configuration(row,warnings:&warnings)
      w.name = title; w.id = project
      let edit = try row.long(12,-1), rawLine = try row.long(13,-1)
      let textLine = try rawLine >= 0 ? texts.resolve(rawLine) : (texts.newest ?? -1)
      var trail = [PromptPair]()
      if edit >= 0, let window = try texts.window(line:textLine,edit:edit) { trail = window.0 }
      let firstEdit = edit >= 0 && !trail.isEmpty ? edit - Int64(trail.count-1) : 0
      let pair = trail.last
      let positive = try row.string(98), negative = try row.string(99)
      w.prompt = positive ?? pair?.positive ?? ""
      w.negative = negative ?? pair?.negative ?? ""
      bytes += w.prompt.utf8.count + w.negative.utf8.count + (w.encoderPrompts?.byteCount ?? 0)
      guard bytes <= ProjectArchive.limit else { throw CocoaError(.fileReadTooLarge) }
      if edit > 0 && pair == nil && positive == nil { warnings.insert("ediciones de texto") }
      let key = Key(lineage:line,time:time)
      let main = try row.long(9)
      let mask = try row.long(10)
      let depth = try row.long(22)
      let palette = try row.long(31)
      var colorPlanes = [(URL,CGRect)]()
      let sketch = try row.long(28)
      var sketchPlanes = [(URL,CGRect)]()
      let custom = try row.long(33)
      let sources = layers[key] ?? [Plane(id:main,mask:mask,depth:depth,palette:palette,sketch:sketch,custom:custom,placement:nil)]
      var customPlanes = [(URL,CGRect)]()
      var depthPlanes = [(URL,CGRect)]()
      let offset = try CGPoint(x:Int(row.value(42,Int32(0))),y:Int(row.value(43,Int32(0))))
      let zoom = try row.value(44,Int32(120))
      let unit = CGRect(x:0,y:0,width:1,height:1)
      var planes = [Workflow.Layer](), selections = [(URL,CGRect)]()
      var incomplete = false
      var restoredPaint:Int64 = 0
      let draft = strokes["\(line),\(time)"]
      let generated = try row.byte(23,1) != 0
      for (index,source) in sources.enumerated() {
        let name = "Capa " + String(index+1)
        let rect = try source.placement?.rect(canvas:w.imageSize,offset:offset,zoom:zoom)
        if let url = images[source.id] {
          if !generated, offset == .zero, zoom == 120, let edit = source.edit,
            let original = images[edit.original], let layer = edit.layer(original),
            !edit.base || (index == 0 && w.image == nil) {
            if edit.paint == true, !edit.base, draft?.paint == source.id, restoredPaint == 0,
              draft?.lines.contains(where:{ !$0.mask && !$0.erase }) == true {
              restoredPaint = source.id
              w.paintPlane = Workflow.PlaneSettings(visible:true,opacity:layer.opacity)
            } else if edit.base {
              w.image = original
              w.basePlane = Workflow.PlaneSettings(visible:true,opacity:layer.opacity)
            } else { planes.append(layer) }
          } else if let rect {
            if source.edit != nil { warnings.insert("ajustes de capa") }
            planes.append(Workflow.Layer(url:url,x:rect.midX-0.5,y:rect.midY-0.5,nativeExtent:rect.size,name:name))
          } else if planes.isEmpty && w.image == nil { w.image = url }
          else { planes.append(Workflow.Layer(url:url,name:name)) }
        } else if source.id > 0 {
          incomplete = true
          warnings.insert("imágenes ausentes")
        }
        if let url = palettes[source.palette] { colorPlanes.append((url,rect ?? unit)) }
        else if source.palette > 0 { warnings.insert("paletas") }
        if let url = sketches[source.sketch] { sketchPlanes.append((url,rect ?? unit)) }
        else if source.sketch > 0 { warnings.insert("bocetos") }
        if let url = customs[source.custom] { customPlanes.append((url,rect ?? unit)) }
        else if source.custom > 0 { warnings.insert("imágenes de control") }
        if let url = depths[source.depth] { depthPlanes.append((url,rect ?? unit)) }
        else if source.depth > 0 { warnings.insert("profundidad") }
        if let url = masks[source.mask] { selections.append((url,rect ?? unit)) }
        else if source.mask > 0 { warnings.insert("máscaras") }
      }
      if colorPlanes.isEmpty && palette > 0 {
        if let url = palettes[palette] { colorPlanes.append((url,unit)) }
        else { warnings.insert("paletas") }
      }
      if !colorPlanes.isEmpty {
        w.palette = try ColorGrid.sample(colorPlanes,canvas:w.imageSize)
      }
      if sketchPlanes.isEmpty && sketch > 0 {
        if let url = sketches[sketch] { sketchPlanes.append((url,unit)) }
        else { warnings.insert("bocetos") }
      }
      if sketchPlanes.count == 1, sketchPlanes[0].1 == unit {
        w.sketch = Workflow.Sketch(image:sketchPlanes[0].0)
      } else if !sketchPlanes.isEmpty {
        let url = folder.appendingPathComponent(UUID().uuidString + ".png")
        try TensorPlacement.mask(sketchPlanes,canvas:w.imageSize,sketch:true).write(to:url)
        w.sketch = Workflow.Sketch(image:url)
      }
      if customPlanes.isEmpty && custom > 0 {
        w.controlImage = customs[custom]
        if w.controlImage == nil { warnings.insert("imágenes de control") }
      } else if customPlanes.count == 1, customPlanes[0].1 == unit {
        w.controlImage = customPlanes[0].0
      } else if !customPlanes.isEmpty {
        var control = Workflow.emptyCanvas()
        control.imageSize = w.imageSize
        control.layers = customPlanes.map { url,rect in
          Workflow.Layer(url:url,x:rect.midX-0.5,y:rect.midY-0.5,nativeExtent:rect.size)
        }
        let url = folder.appendingPathComponent(UUID().uuidString + ".png")
        try TensorPlacement.render(control).write(to:url)
        w.controlImage = url
      }
      if depthPlanes.isEmpty && depth > 0 {
        w.depthImage = depths[depth]
        if w.depthImage == nil { warnings.insert("profundidad") }
      } else if depthPlanes.count == 1, depthPlanes[0].1 == unit {
        w.depthImage = depthPlanes[0].0
      } else if !depthPlanes.isEmpty {
        let url = folder.appendingPathComponent(UUID().uuidString + ".png")
        try TensorPlacement.mask(depthPlanes,canvas:w.imageSize,depth:true).write(to:url)
        w.depthImage = url
      }
      if !planes.isEmpty { w.layers = planes }
      if selections.isEmpty, let url = masks[mask] { selections.append((url,unit)) }
      if selections.contains(where:{ packedMasks.contains($0.0) }) {
        if selections.count == 1, selections[0].1 == unit {
          w.maskImage = selections[0].0
        } else {
          var merged = try NativeMask.blank(w.imageSize)
          for (url,rect) in selections {
            if packedMasks.contains(url) {
              merged.place(try NativeMask(reading:url),in:rect)
            } else {
              let binary = folder.appendingPathComponent(UUID().uuidString + ".png")
              try TensorPlacement.mask([(url,rect)],canvas:w.imageSize).write(to:binary)
              merged.place(try NativeMask(reading:binary,binary:true),in:unit)
            }
          }
          w.maskImage = try merged.write(to:folder)
        }
        w.packedMask = true
      } else if selections.count == 1, selections[0].1 == unit { w.maskImage = selections[0].0 }
      else if !selections.isEmpty {
        let url = folder.appendingPathComponent(UUID().uuidString + ".png")
        try TensorPlacement.mask(selections,canvas:w.imageSize).write(to:url)
        w.maskImage = url
      }
      if let draft, !generated, offset == .zero, zoom == 120 {
        let restoreMask = draft.mask > 0 && selections.count == 1 && selections[0].1 == unit &&
          sources.contains(where:{ $0.mask == draft.mask }) &&
          draft.lines.contains(where:{ $0.mask && !$0.erase })
        if restoreMask { w.maskImage = nil }
        let lines = draft.lines.filter { $0.mask ? restoreMask : restoredPaint > 0 }
        if !lines.isEmpty { w.strokes = lines }
      }
      if try row.number(40) > sources.count || (row.number(40) > 0 && layers[key] == nil) {
        incomplete = true
        warnings.insert("capas ausentes")
      }
      let moodCount = try row.number(58)
      if moodCount > 0 {
        let board = (boards[key] ?? []).compactMap { item in
          moods[item.id].map { Workflow.Mood(url:$0,weight:item.weight) }
        }
        if !board.isEmpty { w.moodboard = board }
        if board.count != moodCount { warnings.insert("tablero de referencias") }
      }
      let actions = ["Edición","Generación","Imagen importada","Pincel","Máscara","Boceto","Tablero de referencias","Profundidad","Lienzo borrado"]
      let reason = try row.number(108)
      let action = actions.indices.contains(reason) && reason > 0 ? actions[reason] : (generated ? "Generación" : "Edición")
      var result:URL?
      if generated && !incomplete && w.hasReference {
        if planes.isEmpty { result = w.image }
        else if w.image == nil, planes.count == 1, let only = planes.first,
          only.x == 0, only.y == 0, only.nativeExtent == unit.size {
          // Retain the original PNG when the tensor already covers the canvas.
          // Rendering at the requested canvas size would lose upscaled pixels.
          result = only.url
        } else {
          let url = folder.appendingPathComponent(UUID().uuidString + ".png")
          try autoreleasepool { try TensorPlacement.render(w).write(to:url) }
          result = url
        }
      }
      guard parents[key] == nil else { throw HistoryBuffer.invalid }
      let origin = origins[key].flatMap { parents[Key(lineage:$0,time:time-1)] }
      let parent = parents[Key(lineage:line,time:time-1)] ?? origin ?? latest[time-1]
      if time > 0 && parent == nil { warnings.insert("saltos en el historial") }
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
                model:w.model,duration:clip.duration,recordedRate:sampleRates[audio])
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
      lineHeads[line] = entry.id
      if line >= highest { highest = line; active = entry.id; finalTime = time }
      entries.append(entry)
    }
    for (id,indices) in clipIndices where indices.count != clips[id]?.count {
      warnings.insert("cuadros ausentes")
    }
    guard var selected = active ?? entries.last?.id else { throw HistoryBuffer.invalid }
    var head:UUID?
    if let seek = cursors["image_seek_to"], !rows.isEmpty {
      let line = cursors["image_seek_to_lineage"]
      let target = line.map { parents[Key(lineage:$0,time:seek)] } ?? latest[min(max(0,seek),finalTime)]
      if let target {
        selected = target
        // A stored lineage can point to a shared ancestor of the main branch.
        let onMain = seek <= finalTime && latest[seek] == selected
        let candidate = onMain ? active : (line.flatMap { lineHeads[$0] } ?? active)
        if candidate != selected, ProjectHistory(entries,project:project).ancestry(of:candidate).contains(where:{ $0.id == selected }) {
          head = candidate
        }
      } else { warnings.insert("posición de la imagen") }
    }
    try ProjectArchive(active:selected,entries:entries.reversed(),head:head,editor:editor).export(to:destination)
    let suffix = warnings.isEmpty ? "" : " · Sin recuperar por completo · " + warnings.sorted().joined(separator:", ")
    return "Proyecto importado · \(entries.count) versiones" + suffix
  }
}
