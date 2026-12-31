import SwiftUI
import DrawThingsCLILib

struct AdapterWorkspace:View {
  @ObservedObject var session:Session
  @Environment(\.dismiss) private var dismiss
  @StateObject private var ops = ModelOperations()
  @Binding var tab:Int
  @ViewState private var sorted = false
  @ViewState private var pending:CatalogModel?
  @ViewState private var confirm = false
  @ViewState private var family = ""
  @ViewState private var scale = 1.0
  @ViewState private var native:AdapterImport?
  @ViewState private var remove:String?
  @ViewState private var saved:[String] = []
  private var unavailable:Bool { busy || session.running || session.analyzing || session.service != nil }
  private let coral = Color(red:0.99,green:0.37,blue:0.30)
  private var busy:Bool { ops.busy || session.trainingWorker != nil || session.preparingDataset }

  var body:some View {
    VStack(spacing:0) {
      if tab == 2 {
        TrainingPanel(session:session)
      } else {
        HStack(spacing:10) {
          if tab == 0 {
            Button { sorted.toggle() } label: { Image(systemName:"line.3.horizontal.decrease") }
              .help("Alternar orden alfabético y del catálogo").accessibilityLabel("Ordenar")
          }
          Text(tab == 0 ? "LoRA" : "Importar modelo LoRA").font(.system(size:14,weight:.semibold))
          Spacer()
          if tab == 0 && !saved.isEmpty {
            Menu {
              ForEach(saved,id:\.self) { file in Button("Restaurar " + file) { move(file,restore:true) } }
            } label: { Image(systemName:"arrow.uturn.backward.circle") }
              .menuStyle(.borderlessButton).fixedSize().disabled(unavailable).accessibilityLabel("Restaurar LoRA")
          }
          Button { dismiss() } label: { Image(systemName:"xmark").font(.title3) }
            .accessibilityLabel("Cerrar").keyboardShortcut(.cancelAction).disabled(busy)
        }.buttonStyle(.plain).padding(.horizontal,19).frame(height:40)
        Divider()
        ScrollView {
          if tab == 0 { catalog }
          else { importer }
        }.disabled(busy)
        if !ops.message.isEmpty {
          HStack {
            if ops.busy { ProgressView().controlSize(.small) }
            Text(ops.message).font(.caption).lineLimit(3).textSelection(.enabled)
            if ops.cancellable { Button("Cancelar") { ops.cancel() } }
            if ops.unresolved != nil && !ops.busy {
              Button("Consultar índice") { ops.refreshReferences() }
                .help("Consultar el índice público de SHA-256 de Draw Things")
            }
          }.padding(.horizontal,15).padding(.vertical,4)
        }
        if tab == 1 {
          HStack {
            Spacer()
            Button { confirm = true } label: {
              Label("Importar modelo LoRA",systemImage:"arrow.down.circle").padding(.horizontal,12)
                .frame(height:31).foregroundStyle(.white).background(Color(white:0.16),in:RoundedRectangle(cornerRadius:6))
            }.buttonStyle(.plain).disabled(busy || ops.plan.source == nil || ops.plan.name.isEmpty || scale <= 0 || session.service != nil)
          }.padding(.horizontal,15).padding(.vertical,5)
        }
      }
      HStack(spacing:0) {
        ForEach(0..<3) { i in
          Button {
            tab = i
            ops.message = ""
          } label: {
            VStack(spacing:3) {
              Image(systemName:["list.bullet","square.and.arrow.down","shoe"][i]).font(.system(size:15)).rotationEffect(.degrees(i == 2 ? 23 : 0)).frame(height:17)
              Text(["Modelos LoRA","Importar","Entrenamiento"][i]).font(.system(size:9,weight:.semibold))
            }.foregroundStyle(tab == i ? coral : .primary).frame(width:85,height:41)
              .background(tab == i ? Color.black.opacity(0.065) : .clear,in:Capsule()).contentShape(Capsule())
          }.buttonStyle(.plain).accessibilityAddTraits(tab == i ? .isSelected : [])
        }
      }.padding(3).background(.thinMaterial,in:Capsule()).overlay(Capsule().stroke(.black.opacity(0.1)))
        .padding(.bottom,10).padding(.top,4).disabled(busy)
    }.frame(width:tab == 2 ? 820 : 447,height:tab == 2 ? 615 : 493)
      .background(Color(red:0.955,green:0.96,blue:0.97))
      .interactiveDismissDisabled(busy)
      .onAppear { saved = AdapterStorage.items(session.flow.models) }
      .alert("Mover a la papelera de Video Workspace",isPresented:Binding(get:{remove != nil},set:{if !$0 {remove = nil}}),presenting:remove) { file in
        Button("Cancelar",role:.cancel) {}
        Button("Mover",role:.destructive) { move(file,restore:false) }
      } message: { file in
        Text("\(file)\n\(session.flow.models.path)\nTambién dejará de estar disponible para otras apps que usen esta carpeta. No libera espacio. Puedes restaurarlo desde la barra superior.")
      }
      .alert("Copiar adaptador local",isPresented:Binding(get:{native != nil},set:{if !$0 {native = nil}}),presenting:native) { request in
        Button("Cancelar",role:.cancel) {}
        Button("Copiar") { submit(request) }
      } message: { request in Text(request.copySummary) }
      .alert("Descargar adaptador",isPresented:Binding(get:{pending != nil},set:{if !$0 { pending = nil }}),presenting:pending) { model in
        Button("Cancelar",role:.cancel) {}
        Button("Descargar") { ops.download(model,session:session) }
      } message: { model in Text(model.name + "\n" + session.components.missing(model.components).joined(separator:"\n") + "\n" + session.flow.models.path) }
      .alert("Importar modelo LoRA",isPresented:$confirm) {
        Button("Cancelar",role:.cancel) {}
        Button("Importar") { install() }
      } message: { Text("Se creará un adaptador nuevo en \(session.flow.models.path).\n\(ops.plan.name) · \(ops.plan.source?.lastPathComponent ?? "")") }
  }

  private func move(_ file:String,restore:Bool) {
    guard !unavailable else { return }
    if !restore && (session.flow.adapterWeights(control:false)[file] != nil || session.training.resume == file ||
        session.queue.jobs.contains(where:{ session.queueSource($0)?.flow.adapterWeights(control:false)[file] != nil })) {
      ops.message = "El adaptador está en uso en el flujo, el entrenamiento o la cola."
      return
    }
    let root = session.flow.models
    do {
      try AdapterStorage.move(file,in:root,restore:restore)
      saved = AdapterStorage.items(root)
      session.reload(root)
      ops.message = restore ? "Adaptador restaurado" : "Adaptador en la papelera de Video Workspace"
    } catch { ops.message = error.localizedDescription }
  }

  private func chooseNative() {
    let panel = NSOpenPanel()
    panel.message = "Selecciona un .ckpt de una carpeta con custom_lora.json."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let entry = try AdapterImport.entry(url)
      native = AdapterImport(directory:session.flow.models,source:url,family:"",name:entry.0,trigger:"",scale:1,metadata:entry.1)
    } catch { ops.message = error.localizedDescription }
  }

  private func install() {
    guard let source = ops.plan.source, !busy, !session.running, session.service == nil else { return }
    let request = AdapterImport(directory:session.flow.models,source:source,family:family,
      name:ops.plan.name.trimmingCharacters(in:.whitespacesAndNewlines),trigger:ops.plan.trigger,scale:scale)
    submit(request)
  }

  private func submit(_ request:AdapterImport) {
    guard !unavailable else { return }
    ops.busy = true
    ops.message = request.metadata == nil ? "Convirtiendo adaptador…" : "Copiando adaptador…"
    Task { @MainActor in
      defer { ops.busy = false }
      do {
        ops.message = try await request.execute(command:"--workspace-lora")
        session.reload(request.directory)
        tab = 0
      } catch { ops.message = error.localizedDescription }
    }
  }

  private var importer:some View {
    VStack(spacing:12) {
      VStack(alignment:.leading,spacing:5) {
        Button("Copiar un LoRA de otro catálogo local…") { chooseNative() }.disabled(unavailable)
        Text("Incluye el decodificador de transparencia si figura en custom_lora.json. Los archivos existentes se conservan.")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
      }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,6)
      ImportSource(operations:ops,adapter:true)
      Card("Versión del Modelo","Usa Automático para detectar la familia. Si el archivo solo contiene algunas capas, elige la arquitectura de origen.") {
        Menu {
          Button("Automático") { family = "" }
          ForEach(DrawThingsCLI.adapterChoices,id:\.code) { item in
            Button(item.title) { family = item.code }
          }
        } label: {
          Text(DrawThingsCLI.adapterChoices.first(where:{ $0.code == family })?.title ?? "Automático")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden)
          .padding(.trailing,16).well().overlay(alignment:.trailing) {
            Image(systemName:"chevron.down").font(.caption).padding(.trailing,9).allowsHitTesting(false)
          }
        Text("Stable Video Diffusion no admite conversión LoRA en este motor.").font(.caption).foregroundStyle(.secondary)
      }
      Card("Nombre","Identifica el adaptador en la lista de modelos LoRA.") {
        TextField("Ingresa un nombre de modelo…",text:$ops.plan.name).textFieldStyle(.plain).well()
      }
      Card("Palabra de activación","Texto asociado al adaptador en el catálogo local.") {
        TextField("Ingresa una palabra de activación…",text:$ops.plan.trigger).textFieldStyle(.plain).well()
      }
      Card("Factor de Escala de Red","Escala aplicada a los pesos durante la conversión. Usa 1 para conservar la escala original.") {
        TextField("Escala",value:$scale,format:.number.precision(.fractionLength(0...8))).textFieldStyle(.plain).well()
      }
      if session.service != nil { Text("Detén el servidor para importar.") }
    }.padding(10).onChange(of:ops.plan.source) { url in
      if let url { ops.plan.name = url.deletingPathExtension().lastPathComponent }
    }
  }

  private var catalog:some View {
    let all = session.models.filter { $0.kind == "lora" }
    let models = sorted ? all.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : all
    return LazyVStack(alignment:.leading,spacing:8) {
      AdapterGroup(session:session,ops:ops,pending:$pending,remove:$remove,local:true,
        models:models.filter { session.components.bytes[$0.file] != nil })
      Spacer().frame(height:0)
      AdapterGroup(session:session,ops:ops,pending:$pending,remove:$remove,local:false,
        models:models.filter { $0.builtin && session.components.bytes[$0.file] == nil })
    }.padding(15)
  }
}

private struct AdapterGroup:View {
  @ObservedObject var session:Session
  @ObservedObject var ops:ModelOperations
  @Binding var pending:CatalogModel?
  @Binding var remove:String?
  let local:Bool
  let models:[CatalogModel]
  @ViewState private var help = true
  var body:some View {
    HStack {
      Image(systemName:local ? "laptopcomputer" : "globe.americas").font(.system(size:11))
      Text(local ? "Local" : "LoRAs oficiales").font(.system(size:12.5,weight:.medium))
      Spacer()
      Button { help.toggle() } label: { Image(systemName:help ? "info.circle.fill" : "info.circle") }
        .buttonStyle(.plain).accessibilityLabel(local ? "Ayuda de Local" : "Ayuda de LoRAs oficiales")
    }
    .padding(.horizontal,4)
    if help {
      Text(local ? "Adaptadores instalados en la carpeta de modelos de este Mac." : "Adaptadores disponibles en el catálogo oficial de Draw Things.")
        .font(.system(size:10)).foregroundStyle(.secondary).padding(.horizontal,6).padding(.bottom,6)
    }
    if models.isEmpty { Text(local ? "Sin adaptadores instalados" : "Sin descargas pendientes").foregroundStyle(.secondary) }
    ForEach(Array(models.enumerated()),id:\.element.file) { index,model in
      HStack(spacing:9) {
        let colors:[Color] = [Color(red:1,green:0.36,blue:0.32),Color(red:0.59,green:0.79,blue:0.24),.orange,.cyan]
        Image(systemName:local ? "cube" : "hexagon").font(.system(size:16))
          .overlay { if !local { Image(systemName:"asterisk").font(.system(size:8)) } }.foregroundStyle(.white)
          .frame(width:37,height:37).background(colors[(index + (local ? 0 : 1)) % 4],in:RoundedRectangle(cornerRadius:9))
        let decoder = model.components.first { $0 != model.file }
        let missing = session.components.missing(model.components)
        VStack(alignment:.leading,spacing:4) {
          Text(model.name).lineLimit(1).font(.system(size:12.5,weight:.medium))
          Text(model.family).font(.system(size:10)).foregroundStyle(.secondary)
          if let decoder {
            let absent = missing.contains(decoder)
            Label(absent ? (local ? "Falta el decodificador de transparencia" : "Incluye decodificador de transparencia") :
              "Decodificador de transparencia instalado",systemImage:absent && local ? "exclamationmark.triangle" : "square.on.square")
              .font(.system(size:10)).foregroundStyle(absent && local ? Color.orange : Color.secondary)
              .fixedSize(horizontal:false,vertical:true).help(decoder)
          }
        }.help(model.file)
        Spacer(minLength:0)
        if local {
          if !missing.isEmpty && model.builtin {
            Button { pending = model } label: { Image(systemName:"icloud.and.arrow.down") }
              .buttonStyle(.plain).disabled(session.service != nil || session.running)
              .help("Descargar archivos que faltan").accessibilityLabel("Completar " + model.name)
          }
          Menu {
            Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([session.flow.models.appendingPathComponent(model.file)]) }
            if let decoder, let bytes = session.components.bytes[decoder] {
              Button("Mostrar decodificador en Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([session.flow.models.appendingPathComponent(decoder)])
              }
              Button("Verificar SHA-256 del decodificador") {
                ops.verify(decoder,directory:session.flow.models,size:bytes)
              }
            }
            if !model.prefix.isEmpty {
              Button("Copiar palabra de activación") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(model.prefix,forType:.string) }
            }
            if let size = session.components.bytes[model.file] {
              Button("Verificar SHA-256") { ops.verify(model.file,directory:session.flow.models,size:size) }
            }
          } label: { Image(systemName:"ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Opciones de " + model.name)
          Button { remove = model.file } label: { Image(systemName:"trash").font(.system(size:15,weight:.light)) }
            .buttonStyle(.plain).accessibilityLabel("Mover a la papelera " + model.name)
            .disabled(session.running || session.analyzing || session.service != nil)
        } else {
          Button { pending = model } label: { Image(systemName:"icloud.and.arrow.down").font(.system(size:14,weight:.light)) }
            .buttonStyle(.plain).accessibilityLabel("Descargar " + model.name).disabled(session.service != nil)
        }
      }
    }
  }
}
