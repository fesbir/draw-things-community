import SwiftUI
import AppKit
import Charts
import UniformTypeIdentifiers
import AVKit

@main struct VideoWorkspace: App {
  @StateObject private var session = Session()
  var body: some Scene {
    Window("Video Workspace", id: "canvas") {
      Workspace(session: session)
        .frame(minWidth: 990, minHeight: 680)
        .onAppear {
          NSApp.setActivationPolicy(.regular)
          NSApp.activate(ignoringOtherApps: true)
        }
    }.defaultSize(width: 1250, height: 820)
  }
}

private struct Workspace: View {
  @ObservedObject var session: Session
  private func choose(_ title: String, _ types: [UTType], directory: Bool = false) -> URL? {
    let panel = NSOpenPanel()
    panel.title = title
    panel.canChooseDirectories = directory
    panel.canChooseFiles = !directory
    if !directory { panel.allowedContentTypes = types }
    return panel.runModal() == .OK ? panel.url : nil
  }
  private func input(_ title: String, _ icon: String, _ types: [UTType], _ file: Binding<URL?>) -> some View {
    HStack {
      Button { if let url = choose(title, types) { file.wrappedValue = url } } label: {
        Label(file.wrappedValue?.lastPathComponent ?? title, systemImage: icon)
          .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
      }.help(title)
      if file.wrappedValue != nil {
        Button { file.wrappedValue = nil } label: { Image(systemName: "xmark.circle") }
          .buttonStyle(.plain).help("Quitar referencia")
      }
    }
  }
  private var inspector: some View {
    Form {
      Section("Flujo") {
        TextField("Nombre", text: $session.flow.name)
        Picker("Referencias", selection: $session.flow.mode) {
          ForEach(Workflow.Mode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
        }.labelsHidden().pickerStyle(.segmented)
        input("Elegir imagen", "photo", [.image], $session.flow.image)
        if session.flow.mode == .motion {
          input("Video de movimiento", "film", [.movie], $session.flow.video)
        }
        input(session.flow.mode == .voice ? "Voz o sonido" : "Pista opcional", "waveform", [.audio], $session.flow.audio)
        Toggle("Usar pista original en el MP4", isOn: $session.flow.soundtrack)
          .disabled(session.flow.audio == nil)
        Text(session.flow.mode == .voice
          ? "La imagen y el audio guían la generación."
          : "El video guía el movimiento y la imagen aporta la referencia visual. El audio solo se monta al final.")
          .font(.caption).foregroundStyle(.secondary)
      }
      Section("MiniMax H3 · Ref2VA") {
        Picker("Modelo", selection: $session.flow.eightBit) {
          Text("4 bits").tag(false); Text("8 bits").tag(true)
        }
        Picker("Tamaño", selection: $session.flow.large) {
          Text("384 × 704").tag(false); Text("768 × 1408").tag(true)
        }
        TextField("Semilla", value: $session.flow.seed, format: .number.grouping(.never))
        LabeledContent("Muestreo", value: "8 pasos · 56 cuadros")
        LabeledContent("Turbo LoRA", value: "0,0625")
        Button("Carpeta de modelos…") {
          if let dir = choose("Modelos", [], directory: true) { session.flow.models = dir }
        }.help(session.flow.models.path)
      }
      Section("Mis flujos") {
        HStack {
          Button("Guardar") { session.save() }
          Button("Duplicar") {
            session.flow.id = UUID()
            session.flow.name += " · copia"
          }
        }
        ForEach(session.saved) { flow in
          Button(flow.name) { session.flow = flow; session.showingResult = false }
        }
      }
    }.formStyle(.grouped).disabled(session.running)
  }
  private var canvas: some View {
    VStack(spacing: 0) {
      HStack {
        Label("Lienzo", systemImage: "rectangle.on.rectangle")
        Spacer()
        if session.output != nil {
          Button(session.showingResult ? "Referencia" : "Resultado") { session.showingResult.toggle() }
        }
        Button { session.zoom = max(0.25, session.zoom-0.25) } label: { Image(systemName: "minus.magnifyingglass") }
        Button(session.zoom.formatted(.percent)) { session.zoom = 1 }
        Button { session.zoom = min(3, session.zoom+0.25) } label: { Image(systemName: "plus.magnifyingglass") }
      }.buttonStyle(.borderless).padding(12)
      Divider()
      ZStack {
        Color(nsColor: .underPageBackgroundColor)
        if session.showingResult, let player = session.player {
          VideoPlayer(player: player)
        } else if let image = session.image {
          Image(nsImage: image).resizable().scaledToFit().padding(20).scaleEffect(session.zoom)
        } else {
          VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 44, weight: .light))
            Text("Elige una imagen de referencia")
            Button("Abrir imagen…") {
              if let url = choose("Imagen", [.image]) { session.flow.image = url }
            }.disabled(session.running)
          }.foregroundStyle(.secondary)
        }
      }.clipped()
      Divider()
      HStack {
        Text("Descripción").font(.headline)
        Spacer()
        Button("Importar texto…") {
          if let url = choose("Guion", [.plainText]) {
            do { session.flow.prompt = try String(contentsOf: url, encoding: .utf8) }
            catch { session.status = error.localizedDescription }
          }
        }.disabled(session.running)
      }.padding(10)
      TextEditor(text: $session.flow.prompt).font(.body).padding(6).frame(height: 108)
        .disabled(session.running)
      HStack {
        Text(session.status).lineLimit(3).font(.callout)
        Spacer()
        if session.running {
          Button("Cancelar", role: .destructive) { session.stop() }.disabled(session.status == "Montando audio")
        } else {
          Button("Generar video") { session.showingResult = false; session.start() }
            .buttonStyle(.borderedProminent).disabled(!session.flow.ready)
        }
      }.padding(12)
    }
    .onChange(of: session.flow.image) { url in
      session.image = url.flatMap { NSImage(contentsOf: $0) }; session.showingResult = false
    }
    .onChange(of: session.output) { url in
      session.player?.pause(); session.player = url.map { AVPlayer(url: $0) }; session.showingResult = url != nil
    }
    .onChange(of: session.showingResult) { show in if !show { session.player?.pause() } }
  }

  private func gb(_ value: Double?) -> String {
    value.map { String(format: "%.2f GB", $0) } ?? "—"
  }
  private var monitor: some View {
    let s = session.samples.last
    return VStack(alignment: .leading, spacing: 16) {
      Label("Rendimiento", systemImage: "gauge.with.dots.needle.67percent").font(.headline)
      LabeledContent("GPU del Mac", value: s?.gpu.map { "\($0) %" } ?? "—")
      Chart(session.samples.suffix(90)) { point in
        if let gpu = point.gpu {
          LineMark(x: .value("Muestra", point.id), y: .value("GPU", gpu))
        }
      }.chartYScale(domain: 0...100).chartXAxis(.hidden).frame(height: 92)
      Divider()
      LabeledContent("Metal", value: gb(s?.metal))
      LabeledContent("Pico Metal", value: gb(session.samples.compactMap(\.metal).max()))
      LabeledContent("Huella de la app", value: gb(s?.footprint))
      LabeledContent("RSS", value: gb(s?.rss))
      LabeledContent("Swap del Mac", value: gb(s?.swap))
      LabeledContent("Presión", value: [1:"Normal",2:"Amarilla",4:"Roja"][Int(s?.pressure ?? 0)] ?? "—")
      Text("La memoria unificada se comparte. Las cifras de Metal y del proceso se solapan.")
        .font(.caption).foregroundStyle(.secondary)
      Divider()
      ProgressView(value: Double(session.step), total: 8)
      Text("Paso \(session.step) de 8 · Local").font(.caption)
      Spacer()
      if let folder = session.folder {
        Button("Ver toma y mediciones") { NSWorkspace.shared.open(folder) }
      }
    }.monospacedDigit().padding(16)
  }
  var body: some View {
    HSplitView {
      inspector.frame(minWidth: 300, idealWidth: 330, maxWidth: 410)
      canvas.frame(minWidth: 398)
      monitor.frame(minWidth: 245, idealWidth: 260, maxWidth: 360)
    }.tint(.blue)
  }
}
