import AppKit
import CryptoKit
import DrawThingsCLILib
import FlatBuffers
import Foundation
import SQLite3
import SQLiteDflat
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

// TensorData stores a positioned bitmap. Keep the untransformed tensor and
// editable properties separately for transforms the native schema cannot express.
// This record deliberately has no URLs or paths.
struct NativeLayerInfo:Codable {
  var image:Int64 = 0
  var original:Int64 = 0
  var base:Bool
  var name:String?
  var opacity:Double
  var scale:Double?
  var angle:Double?
  var x:Double?
  var y:Double?
  var extent:CGSize?
  var bounds:CGRect
  var paint:Bool?

  func layer(_ url:URL) -> Workflow.Layer? {
    let item = Workflow.Layer(url:url,opacity:opacity,scale:scale,angle:angle,x:x,y:y,
      nativeExtent:extent,name:name)
    guard item.validGeometry, opacity > 0, opacity <= 1,
      (name?.utf8.count ?? 0) <= 4096 else { return nil }
    return item
  }
}

// Never include private clipping file URLs in the dictionary. When a plane
// depends on a raster selection, retain its rendered tensor instead.
struct NativeStrokes:Codable {
  let paint:Int64
  let mask:Int64
  let lines:[Workflow.Stroke]
  var valid:Bool {
    !lines.isEmpty && lines.allSatisfy { line in
      line.clip == nil && (line.mask ? mask : paint) > 0 &&
        (0...4).contains(line.width) && [line.red,line.green,line.blue].allSatisfy { (0...1).contains($0) } &&
        line.points.allSatisfy { abs($0.x) < 100 && abs($0.y) < 100 }
    }
  }
}

struct NativeSnapshot: Codable, LocalImportRequest {
  let flow: Workflow
  let png: URL?
  let mask: URL?
  let destination: URL

  struct InputPlane:Codable {
    let png:URL
    let original:URL
    let info:NativeLayerInfo
  }
  var planes:[InputPlane]?

  struct Frame:Codable {
    let id:UUID
    let parent:UUID?
    let date:Date
    let generated:Bool
    let edits:[PromptPair]?
    let canvas:NativeSnapshot
    var action:String?
    var clip:ClipFrame?

    var reason:Int32 {
      if generated { return 1 }
      switch action {
      case "Imagen importada","Capa añadida": return 2
      case "Pincel","Goma": return 3
      case "Máscara","Máscara importada": return 4
      case "Boceto","Boceto importado","Borrar boceto": return 5
      case "Tablero de referencias","Referencia añadida","Referencias añadidas": return 6
      case "Profundidad","Mapa de profundidad": return 7
      case "Lienzo borrado","Limpieza": return 8
      case nil: return canvas.png == nil && canvas.mask == nil && canvas.planes == nil ? 8 : 2
      default: return 0
      }
    }
  }
  var frames:[Frame]?
  var active:UUID?
  var head:UUID?
  var editor:PromptHistory?

  static func prepare(_ archive:ProjectArchive,in folder:URL,destination:URL) throws -> Self {
    guard let active = archive.entries.first(where:{ $0.id == archive.active }) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    if let problem = archive.clipExportProblem { throw TrainingError(problem) }
    var request = Self(flow:active.flow,png:nil,mask:nil,destination:destination)
    request.active = active.id
    request.head = archive.head
    request.editor = archive.editor
    request.frames = try archive.entries.map { revision in
      try autoreleasepool {
        let canvas = try prepare(revision.flow,in:folder,destination:destination,result:revision.output,recorded:revision.clip != nil)
        return Frame(id:revision.id,parent:revision.parent,date:revision.date,
          generated:revision.isGeneration,edits:revision.promptEdits,canvas:canvas,action:revision.action ?? "Edición",clip:revision.clip)
      }
    }
    return request
  }

  static func prepare(_ flow:Workflow,in folder:URL,destination:URL,result:URL? = nil,recorded:Bool = false) throws -> Self {
    guard flow.mode == .still || recorded, flow.validParameters else { throw CocoaError(.fileWriteUnknown) }
    var png:URL?, mask:URL?
    if let result {
      try ProjectArchive.check(result)
      guard result.pathExtension.lowercased() == "png" else { throw CocoaError(.fileReadUnsupportedScheme) }
      png = result
    }
    if let raster = try canvasMask(flow) {
      mask = try NativeMask(width:raster.width,height:raster.height,bytes:raster.bytes).write(to:folder)
    }
    var request = Self(flow:flow,png:png,mask:mask,destination:destination)
    if result == nil && flow.hasReference {
      request.planes = try preparePlanes(flow,in:folder)
    }
    return request
  }

  private static func preparePlanes(_ flow:Workflow,in folder:URL) throws -> [InputPlane] {
    let size = CGSize(width:flow.width,height:flow.height)
    let canvas = CGRect(origin:.zero,size:size)
    func save(_ data:Data) throws -> URL {
      let url = folder.appendingPathComponent(UUID().uuidString + ".png")
      try data.write(to:url,options:.withoutOverwriting)
      return url
    }
    var result = [InputPlane]()
    func append(_ layer:Workflow.Layer,base:Bool) throws {
      guard layer.visible, layer.opacity > 0 else { return }
      guard layer.validGeometry, layer.opacity <= 1, layer.url.isFileURL,
        let source = NSImage(contentsOf:layer.url), source.size.width > 0, source.size.height > 0,
        let cg = source.cgImage(forProposedRect:nil,context:nil,hints:nil),
        cg.width <= 16384, cg.height <= 16384, cg.width * cg.height <= 64_000_000,
        let data = NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])
      else { throw CocoaError(.fileReadCorruptFile) }
      let original = try save(data)
      let extent = layer.displaySize(in:size,source:source.size)
      let zoom = layer.scale ?? 1
      let width = extent.width * zoom, height = extent.height * zoom
      var bounds = CGRect(x:((0.5 + (layer.x ?? 0))*size.width-width/2).rounded(),
        y:((0.5 + (layer.y ?? 0))*size.height-height/2).rounded(),
        width:max(1,width.rounded()),height:max(1,height.rounded()))
      var rendered = original
      if (layer.angle ?? 0) != 0 || layer.opacity < 1 ||
        bounds.width > 1000*size.width || bounds.height > 1000*size.height {
        var isolated = flow
        isolated.image = nil
        isolated.layers = [layer]
        isolated.strokes = nil
        rendered = try save(composite(isolated))
        bounds = canvas
      }
      let info = NativeLayerInfo(base:base,name:layer.name,opacity:layer.opacity,scale:layer.scale,
        angle:layer.angle,x:layer.x,y:layer.y,extent:layer.nativeExtent,bounds:bounds)
      result.append(InputPlane(png:rendered,original:original,info:info))
    }
    if flow.hasBase, let url = flow.image {
      try append(Workflow.Layer(url:url,opacity:flow[.base].opacity),base:true)
    }
    for layer in flow.layers ?? [] {
      try autoreleasepool { try append(layer,base:false) }
    }
    if flow.hasPaint {
      var isolated = flow
      isolated.image = nil
      isolated.layers = nil
      isolated.paintPlane = nil
      let original = try save(composite(isolated))
      let opacity = flow[.paint].opacity
      isolated.paintPlane = flow.paintPlane
      let rendered = opacity == 1 ? original : try save(composite(isolated))
      let info = NativeLayerInfo(base:false,name:"Trazos",opacity:opacity,bounds:canvas,paint:true)
      result.append(InputPlane(png:rendered,original:original,info:info))
    }
    return result
  }

  static func run() -> Int32 {
    do {
      let request = try JSONDecoder().decode(Self.self,from:FileHandle.standardInput.readDataToEndOfFile())
      try request.write()
      return 0
    } catch { print(error.localizedDescription); return 1 }
  }

  private struct Position {
    let line:Int64
    let time:Int64
  }

  private func node(_ frame:Frame,at pos:Position,textLine:Int64,edits:Int64,count:Int,clipID:Int64?) throws -> Data {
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
    b.put(0,pos.line); b.put(1,pos.time)
    b.put(2,UInt16(w.width/64)); b.put(3,UInt16(w.height/64))
    b.put(4,UInt32(w.seed)); b.put(5,UInt32(w.steps))
    b.put(6,Float(w.guidance ?? 1)); b.put(7,Float(w.strength ?? 1))
    guard let stamp = Int64(exactly:(frame.date.timeIntervalSince1970 * 1_000_000).rounded()) else {
      throw CocoaError(.fileWriteUnknown)
    }
    b.put(11,stamp)
    b.put(12,edits); b.put(13,textLine); b.put(15,Int8(w.sampler ?? 0))
    b.put(16,e.hiresFix); b.put(17,e.hiresFixWidth.map { $0/64 }); b.put(18,e.hiresFixHeight.map { $0/64 })
    b.put(23,frame.generated); b.put(25,Int8(w.effectiveNoiseMode?.rawValue ?? 0))
    b.put(26,e.clipSkip.map(UInt32.init)); b.put(38,e.negativePromptForImagePrior)
    b.put(39,e.imagePriorSteps); b.put(40,Int32(count)); b.put(44,Int32(120))
    b.put(46,e.originalImageHeight.map(UInt32.init)); b.put(47,e.originalImageWidth.map(UInt32.init))
    b.put(48,e.cropTop); b.put(49,e.cropLeft)
    b.put(50,e.targetImageHeight.map(UInt32.init)); b.put(51,e.targetImageWidth.map(UInt32.init))
    b.put(54,e.zeroNegativePrompt); b.put(56,e.negativeOriginalImageHeight.map(UInt32.init))
    b.put(57,e.negativeOriginalImageWidth.map(UInt32.init)); b.put(60,e.motionScale)
    if let clipID, let clip = frame.clip {
      b.put(100,clipID); b.put(101,Int32(clip.index)); b.put(111,clip.audio != nil)
      b.put(63,UInt32(w.mode == .still ? clip.count : w.frames))
    }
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
    b.put(105,e.cfgZeroStar); b.put(106,e.cfgZeroInitSteps); b.put(108,frame.reason)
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

  private struct TensorPlane {
    var image:Int64 = 0
    var mask:Int64 = 0
    var info:NativeLayerInfo?
  }

  private func plane(_ tensor:TensorPlane,index:Int,at pos:Position) -> Data {
    var b = FlatBufferBuilder()
    let start = b.startTable(with:15)
    b.put(0,pos.line); b.put(1,pos.time); b.put(2,Int64(index))
    let bounds = tensor.info?.bounds ?? CGRect(x:0,y:0,width:flow.width,height:flow.height)
    b.put(3,Int32(bounds.origin.x)); b.put(4,Int32(bounds.origin.y))
    b.put(5,Int32(bounds.width)); b.put(6,Int32(bounds.height)); b.put(7,Int32(120))
    b.put(8,tensor.image); b.put(9,tensor.mask)
    let root = b.done(start)
    b.finish(offset:root)
    return b.data
  }

  // Draw Things seeks to the highest lineage at a given logical time.
  // Assign the entire preferred path first, then each remaining stem up to
  // its already assigned ancestor. Never infer a parent from the date.
  private func positions(_ items:[Frame],selected:UUID) throws -> [UUID:Position] {
    let invalid = TrainingError("No se puede reconstruir el árbol de versiones.")
    guard !items.isEmpty, items.count <= 50_000, Set(items.map(\.id)).count == items.count,
      Set(items.map { $0.canvas.flow.id }).count == 1 else { throw invalid }
    let byID = Dictionary(uniqueKeysWithValues:items.map { ($0.id,$0) })
    let parents = Set(items.compactMap(\.parent))
    guard byID[selected] != nil, parents.allSatisfy({ byID[$0] != nil }) else { throw invalid }
    var children = [UUID:UUID]()
    for item in items.reversed() {
      if let parent = item.parent { children[parent] = item.id }
    }
    var tip = head ?? selected
    var seen = Set<UUID>()
    while let next = children[tip] {
      guard seen.insert(tip).inserted else { throw invalid }
      tip = next
    }
    let tips = items.filter { !parents.contains($0.id) && $0.id != tip }.map(\.id)
    var result = [UUID:Position]()
    for (i,end) in ([tip] + tips).enumerated() {
      var path = [UUID]()
      var node:UUID? = end
      while let id = node, result[id] == nil {
        guard let frame = byID[id], path.count < items.count else { throw invalid }
        path.append(id)
        node = frame.parent
      }
      var time = node.flatMap { result[$0]?.time }.map { $0+1 } ?? 0
      for id in path.reversed() {
        result[id] = Position(line:Int64(tips.count-i),time:time)
        time += 1
      }
      if i == 0 && result[selected] == nil { throw invalid }
    }
    guard result.count == items.count else { throw invalid }
    return result
  }

  private struct ClipRecord {
    let id:Int64
    let info:ClipFrame
    let size:ImageSize
    var indices = Set<Int>()
    var rate:Int?
    var audioID:Int64 { info.audio == nil ? 0 : 1_800_000_000 + id }

    func encode() -> Data {
      var b = FlatBufferBuilder()
      let start = b.startTable(with:6)
      b.put(0,id); b.put(1,Int32(info.count)); b.put(2,info.fps)
      b.put(3,Int32(size.width)); b.put(4,Int32(size.height)); b.put(5,audioID)
      let root = b.done(start)
      b.finish(offset:root)
      return b.data
    }
  }

  private func clipRecords(_ items:[Frame]) throws -> [UUID:ClipRecord] {
    var groups = [UUID:ClipRecord]()
    let invalid = TrainingError("Hay cuadros ausentes, repetidos o incompatibles en el clip.")
    for item in items {
      guard let clip = item.clip else { continue }
      let size = item.canvas.flow.imageSize
      guard clip.valid, size.valid, item.canvas.png != nil || item.canvas.planes?.isEmpty == false,
        (1...50000).contains(item.canvas.flow.frames) else { throw invalid }
      if groups[clip.group] == nil {
        groups[clip.group] = ClipRecord(id:Int64(groups.count+1),info:clip,size:size)
      }
      guard groups[clip.group]?.size == size, groups[clip.group]?.info.count == clip.count,
        groups[clip.group]?.info.fps == clip.fps, groups[clip.group]?.info.audio == clip.audio,
        groups[clip.group]?.indices.insert(clip.index).inserted == true else { throw invalid }
    }
    for group in groups.values {
      guard group.indices.count == group.info.count else { throw invalid }
      if let url = group.info.audio {
        guard url.pathExtension.lowercased() == "wav" else { throw TrainingError("La pista del clip debe ser WAV.") }
        try ProjectArchive.check(url)
      }
    }
    return groups
  }

  private func write() throws {
    let fm = FileManager.default
    guard destination.isFileURL, destination.pathExtension == "sqlite3",
      !fm.fileExists(atPath:destination.path) else { throw CocoaError(.fileWriteInvalidFileName) }
    let single = Frame(id:UUID(),parent:nil,date:Date(),generated:false,edits:nil,canvas:self)
    let items = frames ?? [single]
    let selected = active ?? single.id
    var addresses = try positions(items,selected:selected)
    if frames == nil && (png != nil || mask != nil || planes != nil) {
      addresses[selected] = Position(line:0,time:1)
    }
    guard editor?.valid != false, let cursor = addresses[selected] else { throw CocoaError(.fileWriteUnknown) }
    let folder = destination.deletingLastPathComponent().appendingPathComponent(".vw-" + UUID().uuidString)
    try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:folder) }
    let file = folder.appendingPathComponent("snapshot.sqlite3")
    var clips = try clipRecords(items)
    for key in Array(clips.keys) {
      guard let clip = clips[key], let audio = clip.info.audio else { continue }
      clips[key]?.rate = try DrawThingsCLI.writeHistoryAudio(database:file,url:audio,id:clip.audioID)
    }
    var tensors = [[TensorPlane]]()
    var total = 0
    var images = [SHA256.Digest:Int64](), masks = [SHA256.Digest:Int64]()
    for (index,item) in items.enumerated() {
      let canvas = item.canvas, w = canvas.flow
      guard w.mode == .still || item.clip != nil, w.validParameters, w.modelDisabled || Preset.validFile(w.model),
        canvas.frames == nil, !item.generated || canvas.png != nil else { throw CocoaError(.fileWriteUnknown) }
      func imageID(_ url:URL) throws -> Int64 {
        try ProjectArchive.check(url)
        let key = SHA256.hash(data:try Data(contentsOf:url,options:.mappedIfSafe))
        if let existing = images[key] { return existing }
        let id = Int64(100_000_000 + images.count)
        try DrawThingsCLI.writeHistoryCanvas(database:file,png:url,mask:nil,
          width:w.width,height:w.height,imageID:id,maskID:0)
        images[key] = id
        return id
      }
      var list = [TensorPlane]()
      let full = CGRect(x:0,y:0,width:w.width,height:w.height)
      if let png = canvas.png {
        guard canvas.planes == nil else { throw CocoaError(.fileWriteUnknown) }
        list.append(TensorPlane(image:try imageID(png)))
      }
      for plane in canvas.planes ?? [] {
        var info = plane.info
        let rect = info.bounds
        guard info.layer(plane.original) != nil, !info.base || list.isEmpty,
          rect.width >= 1, rect.height >= 1, rect.width <= full.width*1000, rect.height <= full.height*1000,
          abs(rect.midX/full.width-0.5) <= 1000, abs(rect.midY/full.height-0.5) <= 1000,
          [rect.origin.x,rect.origin.y,rect.width,rect.height].allSatisfy({ Int32(exactly:$0) != nil })
        else { throw CocoaError(.fileWriteUnknown) }
        info.image = try imageID(plane.png)
        info.original = plane.png == plane.original ? info.image : try imageID(plane.original)
        list.append(TensorPlane(image:info.image,info:info))
      }
      if let url = canvas.mask {
        let binary = try NativeMask(reading:url)
        guard binary.width == w.width, binary.height == w.height else { throw CocoaError(.fileReadCorruptFile) }
        var digest = SHA256()
        digest.update(data:Data("\(w.width)x\(w.height):".utf8))
        digest.update(data:Data(binary.bytes))
        let key = digest.finalize()
        let id = masks[key] ?? Int64(300_000_000 + index)
        if masks[key] == nil {
          try DrawThingsCLI.writeHistoryCanvas(database:file,png:nil,mask:binary.bytes,
            width:w.width,height:w.height,imageID:0,maskID:id)
          masks[key] = id
        }
        if let target = list.firstIndex(where:{ ($0.info?.bounds ?? full) == full }) {
          list[target].mask = id
        } else { list.append(TensorPlane(mask:id)) }
      }
      total += list.count
      guard total <= 50_000 else { throw CocoaError(.fileWriteOutOfSpace) }
      tensors.append(list)
    }
    try records(file,items:items,addresses:addresses,tensors:tensors,cursor:cursor,clips:clips)
    guard !fm.fileExists(atPath:file.path+"-wal"), !fm.fileExists(atPath:file.path+"-journal")
    else { throw CocoaError(.fileWriteUnknown) }
    try fm.moveItem(at:file,to:destination)
  }

  // TextHistoryManager stores at most 50 UTF-16 edits per segment.
  private func textRows(_ pairs:[PromptPair],line:Int64,cursor:Int,
    insert:(Int64,Data) throws -> Void) throws -> Int64 {
    guard pairs.indices.contains(cursor), pairs.count <= 100,
      pairs.allSatisfy({ $0.positive.utf8.count <= 256_000 && $0.negative.utf8.count <= 256_000 })
    else { throw CocoaError(.fileWriteUnknown) }
    var start = pairs[0], current = start
    var edits = [TextModification]()
    var time:Int64 = 0, offset:Int64 = 0
    func flush() throws {
      let node = TextHistoryNode(lineage:line,logicalTime:time,startEdits:time*50,
        startPositiveText:start.positive,startNegativeText:start.negative,modifications:edits)
      try insert(time,node.toData())
      time += 1
      start = current
      edits.removeAll()
    }
    for (index,pair) in pairs.enumerated() {
      for negative in [false,true] {
        let old = negative ? current.negative : current.positive
        let value = negative ? pair.negative : pair.positive
        guard old != value else { continue }
        edits.append(TextModification(type:negative ? .negativeText : .positiveText,
          range:TextRange(location:0,length:Int32(old.utf16.count)),text:value))
        if negative { current.negative = value } else { current.positive = value }
        if edits.count == 50 { try flush() }
      }
      if index == cursor { offset = time*50 + Int64(edits.count) }
    }
    try flush()
    return offset
  }

  private func records(_ file:URL,items:[Frame],addresses:[UUID:Position],
    tensors:[[TensorPlane]],cursor:Position,clips:[UUID:ClipRecord]) throws {
    var db:OpaquePointer?
    defer { sqlite3_close(db) }
    let error = CocoaError(.fileWriteUnknown)
    guard sqlite3_open(file.path,&db) == SQLITE_OK else { throw error }
    func sql(_ command:String) throws {
      guard sqlite3_exec(db,command,nil,nil,nil) == SQLITE_OK else { throw error }
    }
    var totals = [String:Int]()
    func insert(_ name:String,_ keys:String,_ data:Data) throws {
      var stmt:OpaquePointer?
      defer { sqlite3_finalize(stmt) }
      totals[name,default:0] += data.count
      guard data.count <= 16 << 20, totals[name,default:0] <= ProjectArchive.limit,
        sqlite3_prepare_v2(db,"INSERT INTO \(name) VALUES(NULL,\(keys),?)",-1,&stmt,nil) == SQLITE_OK else { throw error }
      try data.withUnsafeBytes { bytes in
        guard sqlite3_bind_blob(stmt,1,bytes.baseAddress,Int32(bytes.count),unsafeBitCast(-1,to:sqlite3_destructor_type.self)) == SQLITE_OK,
          sqlite3_step(stmt) == SQLITE_DONE else { throw error }
      }
    }
    // Only fixed internal identifiers and numeric addresses enter the key columns.
    func bookmark(_ name:String,_ value:Int64,namespace:String = "") throws {
      let item = DictItem(key:name,namespace:namespace,valueType:.longValue,longValue:value)
      try insert("dictitem_v_dflat_internal__","'\(name)','\(namespace)'",item.toData())
    }
    try sql("PRAGMA journal_mode=DELETE; BEGIN IMMEDIATE")
    for name in ["texthistorynode","tensorhistorynode","tensordata","dictitem_v_dflat_internal__"] {
      let plane = name == "tensordata"
      let type = name == "dictitem_v_dflat_internal__" ? "TEXT" : "INTEGER"
      let index = plane ? ", __pk2 INTEGER" : ""
      let keys = plane ? "__pk0,__pk1,__pk2" : "__pk0,__pk1"
      try sql("CREATE TABLE \(name)(rowid INTEGER PRIMARY KEY AUTOINCREMENT,__pk0 \(type),__pk1 \(type)\(index),p BLOB,UNIQUE(\(keys)))")
    }
    if !clips.isEmpty {
      try sql("CREATE TABLE clip(rowid INTEGER PRIMARY KEY AUTOINCREMENT,__pk0 INTEGER,p BLOB,UNIQUE(__pk0))")
      for record in clips.values.sorted(by:{ $0.id < $1.id }) {
        try insert("clip",String(record.id),record.encode())
        if let rate = record.rate {
          try bookmark(String(record.audioID),Int64(rate),namespace:"video_workspace_audio_rate")
        }
      }
    }
    var textCursor:Int64 = 0, textLine:Int64 = 0
    for (i,item) in items.enumerated() {
      guard let pos = addresses[item.id] else { throw error }
      let canvas = item.canvas, line = Int64(i)
      let pairs = (item.edits ?? []) + [canvas.flow.texts]
      let count = try textRows(pairs,line:line,cursor:pairs.count-1) { time,data in
        try insert("texthistorynode","\(line),\(time)",data)
      }
      if item.id == active { textCursor = count; textLine = line }
      let key = "\(pos.line),\(pos.time)"
      let clipID = item.clip.flatMap { clips[$0.group]?.id }
      try insert("tensorhistorynode",key,try canvas.node(item,at:pos,textLine:line,edits:count,
        count:tensors[i].count,clipID:clipID))
      for (index,tensor) in tensors[i].enumerated() {
        let address = key + ",\(index)"
        try insert("tensordata",address,canvas.plane(tensor,index:index,at:pos))
        if let info = tensor.info {
          let json = String(decoding:try JSONEncoder().encode(info),as:UTF8.self)
          let value = DictItem(key:address,namespace:"video_workspace_layer",valueType:.stringValue,stringValue:json)
          try insert("dictitem_v_dflat_internal__","'\(address)','video_workspace_layer'",value.toData())
        }
      }
      if !item.generated, let strokes = canvas.flow.strokes, !strokes.isEmpty {
        let paint = canvas.flow.hasPaint && canvas.flow.clipFiles(mask:false).isEmpty
          ? tensors[i].first(where:{ $0.info?.paint == true })?.image ?? 0 : 0
        let mask = canvas.flow.masked && canvas.flow.maskImage == nil && canvas.flow.clipFiles(mask:true).isEmpty
          ? tensors[i].first(where:{ $0.mask > 0 })?.mask ?? 0 : 0
        let draft = NativeStrokes(paint:paint,mask:mask,lines:strokes.filter { $0.mask ? mask > 0 : paint > 0 })
        if draft.valid {
          let data = try JSONEncoder().encode(draft)
          if data.count <= 8 << 20 {
            let value = DictItem(key:key,namespace:"video_workspace_strokes",valueType:.codableValue,codable:Array(data))
            try insert("dictitem_v_dflat_internal__","'\(key)','video_workspace_strokes'",value.toData())
          }
        }
      }
      if let parent = item.parent, let origin = addresses[parent], origin.line != pos.line {
        try bookmark(key,origin.line,namespace:"video_workspace_parent")
      }
    }
    if frames != nil {
      if let editor {
        textLine = Int64(items.count)
        textCursor = try textRows(editor.items,line:textLine,cursor:editor.index) { time,data in
          try insert("texthistorynode","\(textLine),\(time)",data)
        }
      }
      try bookmark("image_seek_to",cursor.time)
      try bookmark("image_seek_to_lineage",cursor.line)
      try bookmark("text_seek_to",textCursor)
      try bookmark("text_seek_to_lineage",textLine)
    }
    try sql("COMMIT")
  }
}
