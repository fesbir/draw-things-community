import AppKit
import AVFoundation
import DrawThingsCLILib
import ImageGenerator
import Metal
import SwiftUI

private func replaceSound(_ clip: URL, with sound: URL, in folder: URL) async throws -> URL {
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
  try track.insertTimeRange(CMTimeRange(start: audioRange.start,
    duration: CMTimeMinimum(videoRange.duration, audioRange.duration)), of: a, at: .zero)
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
  @Published var installed: [Checkpoint] = []
  @Published var catalog: [Checkpoint] = []
  @Published var search = ""
  @Published var browsing = false
  @Published var monitoring = true
  @Published var intervals: [Double] = []
  @Published var versions: [Revision] = []
  @Published var availableFiles: [String] = []
  private var lastMark: (index: Int, time: Double)?
  struct Revision: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    var flow: Workflow
    var output: URL?
  }
  var history: [Revision] { versions.filter { $0.flow.id == flow.id } }
  func record(_ result: URL? = nil) {
    versions.insert(Revision(flow: flow, output: result), at: 0)
    versions = Array(versions.prefix(100))
    UserDefaults.standard.set(try? JSONEncoder().encode(versions), forKey: "WorkspaceVersions")
  }
  func restore(_ next: Workflow, result: URL? = nil) {
    guard !running else { return }
    redoStrokes = []
    flow = next
    reload(next.models, restoring: true)
    output = result
    folder = result?.deletingLastPathComponent()
    showingResult = result != nil
    samples = []
    intervals = []
    step = 0
    status = "Listo"
  }
  @Published var redoStrokes: [Workflow.Stroke] = []
  func setImage(_ url: URL?) {
    guard !running else { return }
    if flow.hasReference { record() }
    flow.strokes = nil
    redoStrokes = []
    flow.image = url
    flow.layers = nil
    showingResult = false
    if flow.mode == .still { flow.strength = url == nil ? 1 : 0.75 }
  }
  @Published var resultImage: NSImage?
  @Published var zoom = 1.0
  @Published var image: NSImage?
  @Published var player: AVPlayer?
  @Published var showingResult = false
  @Published var flow = Workflow()
  @Published var saved: [Workflow] = []
  @Published var running = false
  @Published var status = "Listo"
  @Published var samples: [Sample] = []
  @Published var step = 0
  @Published var output: URL?
  @Published var folder: URL?
  private let defaultsKey = "VideoWorkspace.flows.v1"
  private var context: DrawThingsCLIContext?
  private var stopped = false
  private var device = MTLCreateSystemDefaultDevice()
  private var timer: Task<Void, Never>?

  init() {
    if let data = UserDefaults.standard.data(forKey: "WorkspaceVersions") {
      versions = (try? JSONDecoder().decode([Revision].self, from: data)) ?? []
    }
    if let data = UserDefaults.standard.data(forKey: defaultsKey),
      let flows = try? JSONDecoder().decode([Workflow].self, from: data) { saved = flows }
    if let path = UserDefaults.standard.string(forKey: "WorkspaceModels") {
      flow.models = URL(fileURLWithPath: path)
    } else if let path = Bundle.main.object(forInfoDictionaryKey: "WorkspaceModels") as? String {
      flow.models = URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
    }
    reload(flow.models)
  }

  func reload(_ directory: URL, restoring: Bool = false) {
    guard !running else { return }
    flow.models = directory
    availableFiles = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
      .filter { $0.hasSuffix(".ckpt") && $0 != Workflow.turboFile }.sorted()
    catalog = DrawThingsCLI.workspaceModels(in: directory).map {
      Checkpoint(file: $0.file, name: $0.name, kind: $0.kind)
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    installed = catalog.filter { FileManager.default.isReadableFile(atPath: directory.appendingPathComponent($0.file).path) }
    if !restoring && !installed.contains(flow.checkpoint),
       let next = installed.first(where: { $0.file == flow.model }) ?? installed.first {
      flow.select(next)
    }
  }

  func save() {
    if let i = saved.firstIndex(where: { $0.id == flow.id }) { saved[i] = flow }
    else { saved.append(flow) }
    UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: defaultsKey)
    record()
    status = "Flujo guardado en este Mac"
  }

  func stop(_ message: String = "Cancelando…") {
    guard running, !stopped else { return }
    status = message
    stopped = true
    context?.cancel()
  }

  func start() {
    guard !running, installed.contains(flow.checkpoint), flow.ready else { return }
    running = true
    stopped = false
    output = nil
    folder = nil
    step = 0
    samples = []
    intervals = []
    lastMark = nil
    status = "Preparando"
    let request = flow
    Task { await run(request) }
  }

  private func run(_ request: Workflow) async {
    let fm = FileManager.default
    let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
      reason: "Generación local")
    defer {
      ProcessInfo.processInfo.endActivity(activity)
      timer?.cancel()
      context = nil
      running = false
    }
    do {
      let dir = fm.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("VideoWorkspace").appendingPathComponent(UUID().uuidString)
      let url = dir.appendingPathComponent(request.mode == .still ? "Toma.png" : "Toma.mp4")
      var input = request
      if request.usesCanvas && (request.hasPaint || request.masked || request.layers?.isEmpty == false) {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let reference = dir.appendingPathComponent("Referencia.png")
        try composite(request).write(to: reference)
        input.image = reference
      }
      let args = try input.arguments(output: url)
      let first = Sample.read(0, device: device)
      guard let pressure = first.pressure, [1, 2].contains(pressure), first.footprint != nil else {
        status = "Presión alta o lectura de memoria no disponible"; return
      }
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
      folder = dir
      try JSONEncoder().encode(request).write(to: dir.appendingPathComponent("flujo.json"))
      guard let stream = fopen(dir.appendingPathComponent("motor.log").path, "w") else {
        throw CocoaError(.fileWriteUnknown)
      }
      defer { fclose(stream) }
      let csv = dir.appendingPathComponent("medidas.csv")
      try Data("seconds,step,gpu_system_pct,metal_GB,footprint_GB,rss_GB,swap_GB,pressure\n".utf8).write(to: csv)
      let handle = try FileHandle(forWritingTo: csv)
      try handle.seekToEnd()
      defer { try? handle.close() }
      let mask = try canvasMask(request)
      let ctx = DrawThingsCLIContext(input: stdin, output: stream, error: stream,
        environment: ProcessInfo.processInfo.environment, isStandardOutputTTY: false,
        resolvePath: { URL(fileURLWithPath: $0, relativeTo: dir).standardizedFileURL.path },
        canvasMask: mask,
        imageGenerationEvent: { [weak self] event in
          guard case let .progress(_, mark, _, _) = event else { return }
          let now = ProcessInfo.processInfo.systemUptime
          Task { @MainActor [weak self] in
            guard let self, self.running, !self.stopped, self.folder == dir else { return }
            switch mark {
            case .sampling(let n):
              if let last = self.lastMark, n == last.index + 1, now > last.time {
                self.intervals.append(now - last.time)
              }
              self.lastMark = (n, now)
              self.step = min(n+1, request.steps)
              self.status = n >= request.steps ? "Decodificando" : "Paso \(n+1) de \(request.steps)"
            case .imageDecoded: self.status = "Exportando"
            default: break
            }
          }
        })
      context = ctx
      let started = ProcessInfo.processInfo.systemUptime
      timer = Task { @MainActor [weak self] in
        var red = 0, high = 0, invalid = 0
        while !Task.isCancelled, let self, self.running, self.folder == dir {
          let s = Sample.read(self.samples.count, device: self.device)
          self.samples.append(s)
          let elapsed = ProcessInfo.processInfo.systemUptime - started
          do { try handle.write(contentsOf: Data("\(elapsed),\(self.step),\(s.csv)\n".utf8)) }
          catch { self.stop("No se pudieron guardar las mediciones"); return }
          red = s.pressure == 4 ? red + 1 : 0
          high = (s.footprint ?? 0) > 40 ? high + 1 : 0
          invalid = s.footprint == nil || s.pressure == nil ? invalid+1 : 0
          if max(red, max(high, invalid)) >= 3 {
            self.stop("Cancelación por límite de memoria, presión o lectura inválida"); return
          }
          try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
      }
      let code = await Task.detached(priority: .userInitiated) {
        DrawThingsCLI.run(arguments: args, context: ctx)
      }.value
      timer?.cancel()
      if stopped { if status == "Cancelando…" { status = "Cancelado" }; return }
      guard code == 0, fm.fileExists(atPath: url.path) else {
        status = "El motor devolvió \(code). Revisa motor.log"; return
      }
      output = url
      if request.mode != .still, request.soundtrack, let audio = request.audio {
        status = "Montando audio"
        output = try await replaceSound(url, with: audio, in: dir)
      }
      record(output)
      status = request.mode == .still ? "Imagen lista" : "Video listo"
    } catch {
      status = (output == nil ? "" : "Toma guardada. Falló el montaje. ") + error.localizedDescription
    }
  }
}
