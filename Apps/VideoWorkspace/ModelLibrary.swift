import SwiftUI
import DrawThingsCLILib
import UniformTypeIdentifiers

typealias CatalogModel = DrawThingsCLI.WorkspaceModel

extension Session {
  func chooseModel(_ model: CatalogModel) {
    guard !running, !model.isAdapter, installed.contains(model.checkpoint) else { return }
    if flow.model != model.file {
      guard record() else { return }
      flow.changeModel(to:model.checkpoint)
      let prefix = model.prefix.trimmingCharacters(in:.whitespacesAndNewlines)
      if !prefix.isEmpty && !flow.prompt.hasPrefix(prefix) { flow.prompt = prefix + " " + flow.prompt }
      record(action:"Modelo · " + model.name)
    }
    browsing = false
  }

  func disableModel() {
    guard !running, !flow.modelDisabled, record() else { return }
    flow.changeModel(to:.disabled)
    record(action:"Modelo desactivado")
  }

  func applyProfileI() {
    guard !running, let model = installed.first(where:{ $0.file == Checkpoint.initial.file }),
      record() else { return }
    var next = flow
    next.configureProfileI(model)
    flow = next
    record(action:"Perfil I")
  }
}

struct QuickModels: View {
  @ObservedObject var session: Session
  @Binding var shown: Bool
  let didSelect: () -> Void
  @ViewState var input:InputFilter = .all
  private let accent = Color(red:0.99,green:0.37,blue:0.3)
  private var query: String { session.search.trimmingCharacters(in:.whitespacesAndNewlines) }

  private func row(_ title:String, selected:Bool = false, download:Bool = false,
    action:@escaping () -> Void) -> some View {
    Button(action:action) {
      HStack(spacing:5) {
        Image(systemName:"checkmark").foregroundStyle(accent).opacity(selected ? 1 : 0).frame(width:14)
        Text(title).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
        if download { Image(systemName:"icloud.and.arrow.down").foregroundStyle(.secondary).font(.caption) }
        Spacer(minLength:0)
      }.font(.system(size:12.5,weight:.medium)).padding(.vertical,4).frame(minHeight:28)
        .padding(.horizontal,10).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(title).accessibilityAddTraits(selected ? .isSelected : [])
  }

  @ViewBuilder private func group(_ title:String,_ models:[CatalogModel]) -> some View {
    if !models.isEmpty {
      Text(title).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
        .padding(.leading,15).padding(.top,8).padding(.bottom,4)
      ForEach(models,id:\.file) { model in
        let local = session.components.bytes[model.file] != nil
        row(model.name,selected:model.file == session.flow.model,download:!local) {
          shown = false
          if local {
            session.chooseModel(model)
            if session.flow.model == model.file { didSelect() }
          }
          else {
            session.search = model.file
            session.libraryFilter = 0
            session.browsing = true
          }
        }.help(model.family + " · " + model.file)
      }
    }
  }

  var body: some View {
    let models = session.models.filter { !$0.isAdapter && $0.matches(query) && input.accepts($0,base:nil) }
    let installed = models.filter { session.components.bytes[$0.file] != nil }
    let other = models.filter { session.components.bytes[$0.file] == nil }
    VStack(spacing:0) {
      HStack(spacing:6) {
        Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
        TextField("Buscar",text:$session.search).textFieldStyle(.plain)
        if !session.search.isEmpty {
          Button { session.search = "" } label: { Image(systemName:"xmark.circle.fill") }
            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Borrar texto")
        }
      }.padding(.horizontal,9).frame(height:27).background(.black.opacity(0.055),in:RoundedRectangle(cornerRadius:7)).padding(9)
      Picker("Entrada",selection:$input) {
        ForEach(InputFilter.allCases.filter { $0 != .control },id:\.self) { Text($0.rawValue).tag($0) }
      }.padding(.horizontal,10).padding(.bottom,8)
      Divider()
      ScrollView {
        LazyVStack(alignment:.leading,spacing:0) {
          Button {
            shown = false
            session.libraryFilter = 0
            session.inputFilter = input
            session.browsing = true
          } label: {
            HStack { Text("Administrar"); Spacer(); Image(systemName:"chevron.right").font(.caption) }
              .padding(.horizontal,15).frame(height:31).contentShape(Rectangle())
          }.buttonStyle(.plain)
          Divider()
          if query.isEmpty || "Desactivado".localizedCaseInsensitiveContains(query) {
            row("Desactivado",selected:session.flow.modelDisabled) { shown = false; session.disableModel() }
          }
          group("Instalados",installed)
          if installed.contains(where:{ $0.file == Checkpoint.initial.file }) {
            row("Perfil I · 768 × 1408 · 56 cuadros") { shown = false; session.applyProfileI() }
          }
          group("Modelos oficiales",other.filter(\.builtin))
          group("Otros modelos",other.filter { !$0.builtin })
          if models.isEmpty && (input != .all || !query.isEmpty && !"Desactivado".localizedCaseInsensitiveContains(query)) {
            Text("No hay coincidencias").foregroundStyle(.secondary).padding()
          }
        }
      }.id(query + input.rawValue)
    }.frame(width:344,height:520).background(Color(red:0.955,green:0.96,blue:0.97))
  }
}

struct ModelLibrary: View {
  @ObservedObject var session: Session
  let selectFolder: () -> Void
  @StateObject private var operations = ModelOperations()
  @ViewState private var page = 0
  private var filter: Int { session.libraryFilter }
  @ViewState private var expanded: String?
  @ViewState private var pending: CatalogModel?
  @ViewState private var confirmImport = false
  @ViewState private var newestFirst = true
  private let accent = Color(red:0.99,green:0.37,blue:0.3)

  var body: some View {
    VStack(spacing:0) {
      HStack {
        if page == 0 {
          Button { newestFirst.toggle() } label: { Image(systemName:"text.line.first.and.arrowtriangle.forward") }
            .buttonStyle(.plain).help("Alternar orden del catálogo y alfabético")
        }
        Text(page == 0 ? "Modelos" : "Importar modelo").font(.system(size:15,weight:.semibold))
        if page == 0 { Text("\(session.installed.count) de \(session.catalog.count)").foregroundStyle(.secondary).font(.caption) }
        Spacer()
        Button { session.browsing = false } label: { Image(systemName:"xmark").font(.title3) }
          .buttonStyle(.plain).keyboardShortcut(.cancelAction).disabled(operations.busy).accessibilityLabel("Cerrar")
      }.padding(.horizontal,18).frame(height:41)
      Divider()
      Group {
        if page == 0 { catalog }
        else { importer }
      }.disabled(operations.busy)
      if !operations.message.isEmpty {
        HStack {
          if operations.busy {
            if let value = operations.progress { ProgressView(value:value).frame(width:80) }
            else { ProgressView().controlSize(.small) }
          }
          Text(operations.message).lineLimit(3).font(.caption).textSelection(.enabled)
          Spacer()
          if !operations.busy, operations.unresolved?.directory == session.flow.models {
            Button("Consultar índice y verificar") { operations.refreshReferences() }
              .controlSize(.small).help("Descarga el índice SHA-256 de models.drawthings.ai sin enviar nombres de archivos")
          }
          if operations.cancellable { Button("Cancelar") { operations.cancel() } }
        }.padding(.horizontal,16).padding(.vertical,5)
      }
      HStack {
        Text("Carpeta Externa de Modelos").font(.subheadline.bold())
        Spacer()
        Button(action:selectFolder) {
          HStack {
            Text(session.flow.models.lastPathComponent).lineLimit(1).truncationMode(.middle)
            Image(systemName:"chevron.down").font(.caption)
          }.padding(8).foregroundStyle(.white).background(Color(white:0.17),in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain).help(session.flow.models.path)
        Button { session.reload(session.flow.models) } label: {
          Image(systemName:"arrow.clockwise")
        }.buttonStyle(.plain).help("Volver a leer la carpeta")
      }.padding(.horizontal,16).padding(.top,7).disabled(operations.busy)
      HStack(spacing:0) {
        ForEach(0..<2) { index in
          Button {
            page = index
            operations.unresolved = nil
            operations.message = ""
          } label: {
            VStack(spacing:3) {
              Image(systemName:index == 0 ? "list.bullet" : "square.and.arrow.down").font(.system(size:15))
              Text(index == 0 ? "Modelos" : "Importar modelo").font(.system(size:10,weight:.semibold))
            }.foregroundStyle(page == index ? accent : .primary)
              .frame(width:126,height:44).background(page == index ? Color.black.opacity(0.05) : .clear,in:Capsule())
          }.buttonStyle(.plain)
        }
      }.disabled(operations.busy).padding(3).background(.thinMaterial,in:Capsule())
        .overlay(Capsule().stroke(.black.opacity(0.1))).padding(.vertical,10)
    }.frame(width:488,height:548)
      .background(Color(red:0.955,green:0.96,blue:0.97))
      .interactiveDismissDisabled(operations.busy)
      .onChange(of:session.flow.models) { _ in
        operations.unresolved = nil
        operations.message = ""
      }
      .onDisappear { session.libraryFilter = 0; session.inputFilter = .all }
      .alert("Descargar componentes",isPresented:Binding(get:{ pending != nil },set:{ if !$0 { pending = nil } }),
        presenting:pending) { model in
          Button("Cancelar",role:.cancel) {}
          Button("Descargar") { operations.download(model,session:session) }
        } message: { model in
          Text("Se descargarán los archivos ausentes de \(model.name) desde el catálogo oficial. Pueden ocupar varios GB.\n\n" +
            session.components.missing(model.components).joined(separator:"\n") + "\n\n" + session.flow.models.path)
        }
      .alert("Importar en la carpeta de modelos",isPresented:$confirmImport) {
        Button("Cancelar",role:.cancel) {}
        Button("Importar") { operations.runImport(session,inspect:false) }
      } message: { Text("Se crearán archivos locales y se actualizará el catálogo de la carpeta elegida. Los archivos de pesos existentes se conservan.\n" + session.flow.models.path) }
  }

  var catalog: some View {
    VStack(spacing:8) {
      TextField("Buscar por nombre, archivo, arquitectura o entrada",text:$session.search)
        .textFieldStyle(.roundedBorder)
      Picker("Categoría",selection:$session.libraryFilter) {
        Text("Todos").tag(0)
        Text("Locales").tag(1)
        Text("Imagen").tag(2)
        Text("Video").tag(3)
        Text("LoRA").tag(4)
        Text("Control").tag(5)
      }.labelsHidden().pickerStyle(.segmented)
      Picker("Entrada",selection:$session.inputFilter) {
        ForEach(InputFilter.allCases,id:\.self) { Text($0.rawValue).tag($0) }
      }.onChange(of:session.inputFilter) { filter in
        if filter == .control { session.libraryFilter = 5 }
        else if filter != .all { session.libraryFilter = 0 }
      }.onChange(of:session.libraryFilter) { category in
        if category == 4 || category == 5 && session.inputFilter != .control ||
          session.inputFilter == .control && category != 5 && category != 1 { session.inputFilter = .all }
      }
      if !session.missingComponents.isEmpty {
        DisclosureGroup("Archivos ausentes del flujo (\(session.missingComponents.count))") {
          ScrollView {
            Text(session.missingComponents.joined(separator:"\n")).font(.caption)
              .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
          }.frame(maxHeight:64)
        }.foregroundStyle(.secondary)
      }
      ScrollView {
        let base = session.baseVersion
        let matches = session.models.filter { model in
          guard model.matches(session.search),session.inputFilter.accepts(model,base:base) else { return false }
          switch filter {
          case 1: return session.components.bytes[model.file] != nil
          case 2: return model.kind == "image"
          case 3: return !model.isAdapter && model.kind != "image"
          case 4: return model.kind == "lora"
          case 5: return model.kind == "control"
          default: return !model.isAdapter
          }
        }
        LazyVStack(alignment:.leading,spacing:5) {
          if matches.isEmpty { Text("No hay coincidencias").foregroundStyle(.secondary).padding() }
          ForEach([true,false],id:\.self) { installed in
            let subset = matches.filter { (session.components.bytes[$0.file] != nil) == installed }
            if !subset.isEmpty {
              Label(installed ? "En la carpeta" : "Catálogo de Draw Things",systemImage:installed ? "externaldrive" : "globe")
                .font(.headline).padding(.vertical,6)
              let ordered = newestFirst ? subset : subset.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
              ForEach(ordered,id:\.file) { model in
                modelRow(model,local:installed)
              }
            }
          }
        }
      }.id("\(filter)-\(session.inputFilter.rawValue)-\(session.search)-\(newestFirst)")
    }.padding(.horizontal,16).padding(.top,12)
  }

  func modelRow(_ model: CatalogModel, local: Bool) -> some View {
    let missing = session.components.missing(model.components)
    let selected = model.file == session.flow.model
    let visible = expanded == model.file || (expanded == nil && session.search == model.file)
    return VStack(alignment:.leading,spacing:7) {
      HStack(spacing:9) {
        Button {
          expanded = visible ? "" : model.file
        } label: {
          HStack(spacing:9) {
            Image(systemName:model.symbol).foregroundStyle(.white).frame(width:36,height:36)
              .background(model.kind == "image" ? Color.teal : model.isAdapter ? .orange : .indigo,in:RoundedRectangle(cornerRadius:9))
            VStack(alignment:.leading,spacing:3) {
              Text(model.name).font(.system(size:13,weight:.medium)).lineLimit(2)
              Text(model.family + (local ? missing.isEmpty ? " · Archivos presentes" : " · Faltan \(missing.count)" : ""))
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName:visible ? "chevron.up" : "chevron.down").font(.caption)
          }.multilineTextAlignment(.leading).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Ver componentes de " + model.name)
        if local && !model.isAdapter {
          Button(selected ? "En uso" : "Usar") { session.chooseModel(model) }
            .disabled(selected).controlSize(.small)
        }
        if !missing.isEmpty && model.builtin {
          Button { pending = model } label: { Image(systemName:"icloud.and.arrow.down").font(.title3) }
            .buttonStyle(.plain).accessibilityLabel("Descargar " + model.name)
        }
      }
      if visible {
        VStack(alignment:.leading,spacing:6) {
          Text(model.modesLabel).font(.caption.bold())
          if !model.prefix.isEmpty { Text("Activación · " + model.prefix).font(.caption) }
          ForEach(model.components,id:\.self) { file in
            HStack {
              let bytes = session.components.bytes[file]
              Image(systemName:bytes == nil ? "exclamationmark.circle" : "doc")
                .foregroundStyle(bytes == nil ? Color.orange : .secondary)
              Text(file).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
              Spacer()
              if let bytes {
                Button {
                  operations.verify(file,directory:session.flow.models,size:bytes)
                } label: { Image(systemName:"checkmark.shield") }
                  .buttonStyle(.plain).accessibilityLabel("Verificar SHA-256 de " + file)
                  .help("Comparar el archivo con el SHA-256 del catálogo local")
                Button(ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)) {
                  NSWorkspace.shared.activateFileViewerSelecting([session.flow.models.appendingPathComponent(file)])
                }.buttonStyle(.link).help("Mostrar en Finder")
              } else { Text("Ausente").foregroundStyle(.secondary) }
            }.font(.caption)
          }
          if model.isAdapter && local {
            let compatible = model.file == Workflow.turboFile ? session.flow.checkpoint.kind == "ref2va" :
              session.models.first { $0.file == session.flow.model }?.version == model.version
            Button(compatible ? "Añadir a la configuración" : "Arquitectura diferente") {
              session.flow.updateAdapter(control:model.kind == "control",replacing:nil,with:model.file)
              session.browsing = false
            }.disabled(!compatible || !missing.isEmpty)
          }
        }.padding(9).background(.white,in:RoundedRectangle(cornerRadius:7))
      }
    }.padding(.vertical,3)
  }

  var importer: some View {
    VStack {
      ScrollView {
        VStack(alignment:.leading,spacing:12) {
          ImportSource(operations:operations)
          Card("Nombre del Modelo","Este nombre aparecerá en la lista de modelos.") {
            TextField("Nombre del modelo",text:$operations.plan.name).textFieldStyle(.plain).well()
          }
          Card("Palabra de activación","Se añadirá al inicio de la descripción al elegir el modelo.") {
            TextField("Palabra de activación opcional",text:$operations.plan.trigger).textFieldStyle(.plain).well()
          }
          Card("Tamaño de imagen afinado","Resolución de entrenamiento. Automático utiliza el valor detectado por el importador.") {
            Picker("Resolución",selection:$operations.plan.pixels) {
              Text("Automático").tag(0)
              ForEach([512,768,1024,1536,2048],id:\.self) { size in Text("\(size) × \(size)").tag(size) }
            }.labelsHidden().well()
          }
          Card("Componentes personalizados","Opcional. El segundo codificador de texto se admite para SDXL Base.") {
            fileField("Codificador de texto",$operations.plan.encoder)
            if operations.plan.encoder != nil { fileField("Segundo codificador de texto",$operations.plan.secondEncoder) }
            fileField("Autoencoder variacional (VAE)",$operations.plan.vae)
          }
        }.padding(12)
      }
      if !operations.report.isEmpty {
        ScrollView {
          Text(operations.report).font(.system(size:10,design:.monospaced)).textSelection(.enabled)
            .frame(maxWidth:.infinity,alignment:.leading)
        }.frame(height:100).padding(8).background(.white,in:RoundedRectangle(cornerRadius:7)).padding(.horizontal,12)
      }
      HStack {
        Button("Analizar archivo") { operations.runImport(session,inspect:true) }
          .disabled(operations.plan.source == nil)
        Spacer()
        Button("Importar modelo personalizado") { confirmImport = true }
          .buttonStyle(.borderedProminent)
          .disabled(operations.inspected != operations.plan || operations.inspectedFolder != session.flow.models)
      }.padding(.horizontal,16)
    }.onChange(of:operations.plan) { plan in
      if plan != operations.inspected { operations.inspected = nil; operations.report = "" }
      if operations.receipt?.file != plan.source { operations.receipt = nil }
    }.onChange(of:operations.plan.encoder) { value in
      if value == nil { operations.plan.secondEncoder = nil }
    }
  }
}

private func fileField(_ title: String,_ file: Binding<URL?>) -> some View {
    HStack {
      Button {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = ["safetensors","ckpt","bin","pt","pth"].compactMap { UTType(filenameExtension:$0) }
        if panel.runModal() == .OK { file.wrappedValue = panel.url }
      } label: {
        HStack {
          Text(file.wrappedValue?.lastPathComponent ?? title).lineLimit(1).truncationMode(.middle)
          Spacer()
          Image(systemName:"folder")
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
      if file.wrappedValue != nil {
        Button { file.wrappedValue = nil } label: { Image(systemName:"xmark.circle") }.buttonStyle(.plain)
      }
    }.well()
  }


struct ImportSource:View {
  @ObservedObject var operations:ModelOperations
  var adapter = false
  @ViewState private var address = ""
  @ViewState private var digest = ""
  @ViewState private var remoteOpen = false
  private func downloadFromURL() {
    do {
      let transfer = try ModelTransfer(address:address,digest:digest)
      let panel = NSSavePanel()
      panel.title = "Descargar desde \(transfer.url.host ?? "HTTPS")"
      panel.message = "Guarda los pesos originales en una carpeta de tu elección. La descarga puede ocupar varios GB."
      panel.prompt = "Descargar"
      panel.nameFieldStringValue = transfer.filename
      if let type = UTType(filenameExtension:"safetensors") { panel.allowedContentTypes = [type] }
      guard panel.runModal() == .OK, let url = panel.url else { return }
      guard !FileManager.default.fileExists(atPath:url.path) else { throw ModelTransferError.exists }
      operations.fetch(transfer,to:url)
      address = ""
      digest = ""
      remoteOpen = false
    } catch { operations.message = error.localizedDescription }
  }

  var body: some View {
    Card("Archivo descargado",adapter ? "Elige un adaptador de confianza en este Mac o descarga un archivo SafeTensors desde una dirección HTTPS." : "Elige un checkpoint local de confianza o descarga un SafeTensors. Analizar detecta la arquitectura sin convertir los pesos.") {
      fileField("Seleccionar archivo…",$operations.plan.source)
      DisclosureGroup("Descargar desde URL",isExpanded:$remoteOpen) {
        VStack(alignment:.leading,spacing:8) {
          TextField("https://…/modelo.safetensors",text:$address)
            .disableAutocorrection(true).textFieldStyle(.roundedBorder).accessibilityLabel("URL HTTPS")
          TextField("SHA-256 de referencia (opcional)",text:$digest)
            .disableAutocorrection(true).textFieldStyle(.roundedBorder).accessibilityLabel("SHA-256 de referencia")
          Text("Usa un enlace directo de confianza. Si el autor publica una huella, introdúcela para verificar el contenido. La URL no se guarda en el flujo.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
          Button("Elegir destino y descargar…") { downloadFromURL() }.disabled(address.isEmpty)
        }.padding(.vertical,8)
      }.well()
      if let receipt = operations.receipt, receipt.file == operations.plan.source {
        VStack(alignment:.leading,spacing:3) {
          Text("SHA-256 al descargar · " + ByteCountFormatter.string(fromByteCount:receipt.bytes,countStyle:.file))
          Text(receipt.digest).font(.system(size:10,design:.monospaced)).textSelection(.enabled)
        }.font(.caption).padding(.vertical,5).well()
      }
    }
  }

}
