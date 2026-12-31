import SwiftUI
import UniformTypeIdentifiers

struct ScriptDraft: Identifiable, Codable {
  var id = UUID()
  var name = "Nuevo script.js"
  var source = "const config = pipeline.configuration;\nconsole.log(config);"
  var origin: String?
}

struct CommunityScript: Codable, Identifiable {
  let folder, name, file, author, description: String
  var id: String { folder }
  static let root = URL(string:"https://raw.githubusercontent.com/drawthingsai/community-scripts/main/")!
  static var catalog: [Self] {
    guard let url = Bundle.main.url(forResource:"CommunityScripts",withExtension:"json"),
      let data = try? Data(contentsOf:url) else { return [] }
    return (try? JSONDecoder().decode([Self].self,from:data)) ?? []
  }

  static func refresh() async throws -> [Self] {
    let (data,response) = try await URLSession.shared.data(from:root.appendingPathComponent("scripts.txt"))
    guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 16_384,
      let list = String(data:data,encoding:.utf8) else { throw URLError(.badServerResponse) }
    let folders = list.split(whereSeparator:\.isNewline).map(String.init)
    guard (1...128).contains(folders.count), Set(folders).count == folders.count,
      folders.allSatisfy({ $0.range(of:"^[a-zA-Z0-9_-]+$",options:.regularExpression) != nil })
    else { throw URLError(.cannotParseResponse) }
    var rows: [Self] = []
    for folder in folders {
      let url = root.appendingPathComponent("scripts/\(folder)/metadata.json")
      let (bytes,response) = try await URLSession.shared.data(from:url)
      guard (response as? HTTPURLResponse)?.statusCode == 200, bytes.count < 128_000,
        var row = try JSONSerialization.jsonObject(with:bytes) as? [String:Any]
      else { throw URLError(.badServerResponse) }
      row["folder"] = folder
      rows.append(try JSONDecoder().decode(Self.self,from:JSONSerialization.data(withJSONObject:row)))
    }
    return rows
  }

  func fetch() async throws -> ScriptDraft {
    guard [folder,file].allSatisfy({ !$0.hasPrefix(".") && !$0.contains("/") && !$0.contains("\\") }),
      file.hasSuffix(".js") else { throw URLError(.badURL) }
    let url = Self.root.appendingPathComponent("scripts/\(folder)/\(file)")
    let (data,response) = try await URLSession.shared.data(from:url)
    guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 400_000,
      let source = String(data:data,encoding:.utf8) else { throw URLError(.cannotDecodeContentData) }
    return ScriptDraft(name:file,source:source,origin:"\(name) · \(author) · drawthingsai/community-scripts")
  }
}

struct ScriptLibrary: View {
  @ObservedObject var session: Session
  @Binding var draft: ScriptDraft?
  @AppStorage("workspaceScripts") private var data = Data()
  @ViewState private var selected: CommunityScript?
  @ViewState private var downloading = false
  @ViewState private var message = ""
  @AppStorage("communityScriptsCatalog") private var cached = Data()
  @ViewState private var catalogMessage = ""
  private var catalog: [CommunityScript] {
    (try? JSONDecoder().decode([CommunityScript].self,from:cached)) ?? CommunityScript.catalog
  }

  var body: some View {
    Card("Local","Crea rutinas en JavaScript o abre un archivo de este Mac. Revisa sus cambios antes de aplicarlos al proyecto.") {
      entry(ScriptDraft(name:"REPL.js",source:"console.log(pipeline.prompts);\nconsole.log(pipeline.configuration);"))
      ForEach((try? JSONDecoder().decode([ScriptDraft].self,from:data)) ?? []) { item in
        entry(item)
      }
      Button {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.javaScript]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
          let bytes = try Data(contentsOf:url,options:.mappedIfSafe)
          guard bytes.count <= 400_000, let text = String(data:bytes,encoding:.utf8)
          else { throw CocoaError(.fileReadCorruptFile) }
          message = ""
          draft = ScriptDraft(name:url.lastPathComponent,source:text)
        } catch { message = "Se necesita un archivo JS UTF-8 de hasta 400 kB." }
      } label: { Label("Importar script…",systemImage:"square.and.arrow.down").well() }.buttonStyle(.plain)
      if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.orange) }
    }
    Card("Preajustes","Acciones integradas para tareas frecuentes del lienzo.") {
      Button {
        guard session.record() else { return }
        let original = session.flow
        session.flow.strength = 0.7
        if !session.record(action:"Imagen a imagen · 70 %") { session.flow = original }
      } label: {
        HStack {
          Text("De imagen a imagen con una fuerza del 70%")
          Spacer()
          Image(systemName:session.flow.strength == 0.7 ? "checkmark" : "play.fill").font(.caption)
        }.padding(.vertical,5).well()
      }.buttonStyle(.plain).disabled(session.flow.mode != .still)
    }
    Card("Scripts de la comunidad","Consulta el código del repositorio de Draw Things. La descarga abre el editor sin ejecutar el script.") {
      Button {
        downloading = true
        catalogMessage = "Actualizando catálogo…"
        Task {
          defer { downloading = false }
          do {
            let rows = try await CommunityScript.refresh()
            cached = try JSONEncoder().encode(rows)
            catalogMessage = "\(rows.count) scripts disponibles"
          } catch { catalogMessage = "No se pudo actualizar. " + error.localizedDescription }
        }
      } label: { Label("Actualizar catálogo",systemImage:"arrow.clockwise").well() }
        .buttonStyle(.plain).disabled(downloading)
      if !catalogMessage.isEmpty { Text(catalogMessage).font(.caption) }
      ForEach(catalog) { item in
        DisclosureGroup(isExpanded:Binding(get:{ selected?.id == item.id },set:{ selected = $0 ? item : nil })) {
          VStack(alignment:.leading,spacing:5) {
            Text(item.author).bold()
            Text(item.description)
            Button("Descargar para revisar…") {
              downloading = true
              Task {
                defer { downloading = false }
                do { draft = try await item.fetch() }
                catch { catalogMessage = error.localizedDescription }
              }
            }.disabled(downloading)
          }.font(.caption).padding(.vertical,7)
        } label: { Text(item.name) }.well()
      }
      Link("Repositorio de la comunidad",destination:URL(string:"https://github.com/drawthingsai/community-scripts")!).well()
    }
  }

  func entry(_ item: ScriptDraft) -> some View {
    Button { draft = item } label: {
      HStack { Text(item.name).lineLimit(1); Spacer(); Image(systemName:"chevron.right").font(.caption) }.well()
    }.buttonStyle(.plain)
  }
}

struct ScriptEditor: View {
  @ObservedObject var session: Session
  @Environment(\.dismiss) var dismiss
  @AppStorage("workspaceScripts") private var data = Data()
  @ViewState private var draft: ScriptDraft
  @ViewState private var report: ScriptReport?
  @ViewState private var index = 0
  @ViewState private var working = false
  @ViewState private var message = ""
  @ViewState private var baseline: ScriptParameters?
  @ViewState private var confirmRemoval = false

  init(session:Session,initial:ScriptDraft) {
    self.session = session
    _draft = ViewState(initialValue:initial)
  }
  var saved: [ScriptDraft] { (try? JSONDecoder().decode([ScriptDraft].self,from:data)) ?? [] }
  var plan: ScriptParameters? {
    guard let report, report.plans.indices.contains(index) else { return nil }
    return report.plans[index]
  }

  var body: some View {
    VStack(alignment:.leading,spacing:10) {
      HStack {
        Image(systemName:"doc.text")
        TextField("Nombre del script",text:$draft.name).textFieldStyle(.plain).font(.headline)
        if saved.contains(where:{ $0.id == draft.id }) {
          Button("Eliminar…") { confirmRemoval = true }
        }
        Button("Guardar") { save() }.disabled(draft.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        Button("Cerrar") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      if let origin = draft.origin { Text(origin).font(.caption).foregroundStyle(.secondary) }
      Text("JavaScript · pipeline.run prepara propuestas. Sin generación, acceso a archivos ni descargas desde el código.").font(.caption)
      TextEditor(text:$draft.source).font(.system(size:12,design:.monospaced))
        .disableAutocorrection(true).padding(6).background(.white,in:RoundedRectangle(cornerRadius:8))
        .onChange(of:draft.source) { _ in report = nil; message = "" }.disabled(working)
      HStack {
        Button("Evaluar") { preview() }.keyboardShortcut(.return,modifiers:.command)
          .disabled(working || draft.source.isEmpty)
        if working { ProgressView().controlSize(.small) }
        Text(message).font(.caption)
        Spacer()
        if let report, report.plans.count > 1 {
          Stepper("Propuesta \(index+1) de \(report.plans.count)",value:$index,in:0...(report.plans.count-1))
        }
      }
      ScrollView {
        VStack(alignment:.leading,spacing:6) {
          if let report { Text(report.log).textSelection(.enabled) }
          if let plan, let baseline {
            let diff = plan.differences(from:baseline)
            Text(diff.isEmpty ? "Sin cambios" : diff).textSelection(.enabled)
            if (try? plan.applying(to:session.flow)) == nil {
              Text("La propuesta es incompatible con el modelo o los límites del flujo.").foregroundStyle(.orange)
            }
          }
        }.frame(maxWidth:.infinity,alignment:.leading)
      }.font(.system(size:11,design:.monospaced)).padding(8).frame(height:116).background(.white,in:RoundedRectangle(cornerRadius:8))
      HStack {
        Text("Consola y vista previa").foregroundStyle(.secondary)
        Spacer()
        Button("Aplicar al flujo") { apply() }.buttonStyle(.borderedProminent)
          .disabled(session.running || baseline != ScriptParameters(session.flow) || plan == baseline ||
            (try? plan?.applying(to:session.flow)) == nil)
      }
    }.padding(18).frame(width:620,height:510)
      .alert("¿Eliminar este script local?",isPresented:$confirmRemoval) {
        Button("Cancelar",role:.cancel) {}
        Button("Eliminar",role:.destructive) {
          if let encoded = try? JSONEncoder().encode(saved.filter { $0.id != draft.id }) {
            data = encoded
            dismiss()
          }
        }
      }
  }

  func save() {
    guard draft.source.utf8.count <= 400_000, draft.name.count <= 128 else {
      message = "Máximo de 400 kB y 128 caracteres en el nombre."
      return
    }
    var list = saved.filter { $0.id != draft.id }
    list.append(draft)
    if let encoded = try? JSONEncoder().encode(list) { data = encoded; message = "Guardado" }
  }

  func preview() {
    working = true
    message = ""
    report = nil
    index = 0
    let request = ScriptInput(source:draft.source,parameters:ScriptParameters(session.flow))
    baseline = request.parameters
    Task {
      report = await Task.detached { ScriptRunner.preview(request) }.value
      working = false
    }
  }

  func apply() {
    let original = session.flow
    guard !session.running, baseline == ScriptParameters(original), let plan,
      let next = try? plan.applying(to:original), session.record() else { return }
    session.flow = next
    guard session.record(action:"Script · \(draft.name)") else {
      session.flow = original
      message = session.status
      return
    }
    dismiss()
  }
}
