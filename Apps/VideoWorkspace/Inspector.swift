import AVFoundation
import SwiftUI

extension Workspace {
  var inspector: some View {
    VStack(spacing: 0) {
      HStack(spacing:4) {
        Text(section == 1 ? ["Configuración Básica","Configuración Avanzada","Todas las Configuraciones"][tab] : section == 0 ? "Proyectos" : section == 4 ? "Scripts" : "Flujos")
          .font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
        Spacer()
        if section == 4 {
          icon("plus.square","Nuevo script") { scriptDraft = ScriptDraft() }
        } else if section == 0 {
          icon("arrow.down.right.circle","Importar proyecto…") { importProject() }
          icon("plus.square","Crear proyecto") { createLocalProject() }
        } else {
          icon("ellipsis","Opciones de configuración") { configurationOpen.toggle() }
          Button { session.save() } label: {
            Path { path in
              path.move(to:CGPoint(x:1,y:1))
              path.addLine(to:CGPoint(x:11,y:1))
              path.addLine(to:CGPoint(x:14,y:4))
              path.addLine(to:CGPoint(x:14,y:14))
              path.addLine(to:CGPoint(x:1,y:14))
              path.closeSubpath()
              path.addRect(CGRect(x:4,y:1,width:6,height:4))
              path.addRect(CGRect(x:4,y:9,width:7,height:5))
            }.stroke(style:StrokeStyle(lineWidth:1,lineJoin:.round)).frame(width:15,height:15)
              .frame(width:26,height:27).contentShape(Rectangle())
          }.buttonStyle(.plain).keyboardShortcut("s")
            .help("Guardar versión del flujo").accessibilityLabel("Guardar versión del flujo")
        }
      }.padding(.leading,19).padding(.trailing,11).frame(height:40)
      Divider()
      if section == 1 {
        HStack(spacing: 0) {
          ForEach(0..<3) { i in
            Button { tab = i } label: {
              HStack(spacing: 3) {
                SettingsGlyph(tab:i)
                Text(["Básico","Avanzado","Todos"][i]).font(.system(size:12,weight:tab == i ? .semibold : .medium)).lineLimit(1)
              }.frame(maxWidth:.infinity,minHeight:26)
                .background(tab == i ? Color.black.opacity(0.045) : .clear,in:Capsule())
            }.buttonStyle(.plain).accessibilityAddTraits(tab == i ? .isSelected : [])
          }
        }.padding(2).background(.black.opacity(0.026),in:Capsule())
          .overlay(Capsule().stroke(.black.opacity(0.1),lineWidth:0.6))
          .padding(.horizontal,18).padding(.top,9)
      }
      ScrollView {
        VStack(spacing: 10) {
          if section == 0 { localLibrary }
          if section == 4 { ScriptLibrary(session:session,draft:$scriptDraft) }
          if section == 2 {
            if !session.queue.jobs.isEmpty { GenerationQueueCard(session:session) }
            references
            if session.queue.jobs.isEmpty { GenerationQueueCard(session:session) }
            projects
          }
          if section == 1 {
            if tab != 1 { basic }
            if tab != 0 { advanced }
          }
        }.padding(.horizontal,10).padding(.bottom,20).padding(.top,9)
      }.id(section * 3 + tab)
    }.disabled(session.running)
      .sheet(item:$scriptDraft) { draft in ScriptEditor(session:session,initial:draft) }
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
    guard session.preserveChanges() else { return }
    session.restore(item)
    resetZoom(0)
  }

  func newProject() {
    var next = Workflow.emptyCanvas()
    next.assignUntitledName(excluding:Set(session.localProjects.map(\.name)))
    next.models = flow.models
    next.select(flow.checkpoint)
    switchProject(next)
  }

  var references: some View {
    Card("Referencias","Las entradas disponibles dependen de la arquitectura del modelo seleccionado.") {
      Menu {
        Picker("Entrada", selection: $session.flow.mode) {
          ForEach(flow.checkpoint.modes, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.inline)
      } label: {
        HStack {
          Text(flow.mode.rawValue).lineLimit(1).minimumScaleFactor(0.85)
          Spacer()
          Image(systemName:"chevron.down").font(.caption)
        }
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).well()
      if flow.mode != .still {
        if flow.mode == .textVideo {
          Text("Solo se usará la descripción. Se conserva el lienzo sin enviarlo al motor.").font(.caption).padding(6)
        } else {
          input("Imagen","photo",[.image],Binding(get: { flow.image },set: { session.setImage($0) })).well()
        }
        if flow.mode == .motion || flow.mode == .joint {
          input("Video de movimiento","film",[.movie],Binding(get:{ flow.video },set:{
            if session.flow.video != $0 { session.flow.motionStart = nil }
            session.flow.video = $0
          })).well()
        }
        input(flow.mode == .voice || flow.mode == .joint ? "Voz o sonido" : "Pista opcional","waveform",[.audio],Binding(get:{ flow.audio },set:{
          if session.flow.audio != $0 { session.flow.audioStart = nil }
          session.flow.audio = $0
        })).well()
        Button { showingVoice = true } label: {
          Label("Sintetizar voz con Qwen3-TTS…",systemImage:"waveform.badge.plus")
        }.disabled(session.running).well()
        Toggle(isOn:$session.flow.soundtrack) {
          HStack { Text("Usar esta pista en el MP4"); Spacer() }
        }.toggleStyle(InspectorSwitch()).disabled(flow.audio == nil).well()
        Text(flow.mode == .joint ? "Experimental. La sincronía de las tres referencias no está verificada." :
          flow.mode == .voice ? "La voz guía la generación." : "La pista opcional solo se usa para el montaje.").font(.caption).padding(6)
        if flow.audio != nil {
          Text(flow.soundtrack ? "La pista sustituirá el sonido del motor." :
            flow.checkpoint.kind == "avatar" ? "LongCat puede incluir la voz de referencia en la salida." :
            "Se conservará el sonido que produzca el motor.").font(.caption).padding(.horizontal,6)
        }
        ReferenceDetails(flow:$session.flow)
        let choices = flow.frameChoices
        Stepper("Cuadros    \(flow.frames)",onIncrement:{
          if let next = choices.first(where:{ $0 > flow.frames }) { session.flow.frames = next }
        },onDecrement:{
          if let previous = choices.last(where:{ $0 < flow.frames }) { session.flow.frames = previous }
        }).accessibilityValue(String(flow.frames)).well()
        if let fps = flow.checkpoint.fps, fps.isFinite, fps > 0, choices.contains(flow.frames) {
          HStack {
            Text("\(fps, specifier: "%g") fps")
            Spacer()
            Text("≈ \(Double(flow.frames) / fps, specifier: "%.2f") s")
          }.font(.caption).monospacedDigit().foregroundStyle(.secondary).padding(.horizontal,6)
        }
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
      Card("Modelo","Elige un modelo para generar imágenes o vídeo. Los modelos generales admiten distintos estilos. Los especializados suelen dar mejores resultados en tareas concretas, como la ilustración.") {
        Button { recommendAfterPick = false; session.search = ""; quickPicker = true } label: {
          HStack {
            Text(flow.checkpoint.name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Image(systemName: "chevron.down").font(.caption)
          }.well()
        }.buttonStyle(.plain)
        .popover(isPresented:$quickPicker,arrowEdge:.trailing) {
          QuickModels(session:session,shown:$quickPicker) {
            guard recommendAfterPick else { return }
            recommendAfterPick = false
            Task { @MainActor in
              await Task.yield()
              recommend = true
            }
          }
        }
        if !session.missingComponents.isEmpty {
          Button("Faltan archivos (\(session.missingComponents.count)) · Revisar") {
            if !Set(session.missingComponents).isDisjoint(with:flow.effectFiles) { tab = 1; return }
            session.search = flow.model
            session.browsing = true
          }.buttonStyle(.plain).foregroundStyle(.orange).font(.caption).padding(.leading,9)
            .help(session.missingComponents.joined(separator:"\n"))
        }
        if flow.modelDisabled {
          Button("Probar configuración recomendada  →") {
            recommendAfterPick = true
            session.search = ""
            quickPicker = true
          }.buttonStyle(.plain).font(.system(size:10,weight:.medium)).padding(.leading,9).offset(y:-5)
            .help("Elige un modelo para consultar sus recomendaciones")
        } else { ModelRecommendations(session:session,showing:$recommend) }

      }
      adapters(false)
      Card("Fuerza",flow.fixedStrength ? "En este flujo el motor parte de ruido. Las referencias guían la generación con la fuerza fijada al 100 %." :
        "Al generar desde una imagen, un valor alto da más libertad al modelo. Un valor bajo conserva más detalles de la imagen original. Al 100 % se ignora la referencia, igual que en Texto a Imagen.") {
        if flow.mode == .still {
          HStack(spacing:0) {
            ForEach([false,true],id:\.self) { image in
              let selected = ((flow.strength ?? 1) < 1) == image
              Button {
                if image && !flow.hasReference { importPhoto() }
                session.flow.strength = image && flow.hasReference ? 0.75 : 1
              } label: {
                Text(image ? "Imagen a Imagen" : "Texto a Imagen")
                  .font(.system(size:12,weight:.medium)).lineLimit(1)
                  .frame(maxWidth:.infinity,minHeight:22)
                  .background(selected ? Color.white : .clear,in:Capsule())
                  .contentShape(Capsule())
              }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
          }.padding(2).background(.black.opacity(0.04),in:Capsule())
        }
        VStack(alignment:.trailing,spacing:0) {
          let amount = Binding<Double>(get:{ flow.fixedStrength ? 1 : flow.strength ?? 1 },set:{
            guard !flow.fixedStrength, $0.isFinite else { return }
            session.flow.strength = min(1,max(0,($0*1000).rounded()/1000))
          })
          ParameterField(title:"Fuerza",value:amount,range:0...1,percent:true).id(flow.id)
            .font(.system(size:10)).multilineTextAlignment(.trailing).textFieldStyle(.plain)
            .frame(width:65).accessibilityLabel("Fuerza en porcentaje")
          CoralSlider(value:amount,range:0...1).accessibilityLabel("Fuerza")
        }.padding(.horizontal,9).padding(.bottom,6).disabled(flow.fixedStrength || !flow.hasReference)
      }
      ImageSizeCard(session:session)
      if !flow.modelDisabled {
        references
        SamplingCards(flow:$session.flow)
      }
    }
  }

  var advanced: some View {
    Group {
      if !flow.modelDisabled {
        if let model = session.models.first(where:{ !$0.isAdapter && $0.file == flow.model }) {
          AccelerationCards(flow:$session.flow,version:model.version,cache:model.supportsTeaCache)
        }
        let family = ModelSampling(rawValue:session.baseVersion ?? "")
        if let family { ModelSamplingCard(flow:$session.flow,family:family) }
        if family != .cascade { HighResolutionCard(session:session) }
        RefinerCard(session:session)
      }
      AdvancedOutput(session:session)
      ServiceCard(session:session)
      EmbeddingCard(session:session,negative:$negative)
      if !flow.modelDisabled {
        ScheduleCard(session:session)
        adapters(true)
        TileCard(enabled:$session.flow.tiles,geometry:$session.flow.decodeGeometry,decode:true)
        TileCard(enabled:$session.flow.diffusionTiles,geometry:$session.flow.diffusionGeometry,decode:false)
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

// Keep partial decimal input independent from the formatted slider value.
struct ParameterField: View {
  let title: String
  @Binding var value: Double
  let range: ClosedRange<Double>
  var percent = false
  @ViewState private var draft: String?
  @FocusState private var editing: Bool
  private var formatted: String {
    percent ? value.formatted(.percent.precision(.fractionLength(1))) :
      value.formatted(.number.precision(.fractionLength(0...5)))
  }
  private var parsed: Double? {
    draft.flatMap { ParameterNumber.parse($0,percent:percent,range:range) }
  }
  private func commit() {
    if let parsed { value = parsed }
    draft = nil
  }
  var body: some View {
    TextField(title,text:Binding(get:{ draft ?? formatted },set:{ draft = $0 }),
      onEditingChanged:{ active in if !active { commit() } },
      onCommit:{ commit(); editing = false })
      .focused($editing)
      .foregroundColor(draft != nil && parsed == nil ? .red : .primary)
      .onChange(of:value) { _ in draft = nil }
      .onExitCommand { draft = nil; editing = false }
  }
}

private struct ReferenceDetails: View {
  @Binding var flow: Workflow
  @ViewState private var result: (ReferenceMedia, ReferenceMedia.Report)?
  var body: some View {
    let media = ReferenceMedia(flow)
    if media.voice != nil || media.motion != nil {
      VStack(alignment:.leading,spacing:3) {
        if let (key,report) = result, key == media {
          ReferenceTiming(flow:$flow,report:report)
          if let issue = report.problem(for:flow) {
            Label(issue,systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
          }
        } else {
          Text("Comprobando referencias…")
        }
      }.font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
        .padding(.horizontal,6).task(id:media) {
          let report = await media.inspect()
          if !Task.isCancelled { result = (media,report) }
        }
    }
  }
}

struct ReferenceTiming: View {
  @Binding var flow: Workflow
  let report: ReferenceMedia.Report
  @ViewState private var preview: CGImage?
  private struct Position: Equatable {
    let url: URL?
    let seconds: Double
  }

  var body: some View {
    VStack(alignment:.leading,spacing:6) {
      if let length = report.video {
        let position = Position(url:flow.video,seconds:flow.motionStart ?? 0)
        if let preview {
          Image(decorative:preview,scale:1).resizable().scaledToFit()
            .frame(maxWidth:.infinity,maxHeight:86).clipShape(RoundedRectangle(cornerRadius:5))
        }
        timing("Movimiento",length,$flow.motionStart).task(id:position) {
          preview = nil
          guard let url = position.url, url.isFileURL, position.seconds < length else { return }
          do {
            try await Task.sleep(for:.milliseconds(160))
            let asset = AVURLAsset(url:url)
            guard let track = try await asset.loadTracks(withMediaType:.video).first else { return }
            let start = try await track.load(.timeRange).start
            let generator = AVAssetImageGenerator(asset:asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width:480,height:240)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            let time = CMTimeAdd(start,CMTime(seconds:position.seconds,preferredTimescale:60000))
            let (image,_) = try await generator.image(at:time)
            if !Task.isCancelled { preview = image }
          } catch { return }
        }
      }
      if let length = report.audio { timing("Audio",length,$flow.audioStart) }
      ForEach(report.notes(for:flow),id: \.self) { Text($0).fixedSize(horizontal:false,vertical:true) }
    }.font(.caption).foregroundStyle(.secondary)
  }

  private func timing(_ label:String,_ length:Double,_ offset:Binding<Double?>) -> some View {
    let start = offset.wrappedValue ?? 0
    let limit = max(0,length - 0.001)
    return VStack(spacing:3) {
      HStack {
        Text(label).fontWeight(.medium).foregroundStyle(.primary)
        Spacer()
        Text("Inicio \(start, specifier:"%.3f") s").monospacedDigit()
        Button { offset.wrappedValue = nil } label: { Image(systemName:"arrow.counterclockwise") }
          .buttonStyle(.plain).disabled(start == 0).help("Volver al inicio de la pista")
      }
      if limit > 0 {
        Slider(value:Binding(get:{ min(start,limit) },set:{ offset.wrappedValue = $0 }),in:0...limit)
          .controlSize(.small).accessibilityLabel("Inicio · " + label)
      }
      if let frames = report.matchingFrames(for:flow,remaining:length - start) {
        Button("Ajustar a \(frames) cuadros") { flow.frames = frames }
          .buttonStyle(.link).disabled(flow.frames == frames).frame(maxWidth:.infinity,alignment:.leading)
          .help("Usar la duración compatible más cercana al tramo restante")
      }
    }.padding(7).background(.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:7))
  }
}
