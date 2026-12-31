import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ConfigurationMenu: View {
  @ObservedObject var session: Session
  @Binding var open: Bool
  var recommend: () -> Void
  @ViewState private var query = ""
  @ViewState private var title = ""
  @ViewState private var saving = false
  @ViewState private var selected: Preset?
  @ViewState private var includeNegative = false
  @ViewState private var failure = ""
  @ViewState private var refreshing = false
  @ViewState private var hovered: String?
  @ViewState private var imported:[Preset] = []
  @ViewState private var community: [Preset] = []
  @ViewState private var local: [Preset] = []
  @FocusState private var focused: Bool

  private static let savedKey = "NamedConfigurations"
  private static let indexKey = "CommunityConfigurations"
  private static let pasteType = NSPasteboard.PasteboardType("com.fesbir.videoworkspace.configuration")
  private func matches(_ p: Preset) -> Bool {
    query.isEmpty || p.name.localizedStandardContains(query)
  }
  private func store(_ presets: [Preset]) {
    do {
      let data = try JSONEncoder().encode(presets)
      UserDefaults.standard.set(data,forKey:Self.savedKey)
      local = presets
      saving = false
      selected = nil
      query = ""
    } catch { failure = error.localizedDescription }
  }
  private func save() {
    do {
      let preset = try Preset(session.flow,name:title.trimmingCharacters(in:.whitespacesAndNewlines))
      store([preset] + local)
    } catch { failure = error.localizedDescription }
  }
  private func copy() {
    do {
      let data = try JSONEncoder().encode(Preset(session.flow,name:"Configuración copiada"))
      let item = NSPasteboardItem()
      guard item.setData(data,forType:Self.pasteType) else { throw CocoaError(.fileWriteUnknown) }
      if !session.flow.modelDisabled {
        let json = try Preset.exportSettings(session.flow)
        guard item.setString(String(decoding:json,as:UTF8.self),forType:.string) else {
          throw CocoaError(.fileWriteUnknown)
        }
      }
      let board = NSPasteboard.general
      board.clearContents()
      guard board.writeObjects([item]) else { throw CocoaError(.fileWriteUnknown) }
      open = false
    } catch { failure = error.localizedDescription }
  }

  private func review(_ items:[Preset]) {
    failure = ""
    query = ""
    includeNegative = false
    imported = items
    selected = items.count == 1 ? items.first : nil
  }

  private func paste() {
    let board = NSPasteboard.general
    if let data = board.data(forType:Self.pasteType), data.count <= 800_000,
      let value = try? JSONDecoder().decode(Preset.self,from:data),
      value.model.isEmpty || Preset.validFile(value.model) {
      review([value])
    } else if let text = board.string(forType:.string), text.utf8.count <= 4_000_000,
      let items = try? Preset.exchange(Data(text.utf8)) {
      review(items)
    } else { failure = "El portapapeles no contiene una configuración compatible." }
  }

  private func loadJSON() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.title = "Revisar configuraciones de Draw Things"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let handle = try FileHandle(forReadingFrom:url)
      defer { try? handle.close() }
      let bytes = try handle.read(upToCount:4_000_001) ?? Data()
      review(try Preset.exchange(bytes))
    } catch {
      failure = "No se pudo leer la configuración. Comprueba el modelo, los parámetros y el tamaño del JSON (máximo 4 MB)."
    }
  }

  private func saveJSON() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = "Configuración.json"
    panel.message = "Guarda ajustes de generación para Draw Things sin textos, rutas ni medios del proyecto."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try Preset.exportSettings(session.flow,named:url.deletingPathExtension().lastPathComponent)
        .write(to:url,options:.atomic)
      open = false
    } catch { failure = error.localizedDescription }
  }

  private func refresh() async {
    refreshing = true
    defer { refreshing = false }
    do {
      let url = URL(string:"https://models.drawthings.ai/configs.json")!
      let (data,response) = try await URLSession(configuration:.ephemeral).data(from:url)
      guard (response as? HTTPURLResponse)?.statusCode == 200,
        response.url?.host == url.host, let items = try? Preset.community(data), !items.isEmpty
      else { throw CocoaError(.fileReadCorruptFile) }
      UserDefaults.standard.set(data,forKey:Self.indexKey)
      community = items
      failure = ""
    } catch { failure = "No se pudo actualizar. Se conserva la lista anterior." }
  }

  private func row(_ text: String, symbol: String? = nil, action: @escaping () -> Void) -> some View {
    Button(action:action) {
      HStack {
        Text(text).lineLimit(1).truncationMode(.middle)
        Spacer()
        if let symbol { Image(systemName:symbol).foregroundStyle(.secondary) }
      }.padding(.horizontal,9).frame(height:28).contentShape(Rectangle())
        .background(hovered == text ? Color.primary.opacity(0.07) : .clear,in:RoundedRectangle(cornerRadius:7))
    }.buttonStyle(.plain).onHover { over in hovered = over ? text : nil }
  }
  private func items(_ presets: [Preset]) -> some View {
    ForEach(presets.filter(matches)) { value in
      row(value.name) {
        includeNegative = false
        selected = value
        failure = ""
      }.help(value.model)
    }
  }
  private var list: some View {
    VStack(spacing:7) {
      HStack {
        Image(systemName:"magnifyingglass")
        TextField("Buscar",text:$query).textFieldStyle(.plain).focused($focused)
        if !query.isEmpty {
          Button { query = ""; focused = true } label: { Image(systemName:"xmark.circle.fill") }
            .buttonStyle(.plain).help("Borrar texto")
        }
      }.padding(.horizontal,10).frame(height:29).background(.black.opacity(0.055),in:Capsule())
        .padding(.horizontal,5)
      ScrollView {
        LazyVStack(alignment:.leading,spacing:0) {
          if query.isEmpty {
            row("Duplicar",symbol:"plus.square.on.square") {
              title = session.flow.checkpoint.name + " · copia"
              save()
            }
            row("Guardar como…",symbol:"square.and.arrow.down") {
              title = session.flow.checkpoint.name
              saving = true
            }
            Divider().padding(5)
            row("Copiar configuración",symbol:"doc.on.doc",action:copy)
            row("Pegar configuración",symbol:"doc.on.clipboard",action:paste)
              .help("Admite configuraciones de Video Workspace y JSON de Draw Things")
            row("Importar JSON…",symbol:"square.and.arrow.down",action:loadJSON)
            row("Exportar JSON…",symbol:"square.and.arrow.up",action:saveJSON)
              .disabled(session.flow.modelDisabled)
            row("Restablecer a lo recomendado",symbol:"arrow.counterclockwise") { open = false; recommend() }
              .disabled(session.flow.modelDisabled)
            Divider().padding(5)
          }
          if !imported.isEmpty {
            HStack {
              Text("Por revisar (\(imported.count))").bold()
              Spacer()
              Button { imported = [] } label: { Image(systemName:"xmark.circle") }
                .buttonStyle(.plain).help("Descartar lista importada")
            }.padding(8)
            items(imported)
            Divider().padding(5)
          }
          if local.contains(where:matches) {
            Text("Mis configuraciones").bold().padding(8)
            items(local)
            Divider().padding(5)
          }
          HStack {
            Text("Configuraciones de la Comunidad").fontWeight(.semibold)
            Spacer()
            Button { Task { await refresh() } } label: { Image(systemName:"arrow.clockwise") }
              .buttonStyle(.plain).disabled(refreshing).help("Actualizar configuraciones de Draw Things")
          }.font(.system(size:12)).foregroundStyle(.secondary).padding(8)
          items(community)
          if !community.contains(where:matches) && !local.contains(where:matches) && !imported.contains(where:matches) {
            Text(refreshing ? "Actualizando…" : "Sin resultados").foregroundStyle(.secondary).padding()
          }
        }
      }.id(query)
    }
  }

  @ViewBuilder private func preview(_ item: Preset) -> some View {
    Button("‹ Configuraciones") { selected = nil }
    Text(item.name).font(.headline)
    if item.name != item.model { Text(item.model.isEmpty ? "Desactivado" : item.model).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
    if let omitted = item.omitted, !omitted.isEmpty {
      DisclosureGroup("Ajustes omitidos (\(omitted.count))") {
        Text(omitted.joined(separator:", ")).font(.caption).textSelection(.enabled)
      }.font(.caption).foregroundStyle(.secondary)
    }
    if imported.contains(where:{ $0.id == item.id }) {
      Button("Guardar en Mis configuraciones") {
        var saved = item
        saved.id = UUID()
        store([saved] + local)
        guard local.first?.id == saved.id else { return }
        imported.removeAll { $0.id == item.id }
      }
    }
    Divider()
    if let model = item.model.isEmpty ? Checkpoint.disabled : session.installed.first(where:{ $0.file == item.model }) {
      if let w = try? item.applying(to:session.flow,checkpoint:model,includeNegative:includeNegative) {
        Text("\(String(w.width)) × \(String(w.height))  ·  \(w.steps) pasos")
        if w.mode != .still { Text("\(w.frames) cuadros  ·  \(w.mode.rawValue)") }
        let version = session.models.first { !$0.isAdapter && $0.file == w.model }?.version
        let family = ModelSampling(rawValue:version ?? "")
        if let family { Text(family.summary(w.extras ?? EngineOptions())).font(.caption) }
        if family != .cascade, w.extras?.hiresFix == true, let first = w.firstPass {
          Text("Primera pasada  " + first.label)
          Text("Fuerza de la segunda pasada  " + (w.extras?.hiresFixStrength ?? 0.7).formatted(.percent))
        }
        if let file = w.extras?.refinerModel {
          let name = session.refinement(w)?.name ?? file
          Text("Refinador · " + name).font(.caption).textSelection(.enabled)
          Text("Inicio  " + (w.extras?.refinerStart ?? 0.85).formatted(.percent))
          if session.refinement(w) == nil {
            Text("Refinador incompatible o fuera del catálogo. Revísalo en Avanzado.")
              .foregroundStyle(.orange).font(.caption)
          }
        }
        if let sampler = w.sampler { Text(Workflow.samplers[sampler]) }
        if let guidance = w.guidance { Text("Guía  \(guidance.formatted())") }
        if let shift = w.shift { Text("Desplazamiento  \(shift.formatted())") }
        Text("Semilla  \(String(w.seed))")
        if let mode = w.effectiveNoiseMode { Text(mode.label) }
        if let count = w.repetitions, count > 1 { Text("\(count) tomas · \(w.sequence.label)") }
        Text("LoRA  \(w.adapterWeights(control:false).count)  ·  Control  \(w.controls?.count ?? 0)")
        ForEach(w.adapterWeights(control:false).keys.sorted(),id:\.self) { file in
          Text("LoRA · \(file) · \((w.adapterWeights(control:false)[file] ?? 0).formatted())")
            .font(.caption).textSelection(.enabled)
          if let issue = session.adapterIssue(file,request:w) {
            Text(issue).font(.caption).foregroundStyle(.orange)
          } else if w.extras?.refinerModel != nil {
            let stage = w.adapterModes?[file] ?? "all"
            let lora = session.models.first { $0.kind == "lora" && $0.file == file }
            let label = lora.flatMap { session.stages($0,request:w)?.automaticLabel }
            Text(stage == "all" ? label ?? "Auto" : stage == "base" ? "Solo modelo base" : "Solo refinador")
              .font(.caption).foregroundStyle(.secondary)
          }
        }
        ForEach((w.controls ?? [:]).keys.sorted(),id:\.self) { file in
          Text("Control · \(file) · \((w.controls?[file] ?? 0).formatted())")
            .font(.caption).textSelection(.enabled)
        }
        if let negative = item.negative, !negative.isEmpty {
          Toggle("Incluir descripción negativa",isOn:$includeNegative)
          Text(negative).font(.caption).lineLimit(4).help(negative)
        }
        Button {
          guard !session.running, session.record() else { return }
          session.flow = w
          session.record(action:"Configuración · " + item.name)
          open = false
        } label: {
          Text("Aplicar configuración").foregroundStyle(.white).fontWeight(.medium)
            .frame(maxWidth:.infinity,minHeight:30)
            .background(Color(red:0.76,green:0.21,blue:0.15),in:RoundedRectangle(cornerRadius:7))
        }.buttonStyle(.plain).keyboardShortcut(.defaultAction)
      } else { Text("Estos parámetros son incompatibles con el modelo o el flujo actual.") }
    } else {
      Text("Este modelo no está instalado. Puedes revisar sus componentes antes de descargarlo.")
      Button("Ver en Modelos") {
        session.search = item.model
        session.libraryFilter = 0
        open = false
        session.browsing = true
      }
    }
    if local.contains(where:{ $0.id == item.id }) {
      Divider()
      Button("Eliminar configuración",role:.destructive) { store(local.filter { $0.id != item.id }) }
    }
  }

  var body: some View {
    VStack(alignment:.leading,spacing:10) {
      if saving {
        Text("Guardar como…").font(.headline)
        TextField("Nombre",text:$title).onSubmit { if !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { save() } }
        HStack {
          Button("Cancelar") { saving = false }
          Button("Guardar",action:save).disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }
        Spacer()
      } else if let selected {
        ScrollView { VStack(alignment:.leading,spacing:12) { preview(selected) }.frame(maxWidth:.infinity,alignment:.leading) }
      } else { list }
      if !failure.isEmpty { Text(failure).foregroundStyle(.red).font(.caption) }
    }.font(.system(size:13)).padding(.horizontal,10).padding(.vertical,13)
      .onExitCommand { open = false }
      .task {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey:Self.savedKey) {
          local = (try? JSONDecoder().decode([Preset].self,from:data)) ?? []
        }
        if let data = defaults.data(forKey:Self.indexKey) ??
          Bundle.main.url(forResource:"CommunityConfigs",withExtension:"json").flatMap({ try? Data(contentsOf:$0) }) {
          community = (try? Preset.community(data)) ?? []
        }
        await Task.yield()
        focused = true
      }
  }
}
