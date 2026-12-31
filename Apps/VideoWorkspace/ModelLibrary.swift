import SwiftUI
import DrawThingsCLILib
import UniformTypeIdentifiers

typealias CatalogModel = DrawThingsCLI.WorkspaceModel

extension Session {
  func chooseModel(_ model: CatalogModel) {
    guard !running, !model.isAdapter, installed.contains(model.checkpoint) else { return }
    if flow.model != model.file { flow.select(model.checkpoint) }
    let prefix = model.prefix.trimmingCharacters(in:.whitespacesAndNewlines)
    if !prefix.isEmpty && !flow.prompt.hasPrefix(prefix) { flow.prompt = prefix + " " + flow.prompt }
    browsing = false
  }
}

struct QuickModels: View {
  @ObservedObject var session: Session
  @Binding var shown: Bool

  var body: some View {
    VStack(spacing:8) {
      TextField("Buscar",text:$session.search).textFieldStyle(.roundedBorder)
      Button {
        shown = false
        session.browsing = true
      } label: {
        HStack { Label("Administrar",systemImage:"slider.horizontal.3"); Spacer(); Image(systemName:"chevron.right") }
          .contentShape(Rectangle())
      }.buttonStyle(.plain).padding(6)
      Divider()
      ScrollView {
        LazyVStack(alignment:.leading,spacing:4) {
          ForEach([true,false],id:\.self) { local in
            let entries = session.models.filter { !$0.isAdapter && $0.matches(session.search)
              && (session.components.bytes[$0.file] != nil) == local }
            if !entries.isEmpty {
              Text(local ? "Instalados" : "Catálogo").font(.caption.bold()).foregroundStyle(.secondary)
              ForEach(entries,id:\.file) { model in
                Button {
                  shown = false
                  if local { session.chooseModel(model) }
                  else { session.search = model.file; session.browsing = true }
                } label: {
                  HStack {
                    Text(model.name).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer()
                    if !local { Image(systemName:"icloud.and.arrow.down") }
                    else if model.file == session.flow.model { Image(systemName:"checkmark") }
                  }.padding(.vertical,5).contentShape(Rectangle())
                }.buttonStyle(.plain)
              }
            }
          }
        }
      }
    }.padding(12).frame(width:320,height:380)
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
        Button { session.reload(session.flow.models,restoring:true) } label: {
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
      .onDisappear { session.libraryFilter = 0 }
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
      if !session.missingComponents.isEmpty {
        DisclosureGroup("Archivos ausentes del flujo (\(session.missingComponents.count))") {
          ScrollView {
            Text(session.missingComponents.joined(separator:"\n")).font(.caption)
              .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
          }.frame(maxHeight:64)
        }.foregroundStyle(.secondary)
      }
      ScrollView {
        let matches = session.models.filter { model in
          guard model.matches(session.search) else { return false }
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
      }.id("\(filter)-\(session.search)-\(newestFirst)")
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
            let compatible = session.models.first { $0.file == session.flow.model }?.version == model.version
            Button(compatible ? "Añadir a la configuración" : "Arquitectura diferente") {
              if model.kind == "lora" { session.flow.adapters = (session.flow.adapters ?? [:]).merging([model.file:1]) { old,_ in old } }
              else { session.flow.controls = (session.flow.controls ?? [:]).merging([model.file:1]) { old,_ in old } }
              session.browsing = false
            }.disabled(!compatible || !missing.isEmpty)
          }
        }.padding(9).background(.white,in:RoundedRectangle(cornerRadius:7))
      }
    }.padding(.vertical,3)
  }

  func fileField(_ title: String,_ file: Binding<URL?>) -> some View {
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

  var importer: some View {
    VStack {
      ScrollView {
        VStack(alignment:.leading,spacing:12) {
          Card("Archivo descargado","Elige un checkpoint o archivo SafeTensors local de confianza. El análisis detecta su arquitectura sin convertir los pesos.") {
            fileField("Seleccionar archivo…",$operations.plan.source)
          }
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
    }.onChange(of:operations.plan.encoder) { value in
      if value == nil { operations.plan.secondEncoder = nil }
    }
  }
}
