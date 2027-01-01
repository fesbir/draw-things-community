import AppKit
import AVFoundation
import DrawThingsCLILib
import ImageGenerator
import Metal
import SwiftUI
import WorkspaceTelemetry

private func replaceSound(_ clip: URL, with sound: URL, start: Double, in folder: URL) async throws -> URL {
  let picture = AVURLAsset(url: clip), audio = AVURLAsset(url: sound)
  let mix = AVMutableComposition()
  guard let v = try await picture.loadTracks(withMediaType: .video).first,
    let a = try await audio.loadTracks(withMediaType: .audio).first,
    let dest = mix.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
    let track = mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
  else { throw CocoaError(.fileReadCorruptFile) }
  let videoRange = try await v.load(.timeRange)
  let audioRange = try await a.load(.timeRange)
  try dest.insertTimeRange(videoRange, of: v, at: .zero)
  dest.preferredTransform = try await v.load(.preferredTransform)
  let offset = CMTime(seconds:start,preferredTimescale:600_000)
  let remaining = CMTimeSubtract(audioRange.duration,offset)
  guard remaining.seconds > 0 else { throw CocoaError(.fileReadCorruptFile) }
  try track.insertTimeRange(CMTimeRange(start: CMTimeAdd(audioRange.start,offset),
    duration: CMTimeMinimum(videoRange.duration, remaining)), of: a, at: .zero)
  let url = folder.appendingPathComponent("Con-audio.mp4")
  guard let exporter = AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetHighestQuality)
  else { throw CocoaError(.fileWriteUnknown) }
  exporter.outputURL = url
  exporter.outputFileType = .mp4
  await exporter.export()
  guard exporter.status == .completed else {
    throw exporter.error ?? CocoaError(.fileWriteUnknown)
  }
  return url
}

@MainActor final class Session: ObservableObject {
  @Published var training = TrainingPlan() {
    didSet { if training != oldValue { trainingReview = nil; trainingMessage = ""; trainedFile = nil } }
  }
  @Published var trainingReview: TrainingReview?
  @Published var trainingMessage = ""
  @Published var trainingMetrics: ServiceMetrics?
  @Published var trainingStep = 0
  @Published var trainedFile: String?
  @Published var trainingWorker: Process?
  var trainingInput: FileHandle?
  @Published var service: WorkspaceService?
  @Published var serviceProtocol = ServiceProtocol.grpc
  @Published var servicePort = ServiceProtocol.grpc.defaultPort
  @Published var serviceError = ""
  @Published var installed: [Checkpoint] = []
  @Published var effects: [DrawThingsCLI.WorkspaceModel] = []
  let effectDownloads = ModelOperations()
  @Published var destination = UserDefaults.standard.string(forKey:"MediaDestination").map { URL(fileURLWithPath:$0) } {
    didSet { UserDefaults.standard.set(destination?.path,forKey:"MediaDestination") }
  }
  @Published var models: [DrawThingsCLI.WorkspaceModel] = []
  @Published var components = ComponentIndex()
  @Published var catalog: [Checkpoint] = []
  @Published var search = ""
  @Published var libraryFilter = 0
  @Published var inputFilter:InputFilter = .all
  @Published var browsing = false
  @Published var adapterTab = 2
  @Published var peftOpen = false
  @Published var preparingDataset = false
  var createdDataset:URL?
  var showModelsAfterTraining = false
  @Published var intervals: [Double] = []
  @Published var versions: [Revision] = []
  @Published var transferring = false
  @Published var trash = Set(UserDefaults.standard.stringArray(forKey:"WorkspaceTrash") ?? []) {
    didSet { UserDefaults.standard.set(Array(trash),forKey:"WorkspaceTrash") }
  }
  var visibleFlows: [Workflow] { saved.filter { !trash.contains($0.id.uuidString) } }
  var localProjects: [Workflow] {
    var ids = Set<UUID>()
    return ([flow] + recentProjects.map(\.flow) + saved).filter { ids.insert($0.id).inserted }
  }

  func rename(_ item:Workflow,to name:String) {
    guard !running, !name.isEmpty else { return }
    var next = item
    next.name = name
    if item.id == flow.id {
      flow.name = name
      guard record(action:"Renombrado") else { flow.name = item.name; return }
    } else {
      let latest = versions.first { $0.flow.id == item.id }
      let revision = Revision(flow:next,output:latest?.output,parent:latest?.id,action:"Renombrado")
      do { try RevisionStore.local.write(revision); versions.insert(revision,at:0) }
      catch { status = error.localizedDescription; return }
    }
    if let i = saved.firstIndex(where:{ $0.id == item.id }) {
      saved[i].name = name
      UserDefaults.standard.set(try? JSONEncoder().encode(saved),forKey:defaultsKey)
    }
  }

  func removeProject(_ item:Workflow) {
    guard !running else { return }
    if item.id == flow.id {
      guard record(action:"Antes de eliminar") else { return }
      var next = Workflow.emptyCanvas()
      next.assignUntitledName(excluding:Set(localProjects.map(\.name)))
      next.models = flow.models
      next.select(flow.checkpoint)
      restore(next)
    }
    trash.insert(item.id.uuidString)
  }

  func archive(_ item:Workflow,history include:Bool) -> ProjectArchive {
    var entries = ProjectHistory(versions,project:item.id).entries
    if include, item.id == flow.id, importedBaseline == item, let currentRevision,
      entries.contains(where:{ $0.id == currentRevision }) {
      return ProjectArchive(active:currentRevision,entries:entries,head:timelineHead,editor:importedEditor)
    }
    if include, item.id != flow.id, let position = ImportedPosition.read(ProjectHistory(entries,project:item.id),store:.local) {
      return ProjectArchive(active:position.active,entries:entries,head:position.head,editor:position.editor)
    }
    let selected = item.id == flow.id ? currentRevision : entries.first?.id
    var active = entries.first(where:{ $0.id == selected && $0.flow == item })
      ?? Revision(flow:item,parent:entries.first(where:{ $0.id == selected })?.id,action:"Exportación")
    if !include { active = active.standalone; entries = [active] }
    else if !entries.contains(where:{ $0.id == active.id }) { entries.insert(active,at:0) }
    let head = include && item.id == flow.id && active.id == currentRevision && timelineHead != currentRevision
      ? timelineHead : nil
    return ProjectArchive(active:active.id,entries:entries,head:head)
  }
  @Published var availableFiles: [String] = []
  private var dependencies = [String:[String]]()
  @Published var comparisons: [RunMetrics] = []
  @Published var currentRevision: UUID?
  private var initialRevision: Revision?
  @Published private(set) var timelineHead: UUID?
  var displayedRevision: UUID? { currentRevision ?? initialRevision?.id }
  var history: ProjectHistory {
    let stored = ProjectHistory(versions,project:flow.id)
    guard stored.entries.isEmpty, let initialRevision, initialRevision.flow.id == flow.id else { return stored }
    return ProjectHistory([initialRevision],project:flow.id)
  }
  var branch: [Revision] { history.timeline(current:displayedRevision,head:timelineHead) }

  private func prepareInitialRevision() {
    initialRevision = nil
    guard currentRevision == nil, !versions.contains(where:{ $0.flow.id == flow.id }) else { return }
    let title = flow.hasReference ? "Inicio" : "Lienzo borrado"
    initialRevision = Revision(flow:flow,action:title,initial:true)
  }
  var recentProjects: [Revision] {
    var ids = Set<UUID>()
    return versions.filter { ids.insert($0.flow.id).inserted }
  }

  @discardableResult func record(_ result: URL? = nil, action: String = "Edición") -> Bool {
    do {
      // Materialize the initial canvas only when the project gets its first saved change.
      if let origin = initialRevision, origin.flow.id == flow.id {
        try RevisionStore.local.write(origin)
        versions.insert(origin,at:0)
        initialRevision = nil
        currentRevision = origin.id
        timelineHead = origin.id
      }
      guard var entry = history.snapshot(flow,after:currentRevision,output:result,
        action:result == nil ? action : "Generación") else { return true }
      if result != nil, processingQueue, let expected = queue.jobs.first?.pendingResult {
        entry.id = expected
      }
      try RevisionStore.local.write(entry)
      importedBaseline = nil
      importedEditor = nil
      versions.insert(entry,at:0)
      currentRevision = entry.id
      timelineHead = entry.id
      return true
    } catch {
      status = "No se guardó el historial. " + error.localizedDescription
      return false
    }
  }

  // A new, untouched canvas is transient. A settings-only edit is a real revision.
  @discardableResult func preserveChanges() -> Bool {
    guard !running else { return false }
    if importedBaseline == flow { return true }
    if let initialRevision, initialRevision.flow == flow { return true }
    if let currentRevision, versions.first(where:{ $0.id == currentRevision })?.flow == flow {
      return true
    }
    return record()
  }

  func duplicate(_ source:Revision,named name:String) -> Bool {
    guard preserveChanges() else { return false }
    let copy = source.duplicate(named:name)
    do { try RevisionStore.local.write(copy) }
    catch { status = "No se pudo duplicar el proyecto. " + error.localizedDescription; return false }
    versions.insert(copy,at:0)
    restore(copy.flow,result:copy.output,revision:copy.id)
    return true
  }

  func locateResult(_ revision:Revision,at url:URL) async {
    guard !running, !transferring, revision.output != nil else { return }
    transferring = true
    defer { transferring = false }
    do {
      let repaired = try await revision.locatingResult(at:url)
      guard !running, let index = versions.firstIndex(where:{ $0.id == revision.id }),
        versions[index].output == revision.output else { return }
      try RevisionStore.local.write(repaired)
      versions[index] = repaired
      if currentRevision == revision.id {
        output = url
        folder = url.deletingLastPathComponent()
        showingResult = true
      }
      status = "Resultado localizado"
    } catch { status = "No se pudo localizar el resultado. " + error.localizedDescription }
  }

  func open(_ revision: Revision) {
    guard !running else { return }
    if revision.id == displayedRevision && flow == revision.flow && revision.output == nil { return }
    let preferred = revision.flow.id == flow.id ? timelineHead : nil
    guard preserveChanges() else { return }
    restore(revision.flow,result:revision.output,revision:revision.id)
    timelineHead = history.continuation(from:revision.id,preferred:preferred)
    rememberPosition()
  }

  func moveText(to index:Int) {
    guard !running else { return }
    var editor = textHistory.including(flow.texts)
    guard editor.items.indices.contains(index) else { return }
    flow.texts = editor.move(index)
    textHistory = editor
    // A text cursor is independent of a generated image. Do not suppress a
    // pending brush, model or parameter edit when preserving that cursor.
    guard let currentRevision, let revision = history.entries.first(where:{ $0.id == currentRevision })
    else { return }
    var base = importedBaseline ?? revision.flow
    base.texts = flow.texts
    guard base == flow else { return }
    let project = history
    let cursor = ImportedPosition(active:currentRevision,head:timelineHead == currentRevision ? nil : timelineHead,
      editor:editor,count:project.entries.count)
    do {
      try cursor.write(project,store:.local)
      importedEditor = editor
      importedBaseline = flow
    } catch { status = "No se pudo guardar la posición del texto. " + error.localizedDescription }
  }

  private func rememberPosition() {
    guard let active = currentRevision else { return }
    let project = history
    let cursor = ImportedPosition(active:active,head:timelineHead == active ? nil : timelineHead,
      editor:importedEditor,count:project.entries.count)
    do { try cursor.write(project,store:.local) }
    catch { status = "No se pudo guardar la posición del historial. " + error.localizedDescription }
  }

  private var importedBaseline: Workflow?
  private var importedEditor: PromptHistory?
  @Published var textHistory = PromptHistory(PromptPair(positive:"",negative:""))
  @Published var canvasEpoch = UUID() {
    didSet { invalidateAnalysis(.image) }
  }
  func restoreImported(_ archive:ProjectArchive) {
    guard !running, let current = archive.entries.first(where:{ $0.id == archive.active }) else { return }
    versions.append(contentsOf:archive.entries)
    versions.sort { $0.date > $1.date }
    resumeImported(current,head:archive.head,editor:archive.editor)
  }

  func reopenProject(_ latest:Revision) {
    guard !running, preserveChanges() else { return }
    let project = ProjectHistory(versions,project:latest.flow.id)
    if let position = ImportedPosition.read(project,store:.local),
      let entry = project.entries.first(where:{ $0.id == position.active }) {
      resumeImported(entry,head:position.head,editor:position.editor)
    } else {
      restore(latest.flow,result:latest.output,revision:latest.id)
    }
  }

  private func resumeImported(_ current:Revision,head:UUID?,editor:PromptHistory?) {
    restore(current.flow,result:current.output,revision:current.id)
    timelineHead = head ?? current.id
    if let editor, editor.valid {
      textHistory = editor
      flow.texts = editor.items[editor.index]
      importedEditor = editor
      importedBaseline = flow
    }
  }

  func restore(_ next: Workflow, result: URL? = nil, revision: UUID? = nil) {
    guard !running else { return }
    importedBaseline = nil
    importedEditor = nil
    canvasEpoch = UUID()
    redoSketch = []
    currentRevision = revision ?? versions.first(where: { $0.flow == next })?.id
    timelineHead = currentRevision
    redoStrokes = []
    flow = next
    textHistory = history.prompts(at:currentRevision,current:next.texts)
    if catalog.isEmpty || loadedDirectory != next.models { reload(next.models) }
    else if let current = catalog.first(where:{ $0.file == next.model }) { flow.checkpoint = current }
    prepareInitialRevision()
    let valid = result.map { FileManager.default.isReadableFile(atPath:$0.path) } ?? false
    output = valid ? result : nil
    folder = output?.deletingLastPathComponent()
    showingResult = valid
    samples = []
    intervals = []
    step = 0
    status = result != nil && !valid ? "No se encontró el resultado" : "Listo"
  }
  @Published var redoSketch:[Workflow.Stroke] = []
  @Published var redoStrokes: [Workflow.Stroke] = []
  func setImage(_ url: URL?) {
    guard !running else { return }
    if flow.hasReference && !record() { return }
    canvasEpoch = UUID()
    redoSketch = []
    if url == nil { flow.pose = nil; flow.palette = nil; flow.sketch = nil; flow.depthImage = nil; flow.depthDisabled = nil; flow.setControlImage(nil) }
    flow.maskImage = nil
    flow.strokes = nil
    redoStrokes = []
    flow.basePlane = nil
    flow.paintPlane = nil
    flow.maskPlane = nil
    flow.image = url
    flow.layers = nil
    showingResult = false
    if flow.mode == .still { flow.strength = url == nil ? 1 : 0.75 }
    record(action:url == nil ? "Lienzo borrado" : "Imagen importada")
  }
  @Published var resultImage: NSImage?
  @Published var zoom = 1.0
  @Published private(set) var image: NSImage?
  @Published var player: AVPlayer?
  @Published var showingResult = false {
    didSet { if oldValue != showingResult { invalidateAnalysis(.image) } }
  }
  @Published var flow = Workflow.emptyCanvas() {
    didSet {
      // A restored project can predate the first mounted canvas.
      if oldValue.image != flow.image {
        image = flow.image.flatMap { $0.isFileURL ? NSImage(contentsOf:$0) : nil }
      }
      if analysisWorker != nil || analysis.editing || !analysis.caption.isEmpty || !analysis.score.isEmpty || !analysis.message.isEmpty {
        invalidateAnalysis(AnalysisDraft.change(from:oldValue,to:flow,showingResult:showingResult))
      }
    }
  }
  @Published var analysis = AnalysisDraft()
  @Published var analysisWorker: Process?
  var analyzingPrompt = false
  func stopAnalysis() {
    if let worker = analysisWorker, worker.isRunning { worker.terminate() }
    analysisWorker = nil
  }
  func invalidateAnalysis(_ change:AnalysisDraft.Change) {
    guard change != .none else { return }
    if change == .image || analyzingPrompt { stopAnalysis() }
    if analysis.editing || !analysis.caption.isEmpty || !analysis.score.isEmpty || !analysis.message.isEmpty {
      analysis.invalidate(change)
    }
  }
  @Published var saved: [Workflow] = []
  let analysisDownloads = ModelOperations()
  @Published var analyzing = false
  @Published private(set) var queue = GenerationQueue()
  @Published private(set) var queueError = ""
  @Published private(set) var processingQueue = false
  @Published var pauseAfterTake = false
  @Published var batchIndex = 0
  @Published var batchTotal = 1
  @Published var running = false
  @Published var status = "Listo"
  @Published var samples: [Sample] = []
  @Published var step = 0
  @Published var output: URL? {
    didSet {
      guard output != oldValue else { return }
      if showingResult { invalidateAnalysis(.image) }
      player?.pause()
      resultImage = output.flatMap { $0.pathExtension.lowercased() == "png" ? NSImage(contentsOf:$0) : nil }
      player = output.flatMap { $0.pathExtension.lowercased() == "mp4" ? AVPlayer(url:$0) : nil }
      showingResult = output != nil
    }
  }
  @Published var folder: URL?
  private let defaultsKey = "VideoWorkspace.flows.v1"
  private var context: DrawThingsCLIContext?
  private var stopped = false
  private var device = MTLCreateSystemDefaultDevice()
  private var timer: Task<Void, Never>?

  init() {
    do { queue = try GenerationQueue.read(from:GenerationQueue.local) }
    catch { queueError = "No se pudo leer la cola. " + error.localizedDescription }
    do {
      let archive = try RevisionStore.local.read()
      versions = archive.entries
      if archive.failed > 0 { status = "No se pudieron leer \(archive.failed) versiones" }
      if let data = UserDefaults.standard.data(forKey:"WorkspaceVersions") {
        let legacy = try JSONDecoder().decode([Revision].self,from:data)
        let known = Set(versions.map(\.id))
        versions += legacy.filter { !known.contains($0.id) }
        versions.sort { $0.date > $1.date }
      }
    } catch { status = "No se pudo leer todo el historial. " + error.localizedDescription }
    if queue.jobs.contains(where:{ $0.inFlight }) {
      var recovered = queue
      recovered.recover(from:versions)
      if recovered != queue {
        do { try recovered.save(to:GenerationQueue.local); queue = recovered }
        catch { queueError = "No se pudo recuperar la cola. " + error.localizedDescription }
      }
    }
    if let data = UserDefaults.standard.data(forKey: defaultsKey),
      let flows = try? JSONDecoder().decode([Workflow].self, from: data) { saved = flows }
    if let path = UserDefaults.standard.string(forKey: "WorkspaceModels") {
      flow.models = URL(fileURLWithPath: path)
    } else if let path = Bundle.main.object(forInfoDictionaryKey: "WorkspaceModels") as? String {
      flow.models = URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
    }
    flow.assignUntitledName(excluding:Set((versions.map(\.flow.name) + saved.map(\.name))))
    reload(flow.models)
    prepareInitialRevision()
  }

  private var loadedDirectory: URL?
  func reload(_ directory: URL) {
    guard !running else { return }
    if let service, service.directory != directory { stopService() }
    loadedDirectory = directory
    flow.models = directory
    availableFiles = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
      .filter { $0.hasSuffix(".ckpt") && $0 != Workflow.turboFile }.sorted()
    models = DrawThingsCLI.workspaceModels(in:directory,ref2vaTurbo:Workflow.turboFile)
    effects = DrawThingsCLI.workspaceEffects()
    dependencies = Dictionary(grouping:models,by:\.file).mapValues { $0.flatMap(\.components) }
    components = ComponentIndex(directory:directory,files:Set((models + effects + DrawThingsCLI.analysisModels).flatMap(\.components) + availableFiles + [Workflow.turboFile]))
    catalog = models.filter { !$0.isAdapter }.map(\.checkpoint)
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    installed = catalog.filter { components.bytes[$0.file] != nil }
    if let current = catalog.first(where:{ $0.file == flow.model }) { flow.checkpoint = current }
  }

  func save() {
    if let i = saved.firstIndex(where: { $0.id == flow.id }) { saved[i] = flow }
    else { saved.append(flow) }
    UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: defaultsKey)
    guard record(action:"Guardado") else { return }
    status = "Flujo guardado en este Mac"
  }

  func stop(_ message: String = "Cancelando…") {
    if trainingWorker != nil {
      if let trainingInput {
        status = "Cancelando…"
        trainingMessage = "Esperando a que el motor se detenga…"
        try? trainingInput.close()
        self.trainingInput = nil
      }
      return
    }
    guard running, !stopped else { return }
    status = message
    stopped = true
    context?.cancel()
  }

  var missingComponents: [String] {
    let selected = Set((flow.modelDisabled ? [] : [flow.model]) + Array((flow.adapters ?? [:]).keys) + Array((flow.controls ?? [:]).keys))
    var files = selected.flatMap { dependencies[$0] ?? [] }
    if let refiner = flow.extras?.refinerModel { files += [refiner] + (dependencies[refiner] ?? []) }
    files += selected
    if flow.turbo && flow.checkpoint.kind == "ref2va" { files.append(Workflow.turboFile) }
    files += flow.effectFiles
    var missing = components.missing(files)
    if let upscaler = flow.upscaler, !effects.contains(where:{ $0.kind == "upscaler" && $0.file == upscaler }),
      !missing.contains(upscaler) { missing.append(upscaler) }
    return missing
  }

  var canStart: Bool {
    service == nil && !running && !analyzing && installed.contains(flow.checkpoint) && flow.ready && missingComponents.isEmpty && referenceReport(flow).issue == nil
  }

  func start() {
    guard canStart, var plan = BatchPlan(flow) else { return }
    guard record(action:"Antes de generar") else { return }
    running = true
    stopped = false
    batchTotal = plan.count
    batchIndex = 0
    Task { @MainActor in
      defer { running = false }
      while !stopped, let request = plan.next() {
        batchIndex = plan.dispatched
        let success = await performTake(request)
        if !success || stopped { plan.cancel(); break }
      }
      if stopped && status == "Cancelando…" { status = "Cancelado" }
      if batchTotal > 1 { status = "Lote \(batchIndex)/\(batchTotal) · " + status }
    }
  }

  private func performTake(_ request:Workflow) async -> Bool {
    flow = request
    showingResult = false
    output = nil
    folder = nil
    step = 0
    samples = []
    intervals = []
    status = "Preparando"
    return await run(request)
  }

  @discardableResult private func persistQueue(_ next:GenerationQueue) -> Bool {
    guard queueError.isEmpty else { return false }
    do {
      try next.save(to:GenerationQueue.local)
      queue = next
      return true
    } catch {
      status = "No se pudo guardar la cola. " + error.localizedDescription
      return false
    }
  }

  func editQueue(_ change:(inout GenerationQueue) -> Void) {
    guard !running, !processingQueue else { return }
    var next = queue
    change(&next)
    persistQueue(next)
  }

  func enqueue() {
    guard canStart, queueError.isEmpty, record(action:"En cola"),
      let entry = versions.first(where:{ $0.id == currentRevision }),
      let job = QueuedGeneration(entry) else { return }
    var next = queue
    next.jobs.append(job)
    if persistQueue(next) { status = "En cola · \(queue.remaining) " + (queue.remaining == 1 ? "toma" : "tomas") }
  }

  func queueSource(_ job:QueuedGeneration) -> Revision? {
    versions.first(where:{ $0.id == job.source })
  }

  func usesGuide(_ name:String,request:Workflow) -> Bool {
    return (request.controls ?? [:]).contains { file, weight in
      guard weight > 0 else { return false }
      guard request.models == flow.models,
        let control = models.first(where:{ $0.kind == "control" && $0.file == file }) else { return true }
      return (control.modifier ?? request.controlSettings?[file]?.input) == name
    }
  }

  func queueIssue(_ job:QueuedGeneration) -> String? {
    guard let source = queueSource(job), let request = job.next(from:source),
      versions.contains(where:{ $0.id == job.parent && $0.flow.id == request.id })
    else { return "Falta una versión del proyecto" }
    if trash.contains(request.id.uuidString) { return "Proyecto en la papelera" }
    if let issue = referenceReport(request).issue { return issue }
    if !request.ready { return "Revisa los ajustes del flujo" }
    var inputs = request.activeMoods.map(\.url)
    if request.usesCanvas {
      inputs += [request.image,request.maskImage].compactMap { $0 }
      inputs += (request.strokes ?? []).compactMap(\.clip)
      inputs += (request.layers ?? []).filter(\.visible).map(\.url)
    }
    if let guide = request.activeSketch, usesGuide("scribble",request:request) {
      if let image = guide.image { inputs.append(image) }
      inputs += guide.lines.compactMap(\.clip)
    }
    if request.hasActiveControls, let depth = request.activeDepth { inputs.append(depth) }
    if request.hasActiveControls, let control = request.activeControlImage { inputs.append(control) }
    if request.mode == .joint || request.mode == .motion, let video = request.video { inputs.append(video) }
    if request.mode != .still, request.mode == .voice || request.mode == .joint || request.soundtrack,
      let audio = request.audio { inputs.append(audio) }
    if let missing = inputs.first(where:{ !FileManager.default.isReadableFile(atPath:$0.path) }) {
      return "Falta " + missing.lastPathComponent
    }
    return nil
  }

  var queueAvailable:Bool {
    !running && !processingQueue && !analyzing && !transferring && service == nil &&
      !queue.jobs.isEmpty && queueError.isEmpty
  }

  func startQueue(confirmed:GenerationQueue) {
    guard queueAvailable, confirmed == queue, preserveChanges() else { return }
    processingQueue = true
    running = true
    stopped = false
    pauseAfterTake = false
    Task { @MainActor in
      defer { running = false; processingQueue = false; pauseAfterTake = false }
      var activeJob:UUID?
      while !stopped, !pauseAfterTake, let job = queue.jobs.first {
        guard let source = queueSource(job), let request = job.next(from:source),
          queueIssue(job) == nil else { status = queueIssue(job) ?? "Revisa la cola"; return }
        if activeJob != job.id {
          // Restore once per batch, without suspending while the editor is unlocked.
          running = false
          let sameDirectory = loadedDirectory == request.models && !catalog.isEmpty
          restore(request,revision:job.parent)
          if sameDirectory { reload(request.models) }
          guard canStart, flow.checkpoint == request.checkpoint else {
            status = referenceReport(request).issue ?? "Cola detenida · Revisa el modelo y sus componentes"
            return
          }
          activeJob = job.id
        }
        var next = queue
        next.jobs[0].begin()
        guard persistQueue(next) else { return }
        running = true
        batchIndex = job.results.count + 1
        batchTotal = job.seeds.count
        let success = await performTake(request)
        // A secondary export can fail after the engine result has been committed.
        let saved = versions.first { $0.id == next.jobs[0].pendingResult && $0.parent == job.parent && $0.output != nil }
        next.jobs[0].finish(saved?.id)
        if next.jobs[0].remaining == 0 { next.jobs.removeFirst() }
        guard persistQueue(next) else {
          queueError = status + " Vuelve a abrir la aplicación para recuperar el progreso."
          return
        }
        if !success || stopped || saved == nil {
          if status == "Cancelando…" { status = "Cancelado" }
          return
        }
      }
      status = queue.jobs.isEmpty ? "Cola terminada" : "Cola en pausa"
    }
  }

  private func run(_ request: Workflow) async -> Bool {
    let fm = FileManager.default
    let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
      reason: "Generación local")
    defer {
      ProcessInfo.processInfo.endActivity(activity)
      timer?.cancel()
      context = nil
    }
    do {
      let report = await ReferenceMedia(request).inspect()
      guard !stopped else { return false }
      if let issue = report.problem(for:request) { status = issue; return false }
      let dir = fm.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("VideoWorkspace").appendingPathComponent(UUID().uuidString)
      let url = dir.appendingPathComponent(request.mode == .still ? "Toma.png" : "Toma.mp4")
      var input = request
      if request.usesCanvas && request.needsComposite {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let reference = dir.appendingPathComponent("Referencia.png")
        try composite(request).write(to: reference)
        input.image = reference
      }
      let args = try input.arguments(output: url)
      let first = Sample.read(0, device: device)
      guard let pressure = first.pressure, [1, 2].contains(pressure), first.footprint != nil else {
        status = "Presión alta o lectura de memoria no disponible"; return false
      }
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
      folder = dir
      try JSONEncoder().encode(request).write(to: dir.appendingPathComponent("flujo.json"))
      guard let stream = fopen(dir.appendingPathComponent("motor.log").path, "w") else {
        throw CocoaError(.fileWriteUnknown)
      }
      defer { fclose(stream) }
      let csv = dir.appendingPathComponent("medidas.csv")
      try Data((Sample.header + "\n").utf8).write(to: csv)
      let handle = try FileHandle(forWritingTo: csv)
      try handle.seekToEnd()
      defer { try? handle.close() }
      let mask = try canvasMask(request)
      let clock = RunClock()
      clock.mark("prepare")
      samples = [first]
      try handle.write(contentsOf:Data("0,0,\(first.csv)\n".utf8))
      defer {
        clock.mark("end")
        do { try clock.save(to:dir) }
        catch { status += " · No se guardaron las etapas" }
      }
      let ctx = DrawThingsCLIContext(input: stdin, output: stream, error: stream,
        environment: ProcessInfo.processInfo.environment, isStandardOutputTTY: false,
        resolvePath: { URL(fileURLWithPath: $0, relativeTo: dir).standardizedFileURL.path },
        canvasMask: mask, canvasSketch:usesGuide("scribble",request:request) ? try canvasSketch(request) : nil,
        poseRGBA:request.hasPose && usesGuide("pose",request:request)
          ? try request.pose?.raster(request.imageSize) : nil,
        colorPalette:request.hasPalette && usesGuide("color",request:request)
          ? request.palette?.resized(to:request.imageSize).rgb : nil,
        motionStart: request.motionStart ?? 0, audioStart: request.audioStart ?? 0,
        optimizeH3Memory: request.h3MemoryEnabled,
        workspaceControls: request.hasActiveControls,
        controlImage: request.hasActiveControls ? request.activeControlImage : nil,
        depthImage: request.hasActiveControls ? request.activeDepth : nil,
        workspaceMoodboard:request.boardInputs,
        imageGenerationEvent: { [weak self] event in
          if case .segmentStarted = event { clock.mark("segment"); return }
          guard case let .progress(_,mark,marks,_) = event else { return }
          let title: String
          var current: Int?
          var times: [Double]?
          switch mark {
          case .sampling(let n), .secondPassSampling(let n):
            let pass: Int
            if case .sampling = mark { pass = 1 } else { pass = 2 }
            let total = marks.compactMap { item -> Int? in
              switch item {
              case .sampling(let count) where pass == 1: return count
              case .secondPassSampling(let count) where pass == 2: return count
              default: return nil
              }
            }.max() ?? request.steps
            times = clock.mark("sample",pass:pass,index:n)
            current = min(n+1,total)
            title = n >= total ? "Decodificando" : (pass == 2 ? "Segunda pasada · " : "") + "Paso \(n+1) de \(total)"
          case .textEncoded: clock.mark("text"); title = "Texto codificado"
          case .imageEncoded: clock.mark("encode"); title = "Imagen codificada"
          case .secondPassImageEncoded: clock.mark("encode2"); title = "Segunda pasada"
          case .controlsGenerated: clock.mark("controls"); title = "Controles preparados"
          case .imageDecoded: clock.mark("decode"); title = "Imagen decodificada"
          case .secondPassImageDecoded: clock.mark("decode2"); title = "Segunda pasada decodificada"
          case .faceRestored: clock.mark("restore"); title = "Restauración facial completa"
          case .imageUpscaled: clock.mark("upscale"); title = "Ampliación completa"
          }
          Task { @MainActor [weak self,current,times] in
            guard let self, self.running, !self.stopped, self.folder == dir, self.context != nil else { return }
            if let current { self.step = current }
            if let times { self.intervals = times }
            self.status = title
          }
        })
      context = ctx
      timer = Task { @MainActor [weak self] in
        var red = 0, high = 0, invalid = 0
        while !Task.isCancelled, let self, self.running, self.folder == dir {
          try? await Task.sleep(nanoseconds:1_000_000_000)
          guard !Task.isCancelled else { return }
          let s = await Sample.background(self.samples.count,device:self.device)
          guard !Task.isCancelled, self.running, self.folder == dir else { return }
          self.samples.append(s)
          let elapsed = clock.elapsed
          do { try handle.write(contentsOf: Data("\(elapsed),\(self.step),\(s.csv)\n".utf8)) }
          catch { self.stop("No se pudieron guardar las mediciones"); return }
          red = s.pressure == 4 ? red + 1 : 0
          high = (s.footprint ?? 0) > 40 ? high + 1 : 0
          invalid = s.footprint == nil || s.pressure == nil ? invalid+1 : 0
          if max(red, max(high, invalid)) >= 3 {
            self.stop("Cancelación por límite de memoria, presión o lectura inválida"); return
          }
        }
      }
      let code = await Task.detached(priority: .userInitiated) {
        DrawThingsCLI.run(arguments: args, context: ctx)
      }.value
      timer?.cancel()
      context = nil
      intervals = clock.mark("engine_return")
      if stopped { if status == "Cancelando…" { status = "Cancelado" }; return false }
      guard code == 0, fm.fileExists(atPath: url.path) else {
        status = "El motor devolvió \(code). Revisa motor.log"; return false
      }
      output = url
      if request.mode != .still, request.soundtrack, let audio = request.audio {
        status = "Montando audio"
        output = try await replaceSound(url, with: audio, start: request.audioStart ?? 0, in: dir)
        clock.mark("audio")
      }
      guard record(output) else { return false }
      status = request.mode == .still ? "Imagen lista" : "Video listo"
      if let destination, let final = output {
        do {
          try await Task.detached(priority:.utility) {
            try copyFinalMedia(final,to:destination)
          }.value
          status += " · Copia guardada"
        } catch { status += " · Falló la copia. " + error.localizedDescription; return false }
      }
      return true
    } catch {
      status = (output == nil ? "" : "Toma guardada. Falló el montaje. ") + error.localizedDescription
      return false
    }
  }
}
