import SwiftUI

extension Workspace {
  var inspector: some View {
    VStack(spacing: 0) {
      HStack {
        Text(section == 1 ? ["Configuración Básica","Configuración Avanzada","Todas las Configuraciones"][tab] : section == 0 ? "Proyectos" : "Flujos")
          .font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
        Spacer()
        Menu {
          Button("Duplicar") { session.flow.id = UUID(); session.flow.name += " · copia"; session.save() }
          Button("Guardar como…") { session.flow.id = UUID(); section = 0 }
          Divider()
          Button("Copiar configuración") { copied = flow }
          Button("Pegar configuración") {
            guard var next = copied else { return }
            next.id = flow.id
            next.name = flow.name
            next.prompt = flow.prompt
            next.negative = flow.negative
            next.image = flow.image
            next.video = flow.video
            next.audio = flow.audio
            next.layers = flow.layers
            next.strokes = flow.strokes
            next.maskImage = flow.maskImage
            switchProject(next)
          }.disabled(copied == nil)
          Button("Restablecer ajustes del modelo") { session.flow.select(flow.checkpoint) }
          Divider()
          Button("Carpeta de modelos…") { modelsFolder() }
        } label: { Image(systemName:"ellipsis") }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Opciones de configuración")
        icon("externaldrive","Guardar versión del flujo") { session.save() }.keyboardShortcut("s")
      }.padding(.horizontal,15).frame(height: 40)
      Divider()
      if section == 1 {
        HStack(spacing: 0) {
          ForEach(0..<3) { i in
            Button { tab = i } label: {
              HStack(spacing: 3) {
                Image(systemName: ["gearshape","gearshape.2","sun.max"][i])
                Text(["Básico","Avanzado","Todos"][i]).font(.system(size:12,weight:.medium)).lineLimit(1)
              }.frame(maxWidth:.infinity,minHeight:26)
                .background(tab == i ? Color.white.opacity(0.85) : .clear,in:Capsule())
            }.buttonStyle(.plain).accessibilityAddTraits(tab == i ? .isSelected : [])
          }
        }.padding(2).background(.black.opacity(0.04),in:Capsule())
          .overlay(Capsule().stroke(.black.opacity(0.1),lineWidth:0.6))
          .padding(.horizontal,16).padding(.vertical,9)
      }
      ScrollView {
        VStack(spacing: 10) {
          if section == 0 { projects }
          if section == 2 { references; projects }
          if section == 1 {
            if tab != 1 { basic }
            if tab != 0 { advanced }
          }
        }.padding(.horizontal,10).padding(.bottom,20).padding(.top,section == 1 ? 1 : 10)
      }.id(section * 3 + tab)
    }.disabled(session.running)
  }

  var projects: some View {
    Group {
      Card("Proyecto actual","Guarda los ajustes y las rutas a tus referencias en este Mac. Los cambios se guardan como versiones.") {
        TextField("Nombre",text: $session.flow.name).textFieldStyle(.plain).well()
        HStack {
          Button("Guardar") { session.save() }
          Button("Duplicar") { session.flow.id = UUID(); session.flow.name += " · copia"; session.save() }
          Button("Nuevo") { newProject() }
        }.well()
      }
      if section == 0 && !session.recentProjects.isEmpty {
        Card("Recientes","Abre la última edición de cada proyecto. Los flujos guardados se conservan por separado.") {
          LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
            ForEach(session.recentProjects) { entry in
              Button { session.open(entry) } label: {
                VStack(alignment:.leading,spacing:4) {
                  RevisionThumbnail(entry:entry).frame(height:90)
                  Text(entry.flow.name).lineLimit(1).font(.headline)
                  Text(entry.date.formatted(date:.abbreviated,time:.shortened)).font(.caption2)
                    .foregroundStyle(.secondary)
                }.padding(5).background(.white,in:RoundedRectangle(cornerRadius:8))
              }.buttonStyle(.plain)
            }
          }
        }
      }
      Card("Mis flujos","Abre un proyecto para recuperar sus referencias y parámetros.") {
        if session.saved.isEmpty { Text("Sin proyectos guardados").foregroundStyle(.secondary).well() }
        ForEach(session.saved) { item in
          Button { switchProject(item) } label: {
            VStack(alignment: .leading) {
              Text(item.name).bold()
              Text(item.mode.rawValue + " · \(item.width) × \(item.height)").font(.caption)
            }.well()
          }.buttonStyle(.plain)
        }
      }
    }
  }

  func switchProject(_ item: Workflow) {
    if session.running { return }
    if !flow.prompt.isEmpty || flow.hasReference || session.saved.contains(where: { $0.id == flow.id }) {
      guard session.record() else { return }
    }
    session.restore(item)
    offset = .zero
    session.zoom = 1
  }

  func newProject() {
    var next = Workflow()
    next.models = flow.models
    next.select(flow.checkpoint)
    switchProject(next)
  }

  var references: some View {
    Card("Referencias","Las entradas disponibles dependen de la arquitectura del modelo seleccionado.") {
      Picker("Entrada", selection: $session.flow.mode) {
        ForEach(flow.checkpoint.modes, id: \.self) { Text($0.rawValue).tag($0) }
      }.labelsHidden().well()
      if flow.mode != .still {
        input("Imagen","photo",[.image],Binding(get: { flow.image },set: { session.setImage($0) })).well()
        if flow.mode == .motion || flow.mode == .joint {
          input("Video de movimiento","film",[.movie],$session.flow.video).well()
        }
        input(flow.mode == .voice || flow.mode == .joint ? "Voz o sonido" : "Pista opcional","waveform",[.audio],$session.flow.audio).well()
        Toggle("Incluir pista en el MP4",isOn: $session.flow.soundtrack).disabled(flow.audio == nil).well()
        Text(flow.mode == .joint ? "Experimental. La sincronía de las tres referencias no está verificada." :
          flow.mode == .voice ? "La voz guía la generación." : "El audio solo se añade al exportar.").font(.caption).padding(6)
        Stepper("Cuadros    \(flow.frames)",value: $session.flow.frames,in: 2...257).well()
      }
    }
  }

  func adapters(_ control: Bool) -> some View {
    let items = control ? flow.controls ?? [:] : flow.adapters ?? [:]
    let options = session.availableFiles.filter { file in
      if let match = session.models.first(where:{ $0.file == file && $0.isAdapter }) {
        return match.kind == (control ? "control" : "lora") && items[file] == nil
      }
      let key = file.lowercased()
      return (control ? key.contains("control") : key.contains("lora")) && items[file] == nil
    }
    func update(_ file: String, _ weight: Double?) {
      var changed = items
      changed[file] = weight
      if control { session.flow.controls = changed } else { session.flow.adapters = changed }
    }
    return Card(control ? "Control" : "LoRA",control ?
      "Añade redes de control locales para orientar la estructura de la imagen. El motor verifica la compatibilidad." :
      "Un adaptador modifica el estilo o el comportamiento del modelo base. Ajusta el peso de cada archivo local según su entrenamiento.") {
      Menu {
        if !control && flow.checkpoint.kind == "ref2va" {
          Button(flow.turbo ? "Desactivar Turbo" : "Turbo · 8 pasos") { session.flow.turbo.toggle() }
        }
        ForEach(options,id:\.self) { file in Button(file) { update(file,1) } }
        Button("Administrar…") {
          session.search = ""
          session.libraryFilter = control ? 5 : 4
          session.browsing = true
        }
        Button("Elegir carpeta de modelos…") { modelsFolder() }
      } label: {
        Text(!control && flow.turbo ? "Turbo · 8 pasos" : items.isEmpty ? "Desactivado" : "Añadir…")
      }.menuStyle(.borderlessButton).well()
      if !control && flow.turbo {
        HStack {
          Text("Peso")
          Slider(value: optional($session.flow.turboWeight,0.0625),in: 0...1,step: 0.0125)
          TextField("",value: optional($session.flow.turboWeight,0.0625),format:.number).frame(width: 60)
        }.well()
      }
      ForEach(items.keys.sorted(),id:\.self) { file in
        VStack {
          HStack {
            Text(file).lineLimit(1).truncationMode(.middle).help(file)
            icon("minus.circle","Quitar") { update(file,nil) }
          }
          HStack {
            Slider(value: Binding(get: { items[file] ?? 1 },set: { update(file,$0) }),in: -2...2,step: 0.05)
            Text((items[file] ?? 1).formatted())
          }
        }.well()
      }
    }
  }

  func optional<T>(_ binding: Binding<T?>, _ fallback: T) -> Binding<T> {
    Binding(get: { binding.wrappedValue ?? fallback },set: { binding.wrappedValue = $0 })
  }

  var basic: some View {
    Group {
      Card("Modelo","Elige un modelo para generar imágenes o video. El catálogo muestra las variantes y los archivos instalados en la carpeta de modelos.") {
        Button { session.search = ""; quickPicker = true } label: {
          HStack {
            Text(session.installed.contains(flow.checkpoint) ? flow.checkpoint.name : "Desactivado").lineLimit(1).truncationMode(.middle)
            Spacer()
            Image(systemName: "chevron.down").font(.caption)
          }.well()
        }.buttonStyle(.plain)
        .popover(isPresented:$quickPicker,arrowEdge:.trailing) {
          QuickModels(session:session,shown:$quickPicker)
        }
        if !session.missingComponents.isEmpty {
          Button("Faltan archivos (\(session.missingComponents.count)) · Revisar") {
            session.search = flow.model
            session.browsing = true
          }.buttonStyle(.plain).foregroundStyle(.orange).font(.caption).padding(.leading,9)
            .help(session.missingComponents.joined(separator:"\n"))
        }
        Button(flow.checkpoint.kind == "ref2va" ? "Perfil I · 768 × 1408 · 56 cuadros  →" : "Restablecer ajustes del modelo  →") {
          session.flow.select(flow.checkpoint)
          if flow.checkpoint.kind == "ref2va" {
            session.flow.width = 768
            session.flow.height = 1408
            session.flow.seed = 1503
            session.flow.guidance = 1
          }
        }.buttonStyle(.plain).font(.caption).padding(.leading,9).padding(.bottom,5)
      }
      adapters(false)
      Card("Fuerza",flow.fixedStrength ? "En este flujo el motor parte de ruido. Las referencias guían la generación con la fuerza fijada al 100 %." :
        "Un valor bajo conserva más detalles de la imagen original. Al 100 % se parte de ruido.") {
        if flow.mode == .still {
          Picker("Fuerza",selection: Binding(get: { (flow.strength ?? 1) < 1 },set: { enabled in
            if enabled && !flow.hasReference { importPhoto() }
            session.flow.strength = enabled && flow.hasReference ? 0.75 : 1
          })) { Text("Texto a Imagen").tag(false); Text("Imagen a Imagen").tag(true) }.labelsHidden().pickerStyle(.segmented)
        }
        VStack(alignment:.trailing) {
          Text((flow.fixedStrength ? 1 : flow.strength ?? 1).formatted(.percent)).font(.caption)
          Slider(value: flow.fixedStrength ? .constant(1.0) : optional($session.flow.strength,1),in: 0...1,step: 0.01)
            .tint(coral).disabled(flow.fixedStrength || !flow.hasReference)
        }.padding(7)
      }
      sizeCard
      references
      Card("Muestreo","La semilla fija el ruido inicial. Más pasos aumentan el tiempo de generación.") {
        HStack {
          Text("Semilla")
          TextField("Semilla",value: $session.flow.seed,format:.number.grouping(.never))
          icon("dice","Semilla aleatoria") { session.flow.seed = .random(in: 0...2147483647) }
        }.well()
        Stepper("Pasos   \(flow.steps)",value: $session.flow.steps,in: 1...100).well()
        Picker("Muestreador",selection:$session.flow.sampler) {
          Text("Según el modelo").tag(nil as Int?)
          ForEach(Workflow.samplers.indices,id:\.self) { Text(Workflow.samplers[$0]).tag(Optional($0)) }
        }.well()
        if flow.checkpoint.kind != "avatar" {
          Toggle("Guía manual",isOn: Binding(get: { flow.guidance != nil },set: { session.flow.guidance = $0 ? 1 : nil })).well()
          if flow.guidance != nil {
            Stepper("Guía   \((flow.guidance ?? 1).formatted())",value: optional($session.flow.guidance,1),in: 0...30,step: 0.1).well()
          }
        }
      }
    }
  }

  var advanced: some View {
    Group {
      adapters(true)
      Card("Decodificación por mosaicos","Divide la decodificación en regiones para reducir la memoria necesaria. El efecto depende del modelo.") {
        Picker("Mosaicos",selection:$session.flow.tiles) {
          Text("Modelo").tag(nil as Bool?)
          Text("Sí").tag(Optional(true))
          Text("No").tag(Optional(false))
        }.pickerStyle(.segmented).labelsHidden().well()
      }
      Card("Modelos locales","La generación utiliza únicamente archivos locales. Cambia la carpeta para actualizar el catálogo.") {
        Button("Elegir carpeta…") { modelsFolder() }.well()
        Text(flow.models.path).font(.caption).textSelection(.enabled)
        Button("Actualizar catálogo") { session.reload(flow.models) }.well()
      }
    }
  }

  func dimension(_ title: String, _ binding: Binding<Int>) -> some View {
    VStack {
      Stepper("\(title)   \(binding.wrappedValue)",value: binding,in: 128...2048,step: 64)
      Slider(value: Binding(get: { Double(binding.wrappedValue) },set: { binding.wrappedValue = Int($0) }),in: 128...2048,step: 64)
    }.padding(7)
  }
  var sizeCard: some View {
    Card("Tamaño de Imagen","Elige una proporción o ajusta cada lado en múltiplos de 64 píxeles.") {
      Menu("\(flow.width) × \(flow.height)") {
        ForEach([384,768,512,1024],id:\.self) { w in
          let h = w == 384 ? 704 : w == 768 ? 1408 : w
          Button("\(w) × \(h)") { session.flow.width = w; session.flow.height = h }
        }
        Button("Intercambiar ancho y alto") {
          let w = flow.width
          session.flow.width = flow.height
          session.flow.height = w
        }
      }.menuStyle(.borderlessButton).well()
      LazyVGrid(columns:Array(repeating: GridItem(.flexible()),count: 5)) {
        ForEach(["2:3","3:4","4:5","1:1","5:4","4:3","3:2","2:1","16:9","9:16"],id:\.self) { label in
          let pair = label.split(separator:":").compactMap { Int($0) }
          let factor = max(1,max(flow.width,flow.height)/64/max(pair[0],pair[1]))
          Button(label) {
            session.flow.width = max(128,64*factor*pair[0])
            session.flow.height = max(128,64*factor*pair[1])
          }.font(.caption)
        }
      }
      dimension("Ancho",$session.flow.width)
      dimension("Alto",$session.flow.height)
    }
  }
}
