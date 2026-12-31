import SwiftUI
import AppKit
import Charts
import UniformTypeIdentifiers
import AVKit

@main struct VideoWorkspace: App {
  @StateObject private var session = Session()
  var body: some Scene {
    Window("Lienzo", id: "canvas") {
      Workspace(session: session)
        .preferredColorScheme(.light)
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
  private func modelsFolder() {
    if let folder = choose("Carpeta de modelos", [], directory: true) {
      UserDefaults.standard.set(folder.path, forKey: "WorkspaceModels")
      session.reload(folder)
    }
  }

  private var library: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Modelos").font(.title2.bold())
        Spacer()
        Button("Elegir carpeta…") { modelsFolder() }
        Button("Listo") { session.browsing = false }.keyboardShortcut(.defaultAction)
      }
      Text(session.flow.models.path).font(.caption).foregroundStyle(.secondary)
      TextField("Buscar por nombre o archivo", text: $session.search)
        .textFieldStyle(.roundedBorder)
      List {
        ForEach([true, false], id: \.self) { local in
          Section(local ? "En la carpeta" : "Catálogo sin instalar") {
            ForEach(session.catalog.filter { model in
              session.installed.contains(model) == local && (session.search.isEmpty ||
                (model.name + " " + model.file).localizedCaseInsensitiveContains(session.search))
            }) { model in
              Button {
                session.flow.select(model)
                session.browsing = false
              } label: {
                HStack {
                  Image(systemName: model.kind == "image" ? "photo" : "film")
                    .foregroundStyle(Color.accentColor)
                  VStack(alignment: .leading) {
                    Text(model.name).font(.headline)
                    Text(model.file).font(.caption).foregroundStyle(.secondary)
                  }
                  Spacer()
                  if local && model == session.flow.checkpoint { Image(systemName: "checkmark") }
                }.contentShape(Rectangle())
              }.buttonStyle(.plain).disabled(!local)
            }
          }
        }
      }.listStyle(.inset)
      Text("Solo se pueden seleccionar archivos locales. El motor comprueba los componentes auxiliares al generar.")
        .font(.caption).foregroundStyle(.secondary)
    }.padding(20).frame(width: 580, height: 590)
  }

  private var inspector: some View {
    Form {
      Section("Modelo") {
        if !session.installed.isEmpty {
          Picker("Modelo", selection: Binding(get: { session.flow.checkpoint }, set: { session.flow.select($0) })) {
            if !session.installed.contains(session.flow.checkpoint) {
              Text("No disponible").tag(session.flow.checkpoint)
            }
            ForEach(session.installed) { Text($0.name).tag($0) }
          }.labelsHidden().frame(maxWidth: .infinity)
        }
        HStack {
          Button { session.search = ""; session.browsing = true } label: {
            Label("Catálogo", systemImage: "magnifyingglass")
          }
          Spacer()
          Button { modelsFolder() } label: { Label("Carpeta", systemImage: "folder") }
        }.buttonStyle(.borderless)
        if session.installed.isEmpty { Text("Selecciona una carpeta con modelos.").foregroundStyle(.secondary) }
      }
      Section("Flujo") {
        TextField("Nombre", text: $session.flow.name)
        Picker("Entrada", selection: $session.flow.mode) {
          ForEach(session.flow.checkpoint.modes, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
        }
        if session.flow.mode != .still {
          input("Elegir imagen", "photo", [.image], $session.flow.image)
          if session.flow.mode == .motion || session.flow.mode == .joint {
            input("Video de movimiento", "film", [.movie], $session.flow.video)
          }
          input(session.flow.mode == .voice || session.flow.mode == .joint ? "Voz o sonido" : "Pista opcional", "waveform", [.audio], $session.flow.audio)
          Toggle("Incluir pista en el MP4", isOn: $session.flow.soundtrack).disabled(session.flow.audio == nil)
          Text(session.flow.mode == .joint ? "Experimental. Imagen, movimiento y voz guían la generación. Sincronía sin verificar." : session.flow.mode == .voice ? "La voz guía la generación." : "La pista se añade al exportar.")
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      Section("Generación") {
        if session.flow.checkpoint.kind == "ref2va" {
          Button("Perfil 768 × 1408 · 56 cuadros") {
            session.flow.width = 768
            session.flow.height = 1408
            session.flow.frames = 56
            session.flow.steps = 8
            session.flow.seed = 1503
            session.flow.turbo = true
          }
        }
        Menu("Tamaño   \(session.flow.width) × \(session.flow.height)") {
          ForEach([384,768,512,1024], id: \.self) { w in
            let h = w == 384 ? 704 : w == 768 ? 1408 : w
            Button("\(w) × \(h)") { session.flow.width = w; session.flow.height = h }
          }
        }
        Stepper("Ancho   \(session.flow.width)", value: $session.flow.width, in: 128...2048, step: 64)
        Stepper("Alto   \(session.flow.height)", value: $session.flow.height, in: 128...2048, step: 64)
        if session.flow.mode != .still {
          Stepper("Cuadros   \(session.flow.frames)", value: $session.flow.frames, in: 2...257)
        }
        Stepper("Pasos   \(session.flow.steps)", value: $session.flow.steps, in: 1...100)
        TextField("Semilla", value: $session.flow.seed, format: .number.grouping(.never))
        if session.flow.checkpoint.kind == "ref2va" {
          Toggle("Turbo LoRA · 0,0625", isOn: $session.flow.turbo)
        }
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
          Button(flow.name) { session.flow = flow; session.reload(flow.models, restoring: true); session.showingResult = false }
        }
      }
    }.formStyle(.grouped).disabled(session.running)
  }
  private var canvas: some View {
    VStack(spacing: 0) {
      HStack {
        Label(session.flow.mode.rawValue, systemImage: "rectangle.on.rectangle").font(.headline)
        Button { session.monitoring.toggle() } label: { Image(systemName: "sidebar.right") }.help("Rendimiento")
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
        Color(red: 0.925, green: 0.934, blue: 0.946)
        if session.showingResult, let still = session.resultImage {
          Image(nsImage: still).resizable().scaledToFit().padding(20).scaleEffect(session.zoom)
        } else
        if session.showingResult, let player = session.player {
          VideoPlayer(player: player)
        } else if session.flow.mode != .still, let image = session.image {
          Image(nsImage: image).resizable().scaledToFit().padding(20).scaleEffect(session.zoom)
        } else {
          Color.white.aspectRatio(CGFloat(session.flow.width) / CGFloat(session.flow.height), contentMode: .fit)
            .shadow(color: .black.opacity(0.13), radius: 9, y: 3).padding(26)
          if session.flow.mode != .still {
          VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 44, weight: .light))
            Text("Elige una imagen de referencia")
            Button("Abrir imagen…") {
              if let url = choose("Imagen", [.image]) { session.flow.image = url }
            }.disabled(session.running)
          }.foregroundStyle(.secondary)
          }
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
      TextEditor(text: $session.flow.prompt).font(.body).padding(6).frame(height: 76)
        .disabled(session.running)
      Divider()
      TextField("Descripción negativa", text: $session.flow.negative).textFieldStyle(.plain)
        .padding(12).disabled(session.running)
      Divider()
      HStack {
        Text(session.status).lineLimit(3).font(.callout)
        Spacer()
        if session.running {
          Button("Cancelar", role: .destructive) { session.stop() }.disabled(session.status == "Montando audio")
        } else {
          Button(session.flow.mode == .still ? "Generar imagen" : "Generar video") { session.showingResult = false; session.start() }
            .buttonStyle(.borderedProminent).disabled(!session.flow.ready || !session.installed.contains(session.flow.checkpoint))
        }
      }.padding(12)
    }
    .onChange(of: session.flow.image) { url in
      session.image = url.flatMap { NSImage(contentsOf: $0) }; session.showingResult = false
    }
    .onChange(of: session.output) { url in
      session.player?.pause()
      session.resultImage = url.flatMap { $0.pathExtension == "png" ? NSImage(contentsOf: $0) : nil }
      session.player = url.flatMap { $0.pathExtension == "mp4" ? AVPlayer(url: $0) : nil }
      session.showingResult = url != nil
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
      ProgressView(value: Double(min(session.step, session.flow.steps)), total: Double(session.flow.steps))
      Text("Paso \(session.step) de \(session.flow.steps) · Local").font(.caption)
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
      if session.monitoring { monitor.frame(minWidth: 245, idealWidth: 260, maxWidth: 360).background(.regularMaterial) }
    }.tint(.blue).background(.white).sheet(isPresented: $session.browsing) { library }
  }
}
