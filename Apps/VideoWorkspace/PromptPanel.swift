import SwiftUI
import UniformTypeIdentifiers

extension Workspace {
  private func modeButton(_ canvas:Bool) -> some View {
    let title = canvas ? "Herramientas de lienzo" : "Editor de prompts"
    return Button { tools = canvas; compact = false } label: {
      HStack(spacing:3) {
        Image(systemName:canvas ? "paintpalette.fill" : "text.bubble")
        if tools == canvas && viewport.width >= 362 { Text(title).lineLimit(1).minimumScaleFactor(0.78) }
      }.font(.system(size:10,weight:.semibold)).padding(.horizontal,viewport.width >= 395 ? 5 : 4).frame(height:21)
        .background(tools == canvas ? Color.white : .clear,in:Capsule())
    }.buttonStyle(.plain).help(title).accessibilityLabel(title).accessibilityAddTraits(tools == canvas ? .isSelected : [])
  }

  private func clampedHeight(_ height:CGFloat) -> CGFloat {
    min(maximumEditorHeight,max(negative ? 96 : 52,height))
  }

  private var editorHeader: some View {
    HStack(spacing:4) {
      if tools {
        icon("eraser","Goma de borrar") { toggleBrush(brush.sketchPlane && brushOptions ? .eraseSketch : .erase) }
          .padding(.leading,viewport.width >= 395 ? 5 : 0)
          .foregroundStyle(brushOptions && (brush == .erase || brush == .eraseSketch) ? coral : .primary)
          .contextMenu {
            Button("Limpiar referencias del lienzo") { session.setImage(nil) }.disabled(!flow.hasReference)
          }
        Button { toggleBrush(brush.sketchPlane && brushOptions ? .sketch : .paint) } label: {
          Path { path in
            path.addRoundedRect(in:CGRect(x:1,y:1,width:13,height:9),cornerSize:CGSize(width:1.5,height:1.5))
            path.move(to:CGPoint(x:1,y:7))
            path.addLine(to:CGPoint(x:14,y:7))
            path.move(to:CGPoint(x:10,y:1))
            path.addLine(to:CGPoint(x:10,y:4.5))
            path.move(to:CGPoint(x:6.5,y:10))
            path.addLine(to:CGPoint(x:6,y:14))
            path.addArc(center:CGPoint(x:7.5,y:14),radius:1.5,startAngle:.degrees(180),endAngle:.zero,clockwise:true)
            path.addLine(to:CGPoint(x:8.5,y:10))
          }.stroke(style:StrokeStyle(lineWidth:1,lineCap:.round)).frame(width:15,height:16)
            .frame(width:26,height:27).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.horizontal,viewport.width >= 395 ? 6 : 0).help("Herramientas de dibujo").accessibilityLabel("Herramientas de dibujo")
          .foregroundStyle(brushOptions && brush != .erase && brush != .eraseSketch ? coral : Color(red:0.33,green:0.36,blue:0.41))
        icon("wand.and.stars","Seleccionar por color") {
          if selectingColor { endSelection() }
          else {
            finishRegion()
            brushOptions = false
            session.showingResult = false
            compact = false
            selectingColor = true
            selectedFlow = flow
          }
        }.disabled(!flow.hasReference).foregroundStyle(selectingColor ? coral : .primary)
          .contextMenu {
            Button("Mostrar capas") { right = 1; panels.open(.tools) }
          }
      } else {
        Button { negative.toggle(); compact = false } label: {
          HStack(spacing:5) {
            Image(systemName:"text.badge.minus").frame(width:30,height:24)
              .overlay(Capsule().stroke(.black.opacity(0.13)))
            ViewThatFits(in:.horizontal) {
              Text(negative ? "Ocultar negativo" : flow.negative.isEmpty ? "Agregar prompt negativo" : "Mostrar negativo").fixedSize()
              Text(negative ? "Ocultar" : "Negativo").fixedSize()
            }.font(.system(size:11)).lineLimit(1).foregroundStyle(.secondary)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(negative ? "Ocultar descripción negativa" : "Mostrar descripción negativa")
      }
      if !tools {
        let encoders = PromptEncoder.supported(session.baseVersion)
        if !encoders.isEmpty {
          EncoderButton(flow:$session.flow,encoders:encoders).id(flow.model)
        }
      }
      Spacer(minLength:0)
      HStack(spacing:1) { modeButton(false); modeButton(true) }
        .padding(2).background(.black.opacity(0.045),in:Capsule()).layoutPriority(1)
      icon(compact ? "eye.slash" : "eye","Contraer o ampliar") { compact.toggle() }
        .overlay(Circle().stroke(.black.opacity(0.13)).allowsHitTesting(false))
    }.padding(.horizontal,12).padding(.top,tools ? 2 : 6).frame(height:tools ? 46 : 43)
      .overlay(alignment:.top) {
        if !compact && !tools {
          Capsule().fill(.black.opacity(0.14)).frame(width:28,height:4)
            .padding(.horizontal,22).padding(.vertical,5).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:2,coordinateSpace:.global).updating($resizing) { value,delta,_ in
              delta = -value.translation.height
            }.onEnded { value in editorHeight = clampedHeight(clampedHeight(editorHeight)-value.translation.height) })
            .onTapGesture(count:2) { editorHeight = 106 }
            .help("Arrastra para cambiar la altura. Doble clic para restablecer.")
        }
      }
  }

  private func loadPrompt(_ minus:Bool) {
    guard let url = choose("Importar descripción",[.plainText]) else { return }
    do {
      let value = try String(contentsOf:url,encoding:.utf8)
      if minus { session.flow.negative = value; negative = true } else { session.flow.prompt = value }
    } catch { session.status = error.localizedDescription }
  }

  private var textActions: some View {
    GeometryReader { area in
      let count = area.size.width >= 228 ? 5 : area.size.width >= 183 ? 4 : 3
      let width = min(40,max(22,(area.size.width-8-CGFloat(count-1)*5)/CGFloat(count)))
      HStack(spacing:5) {
        promptAction(width,"scroll","Estilos de prompt") { styles = true }
          .popover(isPresented:$styles,arrowEdge:.top) { StyleLibrary(texts:$session.flow.texts,shown:$styles) }
        promptAction(width,"square.dashed.inset.filled","Insertar inversión textual") { promptEmbeddings = true }
          .disabled(session.analyzing)
          .sheet(isPresented:$promptEmbeddings) { EmbeddingPanel(session:session,negative:$negative) }
        Menu {
          Button("Abrir imagen…") { importPhoto() }
          Button("Pegar imagen") { pastePhoto() }
          Divider()
          Button("Importar descripción positiva…") { loadPrompt(false) }
          Button("Importar descripción negativa…") { loadPrompt(true) }
          Divider()
          Button("Intercambiar descripciones") {
            session.flow.texts = PromptPair(positive:flow.negative,negative:flow.prompt)
            negative = true
          }.disabled(flow.texts.empty)
          Button("Guardar descripciones en historial") { session.record(action:"Descripciones") }
          Button("Vaciar texto negativo") { session.flow.negative = "" }.disabled(flow.negative.isEmpty)
          Button("Vaciar ambos textos") { session.flow.texts = PromptPair(positive:"",negative:"") }.disabled(flow.texts.empty)
        } label: { Label("Opciones de texto",systemImage:"text.badge.plus").labelStyle(.iconOnly) }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width:width,height:30)
          .overlay(Capsule().stroke(.black.opacity(0.14)).allowsHitTesting(false))
          .accessibilityLabel("Opciones de texto")
        if count >= 4 { promptAction(width,"paperclip","Abrir imagen") { importPhoto() } }
        if count == 5 { promptAction(width,"doc.on.clipboard","Pegar imagen") { pastePhoto() } }
      }.padding(1)
    }.frame(height:34)
      .overlay(alignment:.trailing) { Divider().frame(height:36).allowsHitTesting(false) }
  }

  private func promptAction(_ width:CGFloat,_ symbol:String,_ label:String,_ action:@escaping ()->Void) -> some View {
    Button(action:action) {
      Image(systemName:symbol).font(.system(size:14)).frame(width:width,height:30)
        .contentShape(Capsule()).overlay(Capsule().stroke(.black.opacity(0.14)))
    }.buttonStyle(.plain).help(label).accessibilityLabel(label)
  }

  func requestGeneration() {
    guard session.canStart, !session.transferring else { return }
    if (flow.repetitions ?? 1) > 1 { batchConfirmation = true }
    else { session.start() }
  }

  private var generateControls: some View {
    let count = flow.repetitions ?? 1
    let label = flow.mode == .still ? "Generar imagen" : "Generar video"
    return HStack(spacing:0) {
      Button(action:requestGeneration) {
        Image(systemName:"sparkles").font(.system(size:16)).frame(width:35,height:30).contentShape(Rectangle())
      }.buttonStyle(.plain).disabled(!session.canStart).accessibilityLabel(label).help(session.referenceReport(flow).issue ?? label)
      Divider().frame(height:30)
      Stepper(value:Binding(get:{ count },set:{ session.flow.repetitions = $0 == 1 ? nil : $0 }),in:1...32) {
        Text("\(count)").monospacedDigit().frame(width:18)
      }.controlSize(.small).environment(\.layoutDirection,.rightToLeft).padding(.horizontal,8).fixedSize()
        .disabled(flow.modelDisabled).accessibilityLabel("Cantidad de tomas").help("Tomas en serie · \(flow.sequence.label)")
    }.foregroundStyle(session.canStart ? Color.white : .secondary)
      .background(session.canStart ? coral : Color.black.opacity(0.075),in:Capsule())
      .contextMenu {
        Button("Añadir a la cola") { session.enqueue() }.disabled(!session.canStart || !session.queueError.isEmpty)
        Button("Ver cola de generación") { section = 2; panels.open(.inspector) }
      }
      .alert("Confirmar lote",isPresented:$batchConfirmation) {
        Button("Cancelar",role:.cancel) {}
        Button("Generar \(count) tomas") { session.start() }
      } message: {
        Text("Se generarán \(count) \(flow.mode == .still ? "imágenes" : "videos") en serie. Cada toma se guardará por separado.\n\n\(flow.sequence.label)\n\(flow.plannedSeeds.map(String.init).joined(separator:", "))")
      }
  }

  private var actionRow: some View {
    HStack(spacing:5) {
      if session.running {
        ProgressView().controlSize(.small)
        if session.batchTotal > 1 { Text("\(session.batchIndex)/\(session.batchTotal)").monospacedDigit() }
      } else if !tools && !compact { textActions }
      if session.running || tools || compact {
        Text(session.status == "Listo" && tools ? "" : session.status).font(.caption).lineLimit(2).help(session.status).minimumScaleFactor(0.8)
      }
      if tools || compact || session.running { Spacer(minLength:0) }
      if session.running {
        if session.processingQueue {
          let label = session.pauseAfterTake ? "Continuar después de esta toma" : "Pausar después de esta toma"
          icon(session.pauseAfterTake ? "play.fill" : "pause.fill",label) { session.pauseAfterTake.toggle() }
        }
        Button("Cancelar",role:.destructive) { session.stop() }.disabled(session.status == "Montando audio")
      } else {
        if session.output != nil {
          Button { session.showingResult.toggle() } label: {
            Image(systemName:session.showingResult ? "photo" : "sparkles.rectangle.stack")
          }.buttonStyle(.plain).help(session.showingResult ? "Referencia" : "Resultado")
        }
        if let server = session.service {
          Button {
            section = 1
            tab = 1
            panels.open(.inspector)
          } label: {
            Label(server.transport.rawValue + (server.ready ? " · " + String(server.port) : "…"),systemImage:"network")
          }.buttonStyle(.plain).help("Abrir configuración del servidor local")
          icon("stop.circle","Detener servidor local") { session.stopService() }.disabled(server.stopping)
        } else {
          SeedButton(flow:$session.flow)
          generateControls
        }
      }
    }.padding(.horizontal,12).frame(height:compact ? 49 : 44).padding(.bottom,5)
  }

  var promptPanel: some View {
    VStack(spacing:0) {
      editorHeader.disabled(session.running)
      if compact { Divider() }
      if !compact {
        if tools {
          Divider()
          if brushOptions { brushStrip }
          if selectingColor { selectionStrip }
          HistorySlider(session:session).disabled(session.running)
        } else {
          PromptEditor(session:session,negative:$negative,height:clampedHeight(clampedHeight(editorHeight)+resizing),
            history:$session.textHistory).id(flow.id).disabled(session.running)
        }
      }
      if !session.running && !tools && !compact && session.status != "Listo" {
        Text(session.status == "Listo" && tools ? "" : session.status).font(.caption).lineLimit(2).help(session.status).padding(.horizontal,12)
      }
      actionRow
    }.background(.white,in:RoundedRectangle(cornerRadius:24))
      .overlay(RoundedRectangle(cornerRadius:24).stroke(.black.opacity(0.055)).allowsHitTesting(false))
      .compositingGroup().shadow(color:.black.opacity(0.13),radius:10,y:4)
  }
}
