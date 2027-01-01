import SwiftUI
import AVKit
import UniformTypeIdentifiers

// Keep playback in a concrete AppKit view when the first movie replaces the canvas.
private struct CanvasMovie: NSViewRepresentable {
  let player: AVPlayer

  func makeNSView(context: Context) -> AVPlayerView {
    let view = AVPlayerView()
    view.controlsStyle = .floating
    view.videoGravity = .resizeAspect
    view.player = player
    return view
  }

  func updateNSView(_ view: AVPlayerView, context: Context) {
    guard view.player !== player else { return }
    view.player?.pause()
    view.player = player
  }

  static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
    view.player?.pause()
    view.player = nil
  }
}

struct GenerationBounds:PreferenceKey {
  static var defaultValue:Anchor<CGRect>? { nil }
  static func reduce(value:inout Anchor<CGRect>?,nextValue:()->Anchor<CGRect>?) {
    value = nextValue() ?? value
  }
}

struct CanvasPinch {
  var scale:Double = 1
  var anchor = CGPoint(x:0.5,y:0.5)
}

private extension View {
  @ViewBuilder func zoomGesture(_ state:GestureState<CanvasPinch>,
    commit:@escaping (CanvasPinch)->Void) -> some View {
    if #available(macOS 14, *) {
      simultaneousGesture(MagnifyGesture().updating(state) { value,live,_ in
        live = CanvasPinch(scale:value.magnification,
          anchor:CGPoint(x:value.startAnchor.x,y:value.startAnchor.y))
      }.onEnded { value in
        commit(CanvasPinch(scale:value.magnification,
          anchor:CGPoint(x:value.startAnchor.x,y:value.startAnchor.y)))
      })
    } else {
      simultaneousGesture(MagnificationGesture().updating(state) { value,live,_ in
        live.scale = value
      }.onEnded { commit(CanvasPinch(scale:$0)) })
    }
  }
}

struct BoardGrid: View {
  let frame:CGRect
  let pixelWidth:Int
  var body: some View {
    Canvas { context, size in
      let grid = CanvasGrid(frame:frame,pixelWidth:pixelWidth)
      let bounds = CGRect(origin:.zero,size:size)
      let step = grid.cell
      context.fill(Path(bounds),with:.color(Color(red:0.949,green:0.953,blue:0.961)))
      var squares = Path()
      for (row,y) in stride(from:grid.start.y,to:size.height,by:step).enumerated() {
        let first = grid.start.x + (row.isMultiple(of:2) ? 0 : step)
        for x in stride(from:first,to:size.width,by:2*step) {
          squares.addRect(CGRect(x:x,y:y,width:step,height:step))
        }
      }
      context.fill(squares,with:.color(Color(red:0.859,green:0.867,blue:0.875)),style:FillStyle(antialiased:false))
      var outside = Path(bounds)
      outside.addRoundedRect(in:frame,cornerSize:CGSize(width:7,height:7))
      context.fill(outside,with:.color(.black.opacity(0.084)),style:FillStyle(eoFill:true))
    }.overlay(alignment:.top) {
      LinearGradient(colors:[Color(white:0.88).opacity(0.96),Color(white:0.88).opacity(0.7),.clear],
        startPoint:.top,endPoint:.bottom).frame(height:48)
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct LayerPreview: View {
  let layer: Workflow.Layer
  var selected = false
  @ViewState private var image: NSImage?
  var body: some View {
    Group {
      if let image {
        GeometryReader { box in
          let extent = layer.displaySize(in:box.size,source:image.size)
          Image(nsImage:image).resizable()
            .frame(width:extent.width,height:extent.height)
            .overlay {
              if selected {
                Rectangle().stroke(.white,lineWidth:2)
                Rectangle().stroke(Color.accentColor,style:StrokeStyle(lineWidth:1,dash:[5,3]))
              }
            }
            .scaleEffect(layer.scale ?? 1)
            .rotationEffect(.degrees(layer.angle ?? 0))
            .offset(x:(layer.x ?? 0)*box.size.width,y:(layer.y ?? 0)*box.size.height)
            .opacity(layer.opacity)
            .position(x:box.size.width/2,y:box.size.height/2)
        }
      }
      else {
        ViewThatFits(in:.horizontal) {
          Text("Referencia no disponible").fixedSize()
          Image(systemName:"photo.badge.exclamationmark").help("Referencia no disponible")
        }
      }
    }.task(id: layer.url) { image = NSImage(contentsOf: layer.url) }
  }
}

extension Workspace {
  func importPhoto() {
    if let url = choose("Imagen",[.image]) { session.setImage(url) }
  }
  var projectBar: some View {
    HStack(spacing: 2) {
      Menu { titleActions } label: {
        Text(flow.name).font(.system(size:14,weight:.medium)).lineLimit(1).truncationMode(.middle)
      }.menuStyle(.borderlessButton).frame(minWidth:42,maxWidth:145).padding(.leading,4).help(flow.name)
      Divider().padding(.trailing,4)
      icon("doc","Nuevo proyecto") { newProject() }
      Button { importPhoto() } label: {
        Path { p in
          p.addRect(CGRect(x:1,y:1,width:9,height:12))
          p.move(to:CGPoint(x:11,y:4))
          p.addLine(to:CGPoint(x:15,y:4))
          p.addLine(to:CGPoint(x:15,y:15))
          p.addLine(to:CGPoint(x:6,y:15))
          p.move(to:CGPoint(x:5,y:12))
          p.addLine(to:CGPoint(x:11,y:7))
          p.addLine(to:CGPoint(x:7,y:7))
          p.move(to:CGPoint(x:11,y:7))
          p.addLine(to:CGPoint(x:11,y:11))
        }.stroke(style:StrokeStyle(lineWidth:1,lineCap:.round,lineJoin:.round))
          .frame(width:16,height:16).frame(width:26,height:27).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel("Abrir imagen").help("Abrir imagen")
      importMenu.frame(width:16).padding(.trailing,5)
      ShareComposition {
        if session.showingResult, session.player != nil, let url = session.output { return url }
        do {
          guard let image = NSImage(data:try exportBytes(false)) else { throw CocoaError(.fileReadCorruptFile) }
          return image
        } catch { session.status = error.localizedDescription; return nil }
      }.frame(width:26,height:27).disabled(!canExport && !(session.showingResult && session.player != nil))
      Button { exportPhoto() } label: {
        Image(systemName:"folder").font(.system(size:14))
          .overlay { Image(systemName:"arrow.down").font(.system(size:7,weight:.bold)).offset(y:1) }
          .frame(width:26,height:27).contentShape(Rectangle())
      }.buttonStyle(.plain).help("Exportar composición PNG").accessibilityLabel("Exportar composición PNG")
        .disabled(!canExport)
      saveMenu.frame(width:16).padding(.trailing,4).disabled(!canExport)
      Divider()
      icon(panels.showsInspector ? "arrow.left.to.line" : "arrow.right.to.line","Mostrar u ocultar configuraciones") { panels.toggle(.inspector) }
    }.disabled(session.running).frame(height:40).padding(.horizontal,10)
      .background(Color(white:0.88).opacity(0.55),in:RoundedRectangle(cornerRadius:13))
      .background(.regularMaterial,in:RoundedRectangle(cornerRadius:13))
      .overlay(RoundedRectangle(cornerRadius:13).stroke(.black.opacity(0.12)))
      .compositingGroup().shadow(color:.black.opacity(0.1),radius:6,y:3)
  }

  var dragTarget:Workflow.Layer? {
    guard let movingLayer, panels.showsTools, right == 1, !session.running, !session.showingResult,
      !drawing, !selectingColor else { return nil }
    return flow.layers?.first { $0.id == movingLayer && $0.visible && $0.opacity > 0 }
  }

  func region(_ size: CGSize) -> some View {
    let frame = canvasLocation.scaled(pinch.scale,anchor:pinch.anchor,flow:flow,viewport:size)
      .frame(flow,viewport:size)
    let width = frame.width, height = frame.height
    return ZStack {
      Color.clear
      if session.showingResult, let still = session.resultImage {
        Image(nsImage: still).resizable().scaledToFit()
      } else if session.showingResult, let player = session.player {
        CanvasMovie(player:player)
      } else if flow.hasReference {
        if flow.hasBase, let image = session.image { Image(nsImage:image).resizable().scaledToFit().opacity(flow[.base].opacity) }
        else if flow.hasBase { Button("Volver a localizar imagen") { if let url = flow.image { relink(url) } }.disabled(session.running) }
        ForEach((flow.layers ?? []).filter(\.visible)) { layer in
          let selected = layer.id == dragTarget?.id
          LayerPreview(layer:selected ? layer.moved(by:layerDrag,in:frame.size) : layer,selected:selected)
        }
      } else if !drawing && (flow.contains(.base) || flow.contains(.paint) || flow.layers?.isEmpty == false) {
        Button("Mostrar capas") { right = 1; panels.open(.tools) }
      } else if !drawing {
        Button { importPhoto() } label: {
          Label(flow.image == nil ? "Pega o arrastra una imagen" : "Volver a localizar imagen",systemImage:"paperclip")
            .font(.system(size:12,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth:165).padding(8).background(.regularMaterial,in:RoundedRectangle(cornerRadius:7))
            .overlay(RoundedRectangle(cornerRadius:7).stroke(.secondary,style: StrokeStyle(lineWidth:0.8,dash:[5,4])))
        }.buttonStyle(.plain).disabled(session.running)
      }
      if !session.showingResult {
        strokeOverlay(CGSize(width:width,height:height))
        if selectingColor && tools && !compact {
          selectionOverlay(CGSize(width:width,height:height))
        }
      }
    }.frame(width:width,height:height)
      .overlay(alignment:.topLeading) {
        if let offset = CanvasLocation.badgeOffset(
          frame:frame.offsetBy(dx:drag.width,dy:drag.height),viewport:size) {
          HStack(spacing:2) {
            Image(systemName:"square.dashed.inset.filled")
            Text("Área de generación")
          }.font(.system(size:10,weight:.medium)).lineLimit(1)
          .padding(.horizontal,3).frame(height:14).foregroundStyle(.white)
          .background(Color(white:0.16),in:RoundedRectangle(cornerRadius:3)).padding(4).offset(offset).allowsHitTesting(false)
        }
      }.clipShape(RoundedRectangle(cornerRadius:7))
      .overlay(RoundedRectangle(cornerRadius:7).stroke(.black.opacity(0.34),lineWidth:0.7))
      .anchorPreference(key:GenerationBounds.self,value:.bounds) { $0 }
      .position(x:frame.midX+drag.width,y:frame.midY+drag.height)
  }

  func resetZoom(_ mode: Int, _ zoom: Double = 1) {
    fit = mode
    canvasPan = .zero
    session.zoom = zoom
  }
  private func fitButton(_ index: Int,_ symbol: String,_ title: String) -> some View {
    let selected = fit == index && abs(session.zoom-1) < 0.0001 && canvasPan == .zero
    return Button { resetZoom(index) } label: {
      HStack(spacing:4) {
        Image(systemName:symbol).font(.system(size:11,weight:.medium))
        if index == 0 { Text("Auto").font(.system(size:11,weight:.medium)) }
      }.frame(width:index == 0 ? 50 : 25,height:21)
        .background(selected ? Color.white : .clear,in:Capsule()).contentShape(Rectangle())
    }.help(title).accessibilityLabel(title).accessibilityAddTraits(selected ? .isSelected : [])
  }

  var zoomBar: some View {
    let liveZoom = min(6,max(0.1,session.zoom*pinch.scale))
    let percent = liveZoom.formatted(.percent.precision(.fractionLength(0...2)))
    return HStack {
      HStack(spacing:1) {
        fitButton(0,"sparkle","Auto")
        fitButton(1,"arrow.down.right.and.arrow.up.left","Ajustar al ancho")
        fitButton(2,"arrow.up.left.and.arrow.down.right","Rellenar")
      }.buttonStyle(.plain).padding(2).background(.regularMaterial,in:Capsule())
        .overlay(Capsule().stroke(.black.opacity(0.13),lineWidth:0.6))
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
        Text(percent)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden)
        .frame(width:percent.count <= 5 ? 74 : 92,height:25)
        .opacity(0.02)
        .overlay {
          HStack(spacing:3) {
            Image(systemName:"magnifyingglass").font(.system(size:10)).opacity(0.55)
            Text(percent)
              .font(.system(size:12,weight:.medium)).lineLimit(1).minimumScaleFactor(0.8)
            Image(systemName:"chevron.down").font(.system(size:9))
          }.foregroundStyle(.white).allowsHitTesting(false).accessibilityHidden(true)
        }
        .background(Color(red:0.14,green:0.16,blue:0.2),in:Capsule())
    }
  }

  var canvas: some View {
    VStack(spacing:0) {
      projectBar.frame(maxWidth:345).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,15).padding(.top,15)
      GeometryReader { area in
        region(area.size)
          .onAppear { viewport = area.size }
          .onChange(of:area.size) { viewport = $0 }
      }.contentShape(Rectangle())
        .simultaneousGesture(DragGesture()
          .updating($drag) { value,state,_ in
            if !drawing && !selectingColor && dragTarget == nil { state = value.translation }
          }.updating($layerDrag) { value,state,_ in
            if dragTarget != nil { state = value.translation }
          }.onEnded { value in
            guard !drawing && !selectingColor else { return }
            let frame = boardFrame(viewport)
            if let target = dragTarget {
              guard session.preserveChanges() else { return }
              edit(target) { $0 = target.moved(by:value.translation,in:frame.size) }
              session.record(action:"Mover capa")
            } else { canvasPan = canvasLocation.panned(value.translation,in:frame) }
          })
        .zoomGesture($pinch) { gesture in
          let next = canvasLocation.scaled(gesture.scale,anchor:gesture.anchor,flow:flow,viewport:viewport)
          session.zoom = next.zoom
          canvasPan = CGSize(width:next.x,height:next.y)
        }
        .dropDestination(for:URL.self) { urls,_ in
          guard !session.running, let url = urls.first, url.isFileURL, NSImage(contentsOf:url) != nil else { return false }
          session.setImage(url)
          return true
        }.clipped()
      VStack(spacing:15) {
        zoomBar
        promptPanel
      }.frame(maxWidth:640).padding(.horizontal,min(37,max(12,(viewport.width-314)/2))).padding(.bottom,15)
    }
    .focusedSceneValue(\.canvasCommands,CanvasCommands(
      navigate:session.transferring || session.browsing || session.peftOpen ? nil : { navigate($0) },
      voice:{ showingVoice = true }, busy:session.running || session.transferring,
      scale:{ session.zoom = min(6,max(0.1,session.zoom*$0)) },
      fit:{ resetZoom($0) },copy:copyLocation,paste:pasteLocation,
      generate:session.canStart && !session.transferring && !session.browsing && !configurationOpen
        ? requestGeneration : nil))
    .modifier(PhotoSelection(presented:$pickingPhoto) { importData($0,as:photoDestination) })
    .sheet(item:$poseDraft) { draft in
      PoseEditor(pose:draft.pose,size:flow.imageSize) { value in
        guard !session.running, session.preserveChanges() else { return false }
        session.flow.pose = value
        right = 1
        panels.open(.tools)
        return session.record(action:"Pose")
      }
    }
    .sheet(item:$paletteDraft) { draft in
      PaletteEditor(grid:draft.grid) { value in
        guard !session.running, session.preserveChanges() else { return false }
        session.flow.palette = value
        right = 1
        panels.open(.tools)
        return session.record(action:"Paleta de color")
      }
    }
    .task(id:flow.clipFiles()) {
      let sources = flow.clipFiles()
      var cache = strokeClips.filter { sources.contains($0.key) || $0.key == brushRegion?.file }
      for url in sources where cache[url] == nil {
        let image = await Task.detached(priority:.userInitiated) { () -> CGImage? in
          guard (try? ProjectArchive.check(url)) != nil else { return nil }
          return try? rasterMask(url)
        }.value
        guard !Task.isCancelled else { return }
        if let image { cache[url] = image }
        else { session.status = "Falta una selección de dibujo. Revisa las referencias del proyecto." }
      }
      if !Task.isCancelled { strokeClips = cache }
    }
    .onChange(of:session.canvasEpoch) { _ in endSelection(); movingLayer = nil }
    .onChange(of:right) { _ in movingLayer = nil }
    .onChange(of:panels.showsTools) { visible in if !visible { movingLayer = nil } }
    .onChange(of:drawing || selectingColor || session.running || session.showingResult) { active in
      if active { movingLayer = nil }
    }
    .onChange(of:flow.imageSize) { _ in endSelection() }
    .task(id:flow.sketch?.image) {
      sketchPreview = nil
      if let url = flow.sketch?.image {
        do { sketchPreview = try rasterMask(url,darkInk:true) }
        catch { session.status = "No se pudo abrir el boceto" }
      }
    }
    .task(id:flow.maskImage) {
      maskPreview = nil
      if let url = flow.maskImage {
        do {
          maskPreview = flow.packedMask == true ? try NativeMask(reading:url).image(preview:true) : try rasterMask(url)
        }
        catch { session.status = "No se pudo abrir la máscara" }
      }
    }
    .onChange(of: session.flow.id) { _ in
      draft = nil
      brush = .move
      negative = !flow.negative.isEmpty
      if !flow.texts.empty { tools = false }
    }
    .onChange(of: flow.negative) { text in
      if !text.isEmpty { negative = true; tools = false; compact = false }
    }
    .onChange(of: tools) { canvas in
      endSelection()
      draft = nil
      if !canvas || !brush.sketchPlane { brushOptions = false }
      session.textHistory.append(flow.texts)
    }
    .onChange(of: flow) { value in
      if selectingColor, let selectedFlow, value != selectedFlow { endSelection() }
    }
    .onChange(of: session.showingResult) { shown in if shown { endSelection() } }
    .onChange(of: session.running) { running in if running { endSelection() } }
    .onChange(of: compact) { _ in endSelection(); draft = nil; session.textHistory.append(flow.texts) }
    .onChange(of: session.flow.mode) { _ in draft = nil; brush = .move }
    .onChange(of: session.showingResult) { show in if !show { session.player?.pause() } }
  }

}

// Prepare only the displayed media after the user invokes the system picker.
private struct ShareComposition: NSViewRepresentable {
  @Environment(\.isEnabled) var enabled
  let item: () -> Any?
  final class ShareButton: NSButton {
    var item: (() -> Any?)?
    var picker: NSSharingServicePicker?
    @objc func presentPicker() {
      guard let media = item?() else { return }
      let next = NSSharingServicePicker(items:[media])
      picker = next
      next.show(relativeTo:bounds,of:self,preferredEdge:.minY)
    }
  }
  func makeNSView(context:Context) -> ShareButton {
    let button = ShareButton()
    button.title = ""
    button.isBordered = false
    button.image = NSImage(systemSymbolName:"square.and.arrow.up",accessibilityDescription:"Compartir")?.withSymbolConfiguration(.init(pointSize:14,weight:.regular))
    button.imagePosition = .imageOnly
    button.toolTip = "Compartir"
    button.setAccessibilityLabel("Compartir")
    button.target = button
    button.action = #selector(ShareButton.presentPicker)
    return button
  }
  func updateNSView(_ button:ShareButton,context:Context) {
    button.isEnabled = enabled
    button.item = item
  }
}
