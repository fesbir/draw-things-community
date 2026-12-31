import SwiftUI

struct AdvancedOutput: View {
  @ObservedObject var session: Session
  @ObservedObject var transfers: ModelOperations
  @ViewState private var choosing = false
  @ViewState private var query = ""
  @ViewState private var pending: CatalogModel?

  init(session: Session) {
    self.session = session
    transfers = session.effectDownloads
  }

  private var flow: Workflow { session.flow }
  private var upscaler: CatalogModel? {
    session.effects.first { $0.kind == "upscaler" && $0.file == flow.upscaler }
  }
  private var factor: Int {
    flow.upscaler == nil ? 1 : flow.upscaleFactor ?? Int(upscaler?.version ?? "") ?? 1
  }
  private func missing(_ model: CatalogModel) -> Bool {
    !session.components.missing(model.components).isEmpty
  }
  private func select(_ model: CatalogModel) {
    choosing = false
    if missing(model) {
      if model.builtin { pending = model }
      else { transfers.message = "Instala el archivo local " + model.file }
      return
    }
    if model.kind == "face" { session.flow.restoreFace = true }
    else { session.flow.upscaler = model.file; session.flow.upscaleFactor = nil }
  }

  private var picker: some View {
    VStack(spacing:8) {
      TextField("Buscar",text:$query).textFieldStyle(.roundedBorder)
      ScrollView {
        VStack(alignment:.leading,spacing:4) {
          Button("Desactivado") {
            session.flow.upscaler = nil
            session.flow.upscaleFactor = nil
            choosing = false
          }.well()
          ForEach([true,false],id:\.self) { builtin in
            let matches = session.effects.filter {
              $0.kind == "upscaler" && $0.builtin == builtin &&
                (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.file.localizedCaseInsensitiveContains(query))
            }
            if !matches.isEmpty {
              Text(builtin ? "Escaladores oficiales" : "Escaladores locales")
                .font(.caption.bold()).foregroundStyle(.secondary).padding(.vertical,4)
              ForEach(matches,id:\.file) { model in
                Button { select(model) } label: {
                  HStack {
                    Text(model.name)
                    Spacer()
                    if missing(model) { Image(systemName:model.builtin ? "icloud.and.arrow.down" : "exclamationmark.triangle") }
                    else if model.file == flow.upscaler { Image(systemName:"checkmark") }
                  }.well().contentShape(Rectangle())
                }.help(model.file)
              }
            }
          }
        }.buttonStyle(.plain)
      }
    }.padding(12).frame(width:296,height:336).preferredColorScheme(.light)
  }

  private var upscaleCard: some View {
    Card("Amplificador","Aumenta la resolución después de generar. Cada modelo reconstruye los detalles de forma diferente y necesita memoria adicional.") {
      Button { query = ""; choosing = true } label: {
        HStack {
          Text(upscaler?.name ?? flow.upscaler ?? "Desactivado").lineLimit(1)
          Spacer()
          Image(systemName:"chevron.down").font(.caption)
        }.well().contentShape(Rectangle())
      }.buttonStyle(.plain).disabled(transfers.busy)
        .popover(isPresented:$choosing,arrowEdge:.trailing) { picker }
      if let upscaler {
        Picker("Escala",selection:$session.flow.upscaleFactor) {
          Text("Nativa").tag(nil as Int?)
          Text("2×").tag(Optional(2))
          Text("4×").tag(Optional(4))
        }.pickerStyle(.segmented)
        if missing(upscaler) { Button("Revisar archivos del amplificador") { select(upscaler) }.well() }
      }
      HStack {
        Text("Tamaño de Salida Final")
        Spacer()
        Text("\(flow.width * factor)×\(flow.height * factor)").monospacedDigit()
      }.font(.caption).padding(.horizontal,8).padding(.bottom,5)
    }
  }

  private var maskCard: some View {
    Card("Conservar original después de reparación","En imágenes fijas, vuelve a colocar los píxeles originales fuera de la máscara. Ajusta el borde para suavizar la transición.") {
      Toggle("Habilitar",isOn:Binding(get:{ flow.preserve ?? true },set:{ session.flow.preserve = $0 }))
        .toggleStyle(InspectorSwitch()).well()
      if flow.mode == .still && !flow.modelDisabled {
        Stepper("Desenfoque   \(Int(flow.maskBlur ?? 0)) px",value:Binding(
          get:{ flow.maskBlur ?? 0 },set:{ session.flow.maskBlur = $0 }),in:0...64).well()
        Stepper("Expansión   \(flow.maskOutset ?? 0) px",value:Binding(
          get:{ flow.maskOutset ?? 0 },set:{ session.flow.maskOutset = $0 }),in:-64...64).well()
      }
    }.disabled(flow.mode != .still)
  }

  private var restoreCard: some View {
    Card("Restauración facial","RestoreFormer reconstruye detalles del rostro. ParseNet identifica las regiones faciales. El resultado puede cambiar la apariencia.") {
      Menu {
        Button("Desactivado") { session.flow.restoreFace = nil }
        ForEach(session.effects.filter { $0.kind == "face" },id:\.file) { model in
          Button { select(model) } label: {
            if missing(model) { Label(model.name,systemImage:"icloud.and.arrow.down") }
            else { Text(model.name) }
          }
        }
      } label: { Text(flow.restoreFace == true ? "RestoreFormer" : "Desactivado") }
        .menuStyle(.borderlessButton).well().disabled(transfers.busy)
      if flow.restoreFace == true, !session.components.missing(Workflow.restorationFiles).isEmpty {
        Text("Faltan archivos. Selecciona RestoreFormer para revisarlos.").font(.caption)
      }
      if !transfers.message.isEmpty { Text(transfers.message).font(.caption).textSelection(.enabled) }
      if transfers.busy {
        if let value = transfers.progress { ProgressView(value:value) }
        if transfers.cancellable { Button("Cancelar descarga") { transfers.cancel() } }
      }
    }
  }

  var body: some View {
    Group {
      upscaleCard
      maskCard
      restoreCard
        .alert("Descargar componentes",isPresented:Binding(get:{ pending != nil },set:{ if !$0 { pending = nil } }),
          presenting:pending) { model in
            Button("Cancelar",role:.cancel) {}
            Button("Descargar") { transfers.download(model,session:session) }
          } message: { model in
            Text(([model.name] + session.components.missing(model.components) +
              [session.flow.models.path,"Selecciona el modelo después de descargarlo."]).joined(separator:"\n"))
          }
      Card("Guardar medios generados en","Copia cada PNG o MP4 final a una carpeta adicional de este Mac. La toma y sus mediciones se conservan en la carpeta de trabajo.") {
        Menu {
          Button("Desactivado") { session.destination = nil }
          Button("Seleccionar una carpeta…") {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            if panel.runModal() == .OK, let url = panel.url { session.destination = url }
          }
        } label: { Text(session.destination?.lastPathComponent ?? "Desactivado") }
          .menuStyle(.borderlessButton).well()
        if let url = session.destination {
          Button("Mostrar en Finder") { NSWorkspace.shared.open(url) }.help(url.path)
        }
      }
    }
  }
}

struct TileCard: View {
  @Binding var enabled: Bool?
  @Binding var geometry: Workflow.TileGeometry?
  let decode: Bool
  private var size: Workflow.TileGeometry { geometry ?? (decode ? .decoding : .diffusion) }

  private func field(_ title:String, _ key:WritableKeyPath<Workflow.TileGeometry,Int>, range:ClosedRange<Int>) -> some View {
    Stepper("\(title)   \(size[keyPath:key]) px",value:Binding(get:{ size[keyPath:key] },set:{ value in
      var next = size
      next[keyPath:key] = value
      next.overlap = min(next.overlap,min(next.width,next.height)/192*64)
      geometry = next
    }),in:range,step:64).well()
  }
  var body: some View {
    Card(decode ? "Decodificación por mosaicos" : "Difusión por mosaicos",
      decode ? "Decodifica por regiones para reducir el uso de memoria. El solapamiento suaviza las uniones." :
      "Divide el muestreo en regiones. Puede cambiar la composición y el tiempo por paso. Depende de la arquitectura.") {
      Picker("Mosaicos",selection:Binding(get:{ enabled },set:{ choice in
        if choice == true && geometry == nil { geometry = size }
        enabled = choice
      })) {
        Text("Modelo").tag(nil as Bool?)
        Text("Sí").tag(Optional(true))
        Text("No").tag(Optional(false))
      }.pickerStyle(.segmented).labelsHidden().well()
      if enabled == true {
        field("Ancho",\.width,range:256...2048)
        field("Alto",\.height,range:256...2048)
        field("Solapamiento",\.overlap,range:0...(min(size.width,size.height)/192*64))
        Button("Restablecer") { geometry = decode ? .decoding : .diffusion }
      }
    }
  }
}

struct HighResolutionCard:View {
  @ObservedObject var session:Session
  private var flow:Workflow { session.flow }
  private var enabled:Bool { flow.extras?.hiresFix == true }
  private var amount:Binding<Double> {
    Binding(get:{ flow.extras?.hiresFixStrength ?? 0.7 },set:{ session.flow.extras?.hiresFixStrength = $0 })
  }

  private func dimension(_ size:ImageSize, horizontal:Bool) -> some View {
    let current = horizontal ? size.width : size.height
    let limit = horizontal ? flow.width : flow.height
    return Stepper((horizontal ? "Ancho   " : "Alto   ") + String(current) + " px",
      value:Binding(get:{ current },set:{ value in
        session.flow.setFirstPass(horizontal ? ImageSize(value,size.height) : ImageSize(size.width,value))
      }),in:64...max(64,limit-64),step:64).well()
  }

  var body:some View {
    Card("Corrección de alta resolución","La primera pasada establece la composición a menor tamaño. La segunda añade detalle al tamaño de salida. Una fuerza alta puede cambiar la composición.") {
      Toggle(isOn:Binding(get:{ enabled },set:{ session.flow.setHighResolution($0) })) {
        Text("Dos pasadas")
      }.toggleStyle(InspectorSwitch()).well()
      if enabled {
        if let size = flow.firstPass, flow.firstPassFits(size) {
          HStack {
            Text("Primera pasada").font(.caption)
            Spacer()
            if flow.width % 192 == 0 && flow.height % 192 == 0 {
              Button("1,5×") { session.flow.setFirstPass(flow.suggestedPass(scale:1.5)) }
            }
            if flow.width % 128 == 0 && flow.height % 128 == 0 {
              Button("2×") { session.flow.setFirstPass(flow.suggestedPass()) }
            }
          }.controlSize(.small)
          dimension(size,horizontal:true)
          dimension(size,horizontal:false)
          Text("Salida   " + flow.imageSize.label + " px").font(.caption).foregroundStyle(.secondary)
          HStack {
            Text("Fuerza de la segunda pasada").font(.caption)
            Spacer()
            ParameterField(title:"Fuerza de la segunda pasada",value:amount,range:0...1,percent:true)
              .frame(width:54).textFieldStyle(.plain).multilineTextAlignment(.trailing).font(.caption)
          }
          CoralSlider(value:amount,range:0...1).accessibilityLabel("Fuerza de la segunda pasada")
          if let scale = flow.passScale,
            let file = session.models.first(where:{ $0.file == flow.model })?.latentUpscalers[scale] {
            if session.components.bytes[file] != nil {
              Text("Escalador latente " + scale + "× instalado").font(.caption)
            } else {
              Button("Revisar escalador latente " + scale + "×") { session.reviewRefiner(flow.model) }.help(file)
            }
          }
        } else {
          Button("Ajustar al tamaño de salida") { session.flow.setHighResolution(true) }
        }
        if let warning = flow.passWarning { Text(warning).font(.caption).foregroundStyle(.orange) }
      }
    }
  }
}
