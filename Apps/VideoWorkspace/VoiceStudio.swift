import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

private struct VoiceTimes: Decodable {
  let duration, setup, load, synthesis, total, peakGB: Double
}

private struct VoiceJob: Encodable {
  let text, transcript, reference, model, folder: String
  let seed: UInt32
}

@MainActor private final class SpeechTask: ObservableObject {
  @Published var running = false
  @Published var status = ""
  @Published var result: URL?
  @Published var duration = 0.0
  @Published var times: VoiceTimes?
  private var player: AVAudioPlayer?
  private var worker: Process?
  private var cancelled = false

  func play() {
    guard let result else { return }
    do {
      player = try AVAudioPlayer(contentsOf:result)
      guard player?.play() == true else { throw CocoaError(.fileReadCorruptFile) }
    } catch { status = error.localizedDescription }
  }

  func stop() {
    player?.stop()
    if let worker, worker.isRunning {
      cancelled = true
      worker.terminate()
    }
  }

  func openResult(_ file: URL) {
    player?.stop()
    result = nil
    times = nil
    do {
      let clip = try AVAudioPlayer(contentsOf:file)
      let record = try? JSONDecoder().decode(VoiceTimes.self,from:Data(contentsOf:
        file.deletingLastPathComponent().appendingPathComponent("metrics.json")))
      duration = clip.duration
      result = file
      if file.lastPathComponent == "voz.wav", let record, abs(clip.duration-record.duration) < 0.01 {
        times = record
      }
      status = "Voz lista"
    } catch { status = error.localizedDescription }
  }

  func run(text:String, transcript:String, reference:String, seed:UInt32, runtime:URL) {
    guard !running else { return }
    let fm = FileManager.default
    let python = runtime.appendingPathComponent("env/bin/python")
    let model = runtime.appendingPathComponent("Qwen3-TTS-12Hz-1.7B-Base-bf16")
    guard fm.isExecutableFile(atPath:python.path),
      fm.fileExists(atPath:model.appendingPathComponent("model.safetensors").path),
      let script = Bundle.main.url(forResource:"synthesize",withExtension:"py")
    else { status = "Revisa la instalación local de MLX y Qwen3-TTS."; return }
    stop()
    cancelled = false
    result = nil
    times = nil
    let process = Process()
    do {
      let folder = try fm.url(for:.musicDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
        .appendingPathComponent("VideoWorkspace/Voces").appendingPathComponent(UUID().uuidString)
      try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
      let request = VoiceJob(text:text,transcript:transcript,reference:reference,
        model:model.path,folder:folder.path,seed:seed)
      let data = try JSONEncoder().encode(request)
      let input = Pipe()
      let log = folder.appendingPathComponent("motor.log")
      guard fm.createFile(atPath:log.path,contents:nil,attributes:[.posixPermissions:0o600])
      else { throw CocoaError(.fileWriteUnknown) }
      let console = try FileHandle(forWritingTo:log)
      defer { try? console.close() }
      process.executableURL = python
      process.arguments = ["-I",script.path]
      process.currentDirectoryURL = folder
      process.environment = ProcessInfo.processInfo.environment.filter {
        ["HOME","PATH","TMPDIR","LANG","USER"].contains($0.key)
      }
      process.standardInput = input
      process.standardOutput = console
      process.standardError = console
      process.terminationHandler = { [weak self] ended in
        let success = ended.terminationStatus == 0
        Task { @MainActor in
          guard let self else { return }
          self.running = false
          self.worker = nil
          if self.cancelled { self.status = "Síntesis cancelada" }
          else if success { self.openResult(folder.appendingPathComponent("voz.wav")) }
          else {
            let last = (try? String(contentsOf:log,encoding:.utf8))?.split(separator:"\n").last
            self.status = String((last ?? "No se pudo sintetizar la voz.").prefix(180))
          }
        }
      }
      try process.run()
      running = true
      worker = process
      status = "Cargando el modelo y sintetizando…"
      DispatchQueue.global(qos:.userInitiated).async {
        defer { try? input.fileHandleForWriting.close() }
        try? input.fileHandleForWriting.write(contentsOf:data)
      }
    } catch { status = error.localizedDescription }
  }
}

struct VoiceStudio: View {
  @ObservedObject var session: Session
  @Environment(\.dismiss) private var dismiss
  @StateObject private var job = SpeechTask()
  @ViewState private var text = ""
  @ViewState private var transcript = ""
  @ViewState private var reference = ""
  @ViewState private var seed = "19"
  @ViewState private var runtime = URL(fileURLWithPath:
    Bundle.main.object(forInfoDictionaryKey:"LocalVoiceRuntime") as? String ?? "/nonexistent")
  private var words: Int { text.split(whereSeparator: { $0.isWhitespace }).count }
  private var ready: Bool {
    (1...45).contains(words) && !transcript.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
      && !reference.isEmpty && UInt32(seed) != nil && !job.running && !session.running
  }

  private func chooseReference() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.wav]
    panel.directoryURL = runtime
    guard panel.runModal() == .OK, let url = panel.url else { return }
    reference = url.path
    transcript = (try? String(contentsOf:url.deletingPathExtension().appendingPathExtension("txt"),
      encoding:.utf8)) ?? ""
  }

  private func editor(_ title:String,_ binding:Binding<String>) -> some View {
    VStack(alignment:.leading,spacing:5) {
      Text(title).font(.headline)
      TextEditor(text:binding).font(.body).scrollContentBackground(.hidden)
        .padding(6).frame(height:66).background(.background,in:RoundedRectangle(cornerRadius:8))
        .overlay(RoundedRectangle(cornerRadius:8).stroke(.quaternary)).accessibilityLabel(title)
    }
  }

  var body: some View {
    VStack(alignment:.leading,spacing:14) {
      HStack {
        Image(systemName:"waveform").font(.title).foregroundStyle(.orange)
        VStack(alignment:.leading) {
          Text("Voz local").font(.title2.bold())
          Text("Qwen3-TTS 1.7B Base · MLX · Español").foregroundStyle(.secondary)
        }
        Spacer()
        Button("Abrir toma…") {
          let panel = NSOpenPanel()
          panel.allowedContentTypes = [.wav]
          if panel.runModal() == .OK, let url = panel.url { job.openResult(url) }
        }.help("Abre un WAV para escucharlo o usarlo en el proyecto").disabled(job.running)
        Button("Cerrar") { dismiss() }.disabled(job.running)
      }
      Divider()
      VStack(alignment:.leading,spacing:10) {
        HStack {
          Button("Elegir referencia WAV…",action:chooseReference)
          Text(reference.isEmpty ? "WAV autorizado · 1–30 s" :
            URL(fileURLWithPath:reference).lastPathComponent).foregroundStyle(.secondary).lineLimit(1)
          Spacer()
          Text("Semilla")
          TextField("Semilla",text:$seed).frame(width:80)
        }
        editor("Transcripción exacta de la referencia",$transcript)
        editor("Frase que quieres escuchar",$text)
        HStack {
          Text("\(words) de 45 palabras · WAV de 24 kHz").foregroundStyle(.secondary).font(.caption)
          Spacer()
          Button("Sintetizar voz") {
            if let value = UInt32(seed) {
              job.run(text:text,transcript:transcript,reference:reference,seed:value,runtime:runtime)
            }
          }.buttonStyle(.borderedProminent).disabled(!ready)
        }
      }.disabled(job.running)
      Divider()
      if job.running {
        HStack { ProgressView().controlSize(.small); Text(job.status); Spacer(); Button("Cancelar") { job.stop() } }
      } else if let url = job.result {
        HStack {
          Button { job.play() } label: { Label("Escuchar",systemImage:"play.fill") }
          Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
          Spacer()
          Button("Usar como pista") {
            session.flow.audio = url
            session.flow.audioStart = nil
            session.flow.soundtrack = true
            dismiss()
          }.disabled(session.running || session.flow.mode == .still)
        }
        if let times = job.times {
          Text(String(format:"Audio %.2f s · Carga %.2f s · Síntesis %.2f s · Total %.2f s · MLX %.2f GB",
          times.duration,times.load,times.synthesis,times.total,times.peakGB)).font(.caption.monospacedDigit())
        } else {
          Text(String(format:"Audio %.2f s",job.duration)).font(.caption.monospacedDigit())
        }
      } else {
        Text(job.status.isEmpty ? "La voz se guarda por separado. Puedes escucharla antes de añadirla." : job.status)
          .font(.callout).foregroundStyle(.secondary).lineLimit(3)
      }
    }.padding(22).frame(width:560).interactiveDismissDisabled(job.running)
      .onDisappear { job.stop() }
  }
}
