import SwiftUI
import AppKit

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
      let board = NSPasteboard.general
      board.clearContents()
      guard board.setData(data,forType:Self.pasteType) else { throw CocoaError(.fileWriteUnknown) }
      open = false
    } catch { failure = error.localizedDescription }
  }
  private func paste() {
    guard let data = NSPasteboard.general.data(forType:Self.pasteType), data.count <= 800_000,
      let value = try? JSONDecoder().decode(Preset.self,from:data), value.model.isEmpty || Preset.validFile(value.model)
    else { failure = "Configuración no válida"; return }
    includeNegative = false
    selected = value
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
              .disabled(NSPasteboard.general.types?.contains(Self.pasteType) != true)
            row("Restablecer a lo recomendado",symbol:"arrow.counterclockwise") { open = false; recommend() }
              .disabled(session.flow.modelDisabled)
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
          if !community.contains(where:matches) && !local.contains(where:matches) {
            Text(refreshing ? "Actualizando…" : "Sin resultados").foregroundStyle(.secondary).padding()
          }
        }
      }.id(query)
    }
  }

  @ViewBuilder private func preview(_ item: Preset) -> some View {
    Button("‹ Configuraciones") { selected = nil }
    Text(item.name).font(.headline)
    Text(item.model.isEmpty ? "Desactivado" : item.model).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
    Divider()
    if let model = item.model.isEmpty ? Checkpoint.disabled : session.installed.first(where:{ $0.file == item.model }) {
      if let w = try? item.applying(to:session.flow,checkpoint:model,includeNegative:includeNegative) {
        Text("\(w.width) × \(w.height)  ·  \(w.steps) pasos")
        if w.mode != .still { Text("\(w.frames) cuadros  ·  \(w.mode.rawValue)") }
        if let sampler = w.sampler { Text(Workflow.samplers[sampler]) }
        if let guidance = w.guidance { Text("Guía  \(guidance.formatted())") }
        if let shift = w.shift { Text("Desplazamiento  \(shift.formatted())") }
        Text("Semilla  \(String(w.seed))")
        if let mode = w.effectiveNoiseMode { Text(mode.label) }
        if (w.repetitions ?? 1) > 1 { Text(w.sequence.label) }
        Text("LoRA  \(w.adapterWeights(control:false).count)  ·  Control  \(w.controls?.count ?? 0)")
        if let negative = item.negative, !negative.isEmpty {
          Toggle("Incluir descripción negativa",isOn:$includeNegative)
          Text(negative).font(.caption).lineLimit(4).help(negative)
        }
        Button("Aplicar configuración") {
          guard !session.running, session.record() else { return }
          session.flow = w
          session.record(action:"Configuración · " + item.name)
          open = false
        }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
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
