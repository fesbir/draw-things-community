import DrawThingsCLILib
import FlatBuffers
import Foundation
import SQLite3
import TextHistory

// An independent snapshot, never an update to an existing database.
// Slots correspond to Libraries/History/Sources/{tensor_history,tensor_data}.fbs.
private extension FlatBufferBuilder {
  mutating func put<T:Scalar>(_ slot:Int, _ value:T?) {
    add(element:value,at:VOffset(4 + 2 * slot))
  }
  mutating func ref(_ slot:Int,_ value:Offset) {
    add(offset:value,at:VOffset(4 + 2 * slot))
  }
  mutating func done(_ start:UOffset) -> Offset { Offset(offset:endTable(at:start)) }
}

struct NativeSnapshot: Codable, LocalImportRequest {
  let flow: Workflow
  let png: URL?
  let mask: URL?
  let destination: URL

  static func prepare(_ flow:Workflow,in folder:URL,destination:URL) throws -> Self {
    guard flow.mode == .still, flow.validParameters else { throw CocoaError(.fileWriteUnknown) }
    var png:URL?, mask:URL?
    if flow.hasReference {
      let url = folder.appendingPathComponent("canvas.png")
      try composite(flow).write(to:url,options:.withoutOverwriting)
      png = url
    }
    if let raster = try canvasMask(flow) {
      mask = try NativeMask(width:raster.width,height:raster.height,bytes:raster.bytes).write(to:folder)
    }
    return Self(flow:flow,png:png,mask:mask,destination:destination)
  }

  static func run() -> Int32 {
    do {
      let request = try JSONDecoder().decode(Self.self,from:FileHandle.standardInput.readDataToEndOfFile())
      try request.write()
      return 0
    } catch { print(error.localizedDescription); return 1 }
  }

  private func node(hasPlane:Bool) throws -> Data {
    let w = flow, e = w.extras ?? EngineOptions()
    var b = FlatBufferBuilder()
    var refs = [Int:Offset]()
    for (slot,value) in [(8,w.modelDisabled ? nil : w.model),(20,w.upscaler),
      (34,w.restoreFace == true ? Workflow.restorationFiles.first : nil),(45,e.refinerModel),
      (98,w.prompt),(99,w.negative)] {
      if let value { refs[slot] = b.create(string:value) }
    }
    for (slot,draft) in [(83,w.encoderPrompts?.clipL),(85,w.encoderPrompts?.openClipG),(95,w.encoderPrompts?.t5)] {
      if let draft { refs[slot+1] = b.create(string:draft.text) }
    }
    for control in [false,true] {
      var items = [Offset]()
      for (file,weight) in w.adapterWeights(control:control).sorted(by:{ $0.key < $1.key }) {
        guard Preset.validFile(file) else { throw CocoaError(.fileWriteUnknown) }
        let name = b.create(string:file)
        let settings = w.controlSettings?[file] ?? ControlSettings()
        let blocks = settings.parameters["targetBlocks"] as? [String] ?? []
        let targets = control && !blocks.isEmpty ? b.createVector(ofStrings:blocks) : nil
        let start = b.startTable(with:control ? 10 : 3)
        b.ref(0,name); b.put(1,Float(weight))
        if control {
          let input = settings.input.lowercased()
          guard let code = (0...18).first(where:{ input.isEmpty || DrawThingsCLI.historyControlInput($0) == input })
          else { throw TrainingError("Entrada de Control desconocida.") }
          b.put(2,Float(settings.start)); b.put(3,Float(settings.end)); b.put(4,settings.noPrompt ?? false)
          b.put(5,settings.pooling); b.put(6,Float(settings.downsampling))
          b.put(7,Int8(ControlSettings.Priority.allCases.firstIndex(of:settings.priority) ?? 0))
          if let targets { b.ref(8,targets) }
          b.put(9,Int8(code))
        } else {
          b.put(2,Int8(["all","base","refiner"].firstIndex(of:w.adapterModes?[file] ?? "all") ?? 0))
        }
        items.append(b.done(start))
      }
      if !items.isEmpty { refs[control ? 27 : 30] = b.createVector(ofOffsets:items) }
    }
    let start = b.startTable(with:123)
    for slot in refs.keys.sorted() { if let offset = refs[slot] { b.ref(slot,offset) } }
    b.put(0,Int64(0)); b.put(1,Int64(hasPlane ? 1 : 0))
    b.put(2,UInt16(w.width/64)); b.put(3,UInt16(w.height/64))
    b.put(4,UInt32(w.seed)); b.put(5,UInt32(w.steps))
    b.put(6,Float(w.guidance ?? 1)); b.put(7,Float(w.strength ?? 1))
    b.put(11,Int64(Date().timeIntervalSince1970 * 1_000_000))
    b.put(12,Int64(0)); b.put(13,Int64(0)); b.put(15,Int8(w.sampler ?? 0))
    b.put(16,e.hiresFix); b.put(17,e.hiresFixWidth.map { $0/64 }); b.put(18,e.hiresFixHeight.map { $0/64 })
    b.put(23,false); b.put(25,Int8(w.effectiveNoiseMode?.rawValue ?? 0))
    b.put(26,e.clipSkip.map(UInt32.init)); b.put(38,e.negativePromptForImagePrior)
    b.put(39,e.imagePriorSteps); b.put(40,Int32(hasPlane ? 1 : 0)); b.put(44,Int32(120))
    b.put(46,e.originalImageHeight.map(UInt32.init)); b.put(47,e.originalImageWidth.map(UInt32.init))
    b.put(48,e.cropTop); b.put(49,e.cropLeft)
    b.put(50,e.targetImageHeight.map(UInt32.init)); b.put(51,e.targetImageWidth.map(UInt32.init))
    b.put(54,e.zeroNegativePrompt); b.put(56,e.negativeOriginalImageHeight.map(UInt32.init))
    b.put(57,e.negativeOriginalImageWidth.map(UInt32.init)); b.put(60,e.motionScale)
    b.put(64,w.maskOutset.map(Int32.init)); b.put(67,e.stage2Steps)
    b.put(70,w.tiles); b.put(75,w.preserve); b.put(76,w.diffusionTiles)
    for (slot,geometry) in [(71,w.decodeGeometry),(77,w.diffusionGeometry)] {
      if let g = geometry {
        b.put(slot,UInt16(g.width/64)); b.put(slot+1,UInt16(g.height/64)); b.put(slot+2,UInt16(g.overlap/64))
      }
    }
    b.put(80,w.upscaleFactor.map(UInt8.init)); b.put(82,e.t5TextEncoder)
    b.put(83,w.encoderPrompts?.clipL?.enabled); b.put(85,w.encoderPrompts?.openClipG?.enabled)
    b.put(87,e.speedUpWithGuidanceEmbed); b.put(89,w.dynamicShift)
    b.put(91,e.teaCacheStart); b.put(92,e.teaCacheEnd); b.put(94,e.teaCache)
    b.put(95,w.encoderPrompts?.t5?.enabled); b.put(97,e.teaCacheMaxSkipSteps)
    b.put(102,(e.causalInference ?? 0) > 0); b.put(103,e.causalInference); b.put(104,e.causalInferencePad)
    b.put(105,e.cfgZeroStar); b.put(106,e.cfgZeroInitSteps); b.put(108,Int32(hasPlane ? 2 : 8))
    b.put(109,Int8(["disabled","h264","h265","jpeg"].firstIndex(of:e.compressionArtifacts ?? "disabled") ?? 0))
    b.put(112,Int8(e.colorCalibration == "lab" ? 1 : 0)); b.put(113,e.expandPromptToJson)
    b.put(115,e.usesSolAttention); b.put(116,e.solAttentionStart); b.put(118,e.snapback); b.put(122,e.snapbackShadeMatch)
    let floats:[(Int,Double?)] = [(19,e.hiresFixStrength),(24,e.imageGuidanceScale),(32,w.maskBlur),
      (37,e.clipWeight),(52,e.aestheticScore),(53,e.negativeAestheticScore),(55,e.refinerStart),
      (61,e.guidingFrameNoise),(62,e.startFrameGuidance),(65,e.sharpness),(66,w.shift),
      (68,e.stage2Guidance),(69,e.stage2Shift),(74,e.stochasticSamplingGamma),(88,e.guidanceEmbed),
      (93,e.teaCacheThreshold),(110,e.compressionArtifactsQuality),(114,e.shiftForAudio),
      (117,e.solAttentionTau),(119,e.snapbackPixelDifference),(120,e.snapbackBlur),(121,e.snapbackFeather)]
    for (slot,value) in floats {
      if let value {
        guard Float(value).isFinite else { throw TrainingError("Parámetro fuera de intervalo.") }
        b.put(slot,Float(value))
      }
    }
    let root = b.done(start)
    b.finish(offset:root)
    return b.data
  }

  private func plane(_ image:Int64,_ mask:Int64) -> Data {
    var b = FlatBufferBuilder()
    let start = b.startTable(with:15)
    b.put(0,Int64(0)); b.put(1,Int64(1)); b.put(2,Int64(0))
    b.put(5,Int32(flow.width)); b.put(6,Int32(flow.height)); b.put(7,Int32(120))
    b.put(8,image); b.put(9,mask)
    let root = b.done(start)
    b.finish(offset:root)
    return b.data
  }

  private func write() throws {
    let fm = FileManager.default
    guard flow.mode == .still, flow.validParameters, flow.modelDisabled || Preset.validFile(flow.model),
      destination.isFileURL, destination.pathExtension == "sqlite3",
      !fm.fileExists(atPath:destination.path) else { throw CocoaError(.fileWriteInvalidFileName) }
    if let png { try ProjectArchive.check(png) }
    let binary = try mask.map { try NativeMask(reading:$0) }
    if let binary, binary.width != flow.width || binary.height != flow.height { throw CocoaError(.fileReadCorruptFile) }
    let folder = destination.deletingLastPathComponent().appendingPathComponent(".vw-" + UUID().uuidString)
    try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:folder) }
    let file = folder.appendingPathComponent("snapshot.sqlite3")
    let imageID = png == nil ? 0 : Int64.random(in:100_000_000...299_999_999)
    let maskID = binary == nil ? 0 : Int64.random(in:300_000_000...599_999_999)
    let hasPlane = imageID != 0 || maskID != 0
    if hasPlane {
      try DrawThingsCLI.writeHistoryCanvas(database:file,png:png,mask:binary?.bytes,
        width:flow.width,height:flow.height,imageID:imageID,maskID:maskID)
    }
    try records(file,hasPlane:hasPlane,image:imageID,mask:maskID)
    guard !fm.fileExists(atPath:file.path+"-wal"), !fm.fileExists(atPath:file.path+"-journal")
    else { throw CocoaError(.fileWriteUnknown) }
    try fm.moveItem(at:file,to:destination)
  }

  private func records(_ file:URL,hasPlane:Bool,image:Int64,mask:Int64) throws {
    var db:OpaquePointer?
    defer { sqlite3_close(db) }
    let error = CocoaError(.fileWriteUnknown)
    guard sqlite3_open(file.path,&db) == SQLITE_OK else { throw error }
    func sql(_ command:String) throws {
      guard sqlite3_exec(db,command,nil,nil,nil) == SQLITE_OK else { throw error }
    }
    func insert(_ name:String,_ time:Int,_ data:Data) throws {
      let plane = name == "tensordata"
      let index = plane ? ", __pk2 INTEGER" : ""
      let keys = plane ? "__pk0,__pk1,__pk2" : "__pk0,__pk1"
      try sql("CREATE TABLE \(name)(rowid INTEGER PRIMARY KEY AUTOINCREMENT,__pk0 INTEGER,__pk1 INTEGER\(index),p BLOB,UNIQUE(\(keys)))")
      var stmt:OpaquePointer?
      defer { sqlite3_finalize(stmt) }
      let values = plane ? "0,1,0" : "0,\(time)"
      guard data.count <= 16 << 20,
        sqlite3_prepare_v2(db,"INSERT INTO \(name)(\(keys),p) VALUES(\(values),?)",-1,&stmt,nil) == SQLITE_OK else { throw error }
      try data.withUnsafeBytes { bytes in
        guard sqlite3_bind_blob(stmt,1,bytes.baseAddress,Int32(bytes.count),unsafeBitCast(-1,to:sqlite3_destructor_type.self)) == SQLITE_OK,
          sqlite3_step(stmt) == SQLITE_DONE else { throw error }
      }
    }
    try sql("PRAGMA journal_mode=DELETE; BEGIN IMMEDIATE")
    let text = TextHistoryNode(lineage:0,logicalTime:0,startPositiveText:flow.prompt,startNegativeText:flow.negative)
    try insert("texthistorynode",0,text.toData())
    try insert("tensorhistorynode",hasPlane ? 1 : 0,try node(hasPlane:hasPlane))
    if hasPlane { try insert("tensordata",1,plane(image,mask)) }
    try sql("COMMIT")
  }
}
