import SwiftUI

extension Workspace {
  var inspector: some View {
    VStack(spacing: 0) {
      HStack {
        Text(section == 1 ? ["Configuración Básica","Configuración Avanzada","Todas las Configuraciones"][tab] : section == 0 ? "Proyectos" : "Flujos")
          .font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
        Spacer()
        if section == 0 {
          icon("arrow.down.right.circle","Importar proyecto…") { importProject() }
          icon("plus.square","Crear proyecto") { createLocalProject() }
        } else {
          icon("ellipsis","Opciones de configuración") { configurationOpen.toggle() }
          icon("externaldrive","Guardar versión del flujo") { session.save() }.keyboardShortcut("s")
        }
      }.padding(.leading,19).padding(.trailing,11).frame(height:40)
      Divider()
      if section == 1 {
        HStack(spacing: 0) {
          ForEach(0..<3) { i in
            Button { tab = i } label: {
              HStack(spacing: 3) {
                SettingsGlyph(tab:i)
                Text(["Básico","Avanzado","Todos"][i]).font(.system(size:12,weight:.medium)).lineLimit(1)
              }.frame(maxWidth:.infinity,minHeight:26)
                .background(tab == i ? Color.black.opacity(0.055) : .clear,in:Capsule())
            }.buttonStyle(.plain).accessibilityAddTraits(tab == i ? .isSelected : [])
          }
        }.padding(2).background(.white.opacity(0.58),in:Capsule())
          .overlay(Capsule().stroke(.black.opacity(0.1),lineWidth:0.6))
          .padding(.horizontal,18).padding(.top,10)
      }
      ScrollView {
        VStack(spacing: 10) {
          if section == 0 { localLibrary }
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
          Button("Duplicar") { duplicateProject(flow,name:flow.name + " · copia",asFlow:true) }
          Button("Nuevo") { newProject() }
        }.well()
      }
      Card("Mis flujos","Abre un proyecto para recuperar sus referencias y parámetros.") {
        if session.visibleFlows.isEmpty { Text("Sin proyectos guardados").foregroundStyle(.secondary).well() }
        ForEach(session.visibleFlows) { item in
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
    if session.currentRevision != nil || flow.media.count > 0 || !flow.prompt.isEmpty || !flow.negative.isEmpty || flow.hasReference || session.saved.contains(where: { $0.id == flow.id }) {
      guard session.record() else { return }
    }
    session.restore(item)
    resetZoom(0)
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
        let choices = flow.frameChoices
        Stepper("Cuadros    \(flow.frames)",onIncrement:{
          if let next = choices.first(where:{ $0 > flow.frames }) { session.flow.frames = next }
        },onDecrement:{
          if let previous = choices.last(where:{ $0 < flow.frames }) { session.flow.frames = previous }
        }).accessibilityValue(String(flow.frames)).well()
        if !choices.contains(flow.frames),let nearest = choices.min(by:{ abs(Double($0) - Double(flow.frames)) < abs(Double($1) - Double(flow.frames)) }) {
          Button("Cantidad incompatible · Usar \(nearest) cuadros") { session.flow.frames = nearest }
            .font(.caption).foregroundStyle(.orange)
        }
      }
    }
  }

  func adapters(_ control: Bool) -> some View {
    AdapterCard(session:session,control:control)
  }

  func optional<T>(_ binding: Binding<T?>, _ fallback: T) -> Binding<T> {
    Binding(get: { binding.wrappedValue ?? fallback },set: { binding.wrappedValue = $0 })
  }

  var basic: some View {
    Group {
      Card("Modelo","Elige el modelo para generar imágenes o video. Cada familia admite distintas referencias, resoluciones y estilos. Consulta el catálogo para ver sus variantes y los componentes instalados en este Mac.") {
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
            if !Set(session.missingComponents).isDisjoint(with:flow.effectFiles) { tab = 1; return }
            session.search = flow.model
            session.browsing = true
          }.buttonStyle(.plain).foregroundStyle(.orange).font(.caption).padding(.leading,9)
            .help(session.missingComponents.joined(separator:"\n"))
        }
        ModelRecommendations(session:session,showing:$recommend)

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
          Text((flow.fixedStrength ? 1 : flow.strength ?? 1).formatted(.percent.precision(.fractionLength(1)))).font(.caption)
          CoralSlider(value: flow.fixedStrength ? .constant(1.0) : Binding(get:{ flow.strength ?? 1 },set:{ session.flow.strength = ($0*1000).rounded()/1000 }),range: 0...1)
            .tint(coral).disabled(flow.fixedStrength || !flow.hasReference)
        }.padding(7)
      }
      ImageSizeCard(session:session)
      references
      SamplingCards(flow:$session.flow)
    }
  }

  var advanced: some View {
    Group {
      AdvancedOutput(session:session)
      EmbeddingCard(session:session,negative:$negative)
      ScheduleCard(session:session)
      adapters(true)
      TileCard(enabled:$session.flow.tiles,geometry:$session.flow.decodeGeometry,decode:true)
      TileCard(enabled:$session.flow.diffusionTiles,geometry:$session.flow.diffusionGeometry,decode:false)
      Card("Modelos locales","La generación utiliza únicamente archivos locales. Cambia la carpeta para actualizar el catálogo.") {
        Button("Elegir carpeta…") { modelsFolder() }.well()
        Text(flow.models.path).font(.caption).textSelection(.enabled)
        Button("Actualizar catálogo") { session.reload(flow.models) }.well()
      }
    }
  }
}

struct SettingsGlyph: View {
  let tab: Int
  var body: some View {
    Path { path in
      func point(_ i:Int,_ radius:Double) -> CGPoint {
        let angle = Double(i) * .pi / 4
        return CGPoint(x:8.5+radius*cos(angle),y:8.5+radius*sin(angle))
      }
      for i in 0..<8 {
        path.move(to:point(i,6))
        path.addLine(to:point(i,8))
      }
      path.move(to:point(1,6))
      for i in 2...8 { path.addLine(to:point(i,6)) }
      if tab == 2 { path.closeSubpath() }
      else {
        path.addLine(to:point(0,1.6))
        path.addEllipse(in:CGRect(x:7,y:7,width:3,height:3))
        if tab == 1 {
          path.move(to:point(2,1.6))
          path.addLine(to:point(2,7))
        }
      }
    }.stroke(style:StrokeStyle(lineWidth:1.05,lineCap:.round,lineJoin:.round)).frame(width:17,height:17)
  }
}
