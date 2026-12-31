import SwiftUI
import AppKit
import Metal
import Charts
import UniformTypeIdentifiers
import AVKit

@main struct VideoWorkspace: App {
  @StateObject private var session = Session()
  var body: some Scene {
    Window("Lienzo", id: "canvas") {
      Workspace(session: session)
        .preferredColorScheme(.light)
        .frame(minWidth: 760, minHeight: 580)
        .onAppear {
          NSApp.setActivationPolicy(.regular)
          NSApp.activate(ignoringOtherApps: true)
        }
    }.windowStyle(.hiddenTitleBar).defaultSize(width: 1250, height: 820)
  }
}

struct Workspace: View {
  @ObservedObject var session: Session
  @ViewState var section = 1
  @ViewState var tab = 0
  @ViewState var right = 0
  @ViewState var showLeft = true
  @ViewState var negative = false
  @ViewState var tools = false
  @ViewState var draft: Workflow.Stroke?
  @ViewState var brush = BrushMode.move
  @ViewState var ink = Color.indigo
  @ViewState var diameter: CGFloat = 26
  @ViewState var compact = false
  @ViewState var fit = 0
  @ViewState var offset = CGSize.zero
  @GestureState var drag = CGSize.zero
  @GestureState var magnify = 1.0
  @ViewState var historyFilter = 0
  @ViewState var copied: Workflow?
  @ViewState var live: Sample?
  let coral = Color(red: 0.99, green: 0.37, blue: 0.30)
  let paper = Color(red: 0.955, green: 0.96, blue: 0.97)
  func choose(_ title: String, _ types: [UTType], directory: Bool = false) -> URL? {
    let panel = NSOpenPanel()
    panel.title = title
    panel.canChooseDirectories = directory
    panel.canChooseFiles = !directory
    if !directory { panel.allowedContentTypes = types }
    return panel.runModal() == .OK ? panel.url : nil
  }
  func input(_ title: String, _ icon: String, _ types: [UTType], _ file: Binding<URL?>) -> some View {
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
  func modelsFolder() {
    if let folder = choose("Carpeta de modelos", [], directory: true) {
      UserDefaults.standard.set(folder.path, forKey: "WorkspaceModels")
      session.reload(folder)
    }
  }

  var library: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Modelos").font(.title2.bold())
        Text("\(session.installed.count) de \(session.catalog.count)").foregroundStyle(.secondary)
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
                    .foregroundStyle(.white).frame(width: 33, height: 33)
                    .background(model.kind == "image" ? Color.teal : Color.indigo, in: RoundedRectangle(cornerRadius: 8))
                  VStack(alignment: .leading) {
                    Text(model.name).font(.headline)
                    Text(model.file).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Text(model.modes.map(\.rawValue).joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary)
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
    }.padding(20).frame(width: 530, height: 535).background(paper)
  }

  func gb(_ value: Double?) -> String {
    value.map { String(format: "%.2f GB", $0) } ?? "—"
  }
  var monitor: some View {
    let s = session.samples.last ?? live
    return VStack(alignment: .leading, spacing: 16) {
      Label("Rendimiento", systemImage: "gauge.with.dots.needle.67percent").font(.headline)
      LabeledContent("GPU del Mac", value: s?.gpu.map { "\($0) %" } ?? "—")
      if !session.samples.isEmpty { Chart(session.samples.suffix(90)) { point in
        if let gpu = point.gpu {
          LineMark(x: .value("Muestra", point.id), y: .value("GPU", gpu))
        }
      }.chartYScale(domain: 0...100).chartXAxis(.hidden).frame(height: 92) }
      Divider()
      LabeledContent("Metal", value: gb(s?.metal))
      LabeledContent("Pico Metal", value: gb(session.samples.compactMap(\.metal).max()))
      LabeledContent("Huella de la app", value: gb(s?.footprint))
      LabeledContent("RSS", value: gb(s?.rss))
      LabeledContent("Swap del Mac", value: gb(s?.swap))
      LabeledContent("Presión", value: [1:"Normal",2:"Amarilla",4:"Roja"][Int(s?.pressure ?? 0)] ?? "—")
      LabeledContent("Unificada total", value: gb(Double(ProcessInfo.processInfo.physicalMemory) / 1e9))
      if let last = session.intervals.last {
        Text(String(format: "Último intervalo  %.2f s", last))
        Text(String(format: "Media  %.2f s/paso", session.intervals.reduce(0,+) / Double(session.intervals.count)))
      }
      Text("La memoria unificada se comparte. Las cifras de Metal y del proceso se solapan.")
        .font(.caption).foregroundStyle(.secondary)
      Divider()
      ProgressView(value: Double(min(session.step, session.flow.steps)), total: Double(session.flow.steps))
      Text("Paso \(session.step) de \(session.flow.steps) · Local").font(.caption)
      Spacer()
      if let folder = session.folder {
        Button("Ver toma y mediciones") { NSWorkspace.shared.open(folder) }
      }
    }.monospacedDigit().padding(12).task {
      let device = MTLCreateSystemDefaultDevice()
      while !Task.isCancelled {
        if !session.running { live = Sample.read(0, device: device) }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
      }
    }
  }

  var flow: Workflow { session.flow }

  func icon(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 15)).frame(width: 26, height: 27).contentShape(Rectangle())
    }.buttonStyle(.plain).help(help).accessibilityLabel(help)
  }

  var rail: some View {
    VStack(spacing: 13) {
      Spacer().frame(height: 26)
      ForEach(0..<4) { index in
        let title = ["Proyectos","Configuraciones","Flujos","Modelos"][index]
        Button {
          if index == 3 { session.search = ""; session.browsing = true }
          else if section == index { showLeft.toggle() }
          else { section = index; showLeft = true }
        } label: {
          VStack(spacing: 6) {
            Image(systemName: ["rectangle.split.3x1","gearshape","point.3.connected.trianglepath.dotted","cube"][index]).font(.system(size: 17))
            Text(title).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.72).frame(width: 69)
          }.frame(width: 78, height: 53).contentShape(Rectangle())
            .overlay(alignment: .trailing) {
              if section == index && showLeft { Rectangle().fill(coral).frame(width: 3) }
            }
        }.foregroundColor(section == index && showLeft ? coral : .secondary)
          .disabled(index == 3 && session.running)
      }
      Spacer()
      icon("square.stack.3d.up", "Capas") { right = 1; session.monitoring = true }
      icon("cpu", "Rendimiento") { right = 2; session.monitoring = true }
      icon("sidebar.right", "Mostrar u ocultar herramientas") { session.monitoring.toggle() }
    }.buttonStyle(.plain).padding(.bottom, 16).background(.thinMaterial)
  }

  var body: some View {
    GeometryReader { area in
      let panel = session.monitoring && (area.size.width >= 987 || !showLeft)
      HStack(spacing: 0) {
        rail.onChange(of: showLeft) { open in
          if open && area.size.width < 987 { session.monitoring = false }
        }
        if showLeft {
          inspector.frame(width: 292).background(paper).clipShape(RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.08), radius: 7)
        }
        ZStack {
          BoardGrid().overlay(Color.black.opacity(0.085))
          HStack(spacing: 0) {
            canvas
            if panel { sidePanel.frame(width: 236).padding([.vertical,.trailing],15) }
          }
        }.clipped()
      }.onAppear {
        if area.size.width < 987 { session.monitoring = false }
      }.onChange(of: area.size.width) { width in
        if width < 987 && showLeft { session.monitoring = false }
      }.onChange(of: session.monitoring) { open in
        if open && area.size.width < 987 { showLeft = false }
      }.onChange(of: right) { _ in
        if area.size.width < 987 { showLeft = false }
      }
    }.tint(Color(red: 0.29, green: 0.32, blue: 0.37)).foregroundStyle(Color(red: 0.21, green: 0.24, blue: 0.3))
      .background(paper).ignoresSafeArea(.container, edges: .top)
      .sheet(isPresented: $session.browsing) { library }
  }
}

struct Card<Content: View>: View {
  let title: String
  let note: String
  let content: Content
  @ViewState private var expanded = true
  init(_ title: String, _ note: String, @ViewBuilder content: () -> Content) {
    self.title = title
    self.note = note
    self.content = content()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 11) {
      HStack {
        Text(title).font(.system(size: 13, weight: .semibold))
        Spacer()
        Button { expanded.toggle() } label: { Image(systemName: expanded ? "info.circle.fill" : "info.circle") }
          .buttonStyle(.plain).foregroundStyle(.secondary).help(note).accessibilityLabel("Ayuda de " + title)
      }.padding(.top, 7).padding(.horizontal, 9)
      if expanded {
        Text(note).font(.system(size: 10.5)).foregroundColor(Color(red: 0.45, green: 0.5, blue: 0.57))
          .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 9)
      }
      content
    }.padding(6).background(Color(red: 0.955, green: 0.96, blue: 0.97), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(.black.opacity(0.09),lineWidth: 0.7))
      .shadow(color: .black.opacity(0.047), radius: 4, y: 1)
  }
}

extension View {
  func well() -> some View {
    padding(.horizontal, 9).frame(maxWidth: .infinity, minHeight: 31, alignment: .leading)
      .background(.white, in: RoundedRectangle(cornerRadius: 6))
  }
}

// Explicit property wrapper for SDKs whose @State macro requires Xcode.
typealias ViewState<Value> = SwiftUI.State<Value>
