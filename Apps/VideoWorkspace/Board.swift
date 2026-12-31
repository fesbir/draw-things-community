import SwiftUI
import AVKit
import UniformTypeIdentifiers

struct BoardGrid: View {
  var body: some View {
    Canvas { context, size in
      context.fill(Path(CGRect(origin: .zero,size: size)),with:.color(Color(white: 0.952)))
      var squares = Path()
      for y in stride(from: CGFloat.zero,to: size.height,by: 24) {
        for x in stride(from: CGFloat(Int(y/24)%2)*24,to: size.width,by: 48) {
          squares.addRect(CGRect(x: x,y: y,width: 24,height: 24))
        }
      }
      context.fill(squares,with:.color(Color(red: 0.854,green: 0.863,blue: 0.876)))
    }
  }
}

struct LayerPreview: View {
  let layer: Workflow.Layer
  @ViewState private var image: NSImage?
  var body: some View {
    Group {
      if let image {
        GeometryReader { box in
          Image(nsImage:image).resizable().scaledToFit()
            .frame(width:box.size.width,height:box.size.height)
            .scaleEffect(layer.scale ?? 1)
            .rotationEffect(.degrees(layer.angle ?? 0))
            .offset(x:(layer.x ?? 0)*box.size.width,y:(layer.y ?? 0)*box.size.height)
            .opacity(layer.opacity)
        }
      }
      else { Text("Referencia no disponible") }
    }.task(id: layer.url) { image = NSImage(contentsOf: layer.url) }
  }
}

extension Workspace {
  func importPhoto() {
    if let url = choose("Imagen",[.image]) { session.setImage(url) }
  }
  var projectBar: some View {
    HStack(spacing: 5) {
      Menu {
        Button("Proyectos") { section = 0; showLeft = true }
        ForEach(availableProjects) { item in Button(item.name) { openProject(item) } }
      } label: { Text(flow.name).font(.system(size: 14,weight:.semibold)).lineLimit(1) }
        .menuStyle(.borderlessButton).frame(minWidth:42,maxWidth:135)
      Divider()
      icon("doc","Nuevo proyecto") { newProject() }
      icon("folder","Abrir imagen") { importPhoto() }
      importMenu
      icon("square.and.arrow.up","Exportar composición PNG") { exportPhoto() }.disabled(!canExport)
      saveMenu.disabled(!canExport)
      icon("externaldrive","Guardar flujo") { session.save() }
      Divider()
      icon("sidebar.left","Mostrar u ocultar configuraciones") { showLeft.toggle() }
    }.disabled(session.running).frame(height:40).padding(.horizontal,10)
      .background(.regularMaterial,in:RoundedRectangle(cornerRadius:13))
      .overlay(RoundedRectangle(cornerRadius:13).stroke(.black.opacity(0.12)))
      .shadow(color:.black.opacity(0.1),radius:6,y:3)
  }

  func region(_ size: CGSize) -> some View {
    let frame = CanvasLocation.frame(flow,viewport:size,fit:fit,zoom:session.zoom*magnify,offset:offset)
    let width = frame.width, height = frame.height
    return ZStack {
      BoardGrid()
      if session.showingResult, let still = session.resultImage {
        Image(nsImage: still).resizable().scaledToFit()
      } else if session.showingResult, let player = session.player {
        VideoPlayer(player:player)
      } else if flow.hasReference {
        if let image = session.image { Image(nsImage:image).resizable().scaledToFit() }
        else if flow.image != nil { Button("Volver a localizar imagen") { if let url = flow.image { relink(url) } }.disabled(session.running) }
        ForEach((flow.layers ?? []).filter(\.visible)) { layer in LayerPreview(layer:layer) }
      } else if !drawing && !flow.hasPaint {
        Button { importPhoto() } label: {
          Label(flow.image == nil ? "Arrastra o pega una imagen" : "Volver a localizar imagen",systemImage:"paperclip")
            .lineLimit(1).minimumScaleFactor(0.7).padding(8).background(.regularMaterial,in:RoundedRectangle(cornerRadius:7))
            .overlay(RoundedRectangle(cornerRadius:7).stroke(.secondary,style: StrokeStyle(lineWidth:0.8,dash:[5,4])))
        }.buttonStyle(.plain).disabled(session.running)
      }
      if !session.showingResult {
        strokeOverlay(CGSize(width:width,height:height))
      }
    }.frame(width:width,height:height)
      .overlay(alignment:.topLeading) {
        Label("Área de generación",systemImage:"viewfinder").font(.system(size:10,weight:.medium)).lineLimit(1)
          .padding(3).foregroundStyle(.white).background(Color(white:0.16),in:RoundedRectangle(cornerRadius:3)).padding(4).allowsHitTesting(false)
      }.clipShape(RoundedRectangle(cornerRadius:7))
      .overlay(RoundedRectangle(cornerRadius:7).stroke(.black.opacity(0.34),lineWidth:0.7))
      .offset(x:offset.width + drag.width,y:offset.height + drag.height)
      .position(x:size.width/2,y:size.height/2)
  }

  func resetZoom(_ mode: Int, _ zoom: Double = 1) {
    fit = mode
    offset = .zero
    session.zoom = zoom
  }
  var zoomBar: some View {
    HStack {
      HStack(spacing:3) {
        Button { resetZoom(0) } label: {
          Label("Auto",systemImage:"sparkle").font(.caption.bold()).padding(5).background(.white,in:Capsule())
        }
        icon("minus.magnifyingglass","Reducir") { session.zoom = max(0.1,session.zoom/1.25) }
        icon("plus.magnifyingglass","Ampliar") { session.zoom = min(6,session.zoom*1.25) }
      }.buttonStyle(.plain).padding(.horizontal,4).background(.regularMaterial,in:Capsule())
      Spacer()
      Menu {
        Button("Ajustar al ancho") { resetZoom(1) }
        Button("Rellenar") { resetZoom(2) }
        Button("Ajustar al área") { resetZoom(0) }
        Divider()
        ForEach([-10,-5,-3,-1,1,3,5,10],id:\.self) { tick in
          let delta = Double(tick)/60
          let next = session.zoom + delta
          Button((tick > 0 ? "+" : "") + delta.formatted(.percent.precision(.fractionLength(0...2)))) {
            session.zoom = min(6,max(0.1,next))
          }.disabled(next < 0.1 || next > 6)
        }
        Divider()
        ForEach([50,100,200,300,400],id:\.self) { n in
          if abs(session.zoom-Double(n)/100) > 0.0001 {
            Button("\(n)%") { resetZoom(0,Double(n)/100) }
          }
        }
        Divider()
        Button("Copiar ubicación del lienzo") { copyLocation() }
        Button("Pegar ubicación del lienzo") { pasteLocation() }
      } label: {
        Label(session.zoom.formatted(.percent.precision(.fractionLength(0...2))),systemImage:"magnifyingglass")
      }.menuStyle(.borderlessButton).fixedSize().padding(.horizontal,10).frame(height:26)
        .tint(.white).foregroundStyle(.white).background(Color(white:0.15),in:Capsule())
    }
  }

  var promptPanel: some View {
    VStack(spacing:0) {
      HStack(spacing:4) {
        icon("eraser","Limpiar referencias del lienzo") { session.setImage(nil) }.disabled(!flow.hasReference)
        icon("paperclip","Abrir imagen") { importPhoto() }
        icon("doc.on.clipboard","Pegar imagen") { pastePhoto() }
        Picker("Herramientas",selection:$tools) {
          Text("Texto").tag(false)
          Text("Lienzo").tag(true)
        }.pickerStyle(.segmented).labelsHidden().frame(maxWidth:190)
        Spacer(minLength:0)
        icon(compact ? "chevron.up" : "chevron.down","Contraer o ampliar") { compact.toggle() }
      }.padding(.horizontal,12).frame(height:43).disabled(session.running)
      if !compact {
        Divider()
        if tools {
          brushStrip
        } else {
          HStack(spacing:4) {
            Menu(negative ? "Negativa" : "Positiva") {
              Button("Descripción positiva") { negative = false }
              Button("Descripción negativa") { negative = true }
              Button("Importar texto…") {
                if let url = choose("Guion",[.plainText]) {
                  do {
                    let text = try String(contentsOf:url,encoding:.utf8)
                    if negative { session.flow.negative = text } else { session.flow.prompt = text }
                  } catch { session.status = error.localizedDescription }
                }
              }
            }.menuStyle(.borderlessButton).fixedSize().font(.caption)
            TextEditor(text:negative ? $session.flow.negative : $session.flow.prompt)
              .id(negative).scrollContentBackground(.hidden).frame(height:45)
              .accessibilityLabel(negative ? "Descripción negativa" : "Descripción positiva")
              .overlay(alignment:.topLeading) {
                if (negative ? flow.negative : flow.prompt).isEmpty {
                  Text(negative ? "Qué evitar…" : "Describe la escena…").foregroundStyle(.tertiary).padding(.leading,5).allowsHitTesting(false)
                }
              }
          }.padding(.horizontal,12).padding(.vertical,6).disabled(session.running)
        }
      }
      HStack {
        Text(session.status).font(.caption).lineLimit(2).help(session.status)
        Spacer()
        if session.output != nil {
          Button(session.showingResult ? "Referencia" : "Resultado") { session.showingResult.toggle() }
        }
        if session.running {
          Button("Cancelar",role:.destructive) { session.stop() }.disabled(session.status == "Montando audio")
        } else {
          Button { session.showingResult = false; session.start() } label: {
            Label(flow.mode == .still ? "Generar imagen" : "Generar video",systemImage:"sparkles")
          }.buttonStyle(.borderedProminent).tint(coral).disabled(session.analyzing || !flow.ready || !session.installed.contains(flow.checkpoint) || !session.missingComponents.isEmpty)
        }
      }.padding(.horizontal,14).frame(height:40)
    }.padding(.bottom,3).background(.white,in:RoundedRectangle(cornerRadius:24))
      .shadow(color:.black.opacity(0.13),radius:10,y:4)
  }

  var canvas: some View {
    VStack(spacing:0) {
      projectBar.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,15).padding(.top,15)
      GeometryReader { area in
        region(area.size)
          .onAppear { viewport = area.size }
          .onChange(of:area.size) { viewport = $0 }
      }.contentShape(Rectangle())
        .simultaneousGesture(DragGesture().updating($drag) { value,state,_ in if !drawing { state = value.translation } }
          .onEnded { value in guard !drawing else { return }; offset.width += value.translation.width; offset.height += value.translation.height })
        .simultaneousGesture(MagnificationGesture().updating($magnify) { value,state,_ in state = value }
          .onEnded { session.zoom = min(6,max(0.1,session.zoom*$0)) })
        .dropDestination(for:URL.self) { urls,_ in
          guard !session.running, let url = urls.first, url.isFileURL, NSImage(contentsOf:url) != nil else { return false }
          session.setImage(url)
          return true
        }.clipped()
      VStack(spacing:14) {
        zoomBar
        promptPanel
      }.frame(maxWidth:640).padding(.horizontal,34).padding(.bottom,15)
    }
    .modifier(PhotoSelection(presented:$pickingPhoto) { importData($0,as:photoDestination) })
    .task(id:flow.maskImage) {
      maskPreview = nil
      if let url = flow.maskImage {
        do { maskPreview = try rasterMask(url) }
        catch { session.status = "No se pudo abrir la máscara" }
      }
    }
    .onChange(of: session.flow.id) { _ in draft = nil; brush = .move }
    .onChange(of: session.flow.mode) { _ in draft = nil; brush = .move }
    .onChange(of: session.flow.image) { url in
      session.image = url.flatMap { NSImage(contentsOf: $0) }
    }
    .onChange(of: session.output) { url in
      session.player?.pause()
      session.resultImage = url.flatMap { $0.pathExtension == "png" ? NSImage(contentsOf: $0) : nil }
      session.player = url.flatMap { $0.pathExtension == "mp4" ? AVPlayer(url: $0) : nil }
      session.showingResult = url != nil
    }
    .onChange(of: session.showingResult) { show in if !show { session.player?.pause() } }
  }

}
