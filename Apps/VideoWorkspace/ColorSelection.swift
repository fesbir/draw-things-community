import SwiftUI

struct BrushRegion {
  let image: CGImage
  let count: Int
  let png: Data
  var file: URL?
}

extension Workspace {
  func constrainBrush(_ mode:BrushMode) {
    guard let selection = colorSelection, let image = colorPreview, let png = selectionPNG,
      selectedFlow == flow, !session.running else { return }
    endSelection()
    brushRegion = BrushRegion(image:image,count:selection.count,png:png)
    showRegion = true
    brushOptions = true
    brush = mode
    compact = false
  }

  func finishRegion() {
    draft = nil
    brushRegion = nil
  }

  func toggleBrush(_ mode: BrushMode) {
    if selectingColor && colorSelection != nil {
      constrainBrush(mode)
      return
    }
    if selectingColor && colorJob != nil { return }
    if selectingColor { endSelection() }
    compact = false
    brushOptions = !brushOptions || brush != mode
    brush = brushOptions ? mode : .move
    if brushOptions { session.showingResult = false }
    else { finishRegion() }
  }

  func endSelection() {
    if brushRegion != nil { brushOptions = false; brush = .move }
    finishRegion()
    colorJob?.cancel()
    colorJob = nil
    selectedFlow = nil
    selectingColor = false
    colorPoint = nil
    colorSelection = nil
    colorPreview = nil
    selectionPNG = nil
    selectionMessage = ""
  }

  private func selectRegion(_ point: CGPoint, debounce: Bool = false) {
    colorJob?.cancel()
    colorSelection = nil
    colorPreview = nil
    selectionPNG = nil
    colorPoint = point
    let snapshot = flow
    let limit = Int(tolerance)
    selectionMessage = "Seleccionando…"
    colorJob = Task { @MainActor in
      defer { if !Task.isCancelled { colorJob = nil } }
      if debounce {
        try? await Task.sleep(nanoseconds:150_000_000)
        if Task.isCancelled { return }
      }
      let worker = Task.detached(priority:.userInitiated) {
        try Task.checkCancellation()
        let result = try ColorSelection(png:composite(snapshot),point:point,tolerance:limit)
        try Task.checkCancellation()
        return (result,try result.png(asMask:true))
      }
      do {
        let (result,png) = try await withTaskCancellationHandler(operation:{ try await worker.value },
          onCancel:{ worker.cancel() })
        guard !Task.isCancelled, selectingColor, flow == snapshot else { return }
        colorPreview = try result.image(asMask:true)
        selectionPNG = png
        colorSelection = result
        selectionMessage = result.hasVisiblePixels ? "\(result.count.formatted()) píxeles" : "Zona transparente"
      } catch {
        if !Task.isCancelled { selectionMessage = "No se pudo leer la composición" }
      }
    }
  }

  private func applySelection(_ mask: Bool) {
    guard let selection = colorSelection, selectedFlow == flow, !session.running,
      mask ? flow.mode == .still : selection.hasVisiblePixels else { return }
    do {
      let bytes = try (mask ? selectionPNG : nil) ?? selection.png(asMask:mask)
      let url = try saveReference(bytes,extension:"png")
      receiveImage(url,as:mask ? .mask : .layer)
      guard flow.maskImage == url || flow.layers?.last?.url == url else {
        selectionMessage = "No se pudo guardar la selección"
        return
      }
      endSelection()
      if !mask { right = 1; panels.open(.tools); session.status = "Selección añadida como capa" }
    } catch { selectionMessage = error.localizedDescription }
  }

  func selectionOverlay(_ size: CGSize) -> some View {
    ZStack {
      if let colorPreview {
        coral.opacity(0.48).mask(Canvas { context, area in
          context.withCGContext { paint([],size:area,mask:true,raster:colorPreview,in:$0) }
        })
      }
      Color.clear.contentShape(Rectangle()).onTapGesture(coordinateSpace:.local) { point in
        selectRegion(CGPoint(x:point.x/size.width,y:point.y/size.height))
      }.accessibilityElement()
        .accessibilityLabel("Seleccionar color en el centro del lienzo")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { selectRegion(CGPoint(x:0.5,y:0.5)) }
    }.frame(width:size.width,height:size.height)
  }

  var selectionStrip: some View {
    VStack(alignment:.leading,spacing:5) {
      HStack {
        Text("Tolerancia  \(Int(tolerance))").monospacedDigit()
        Slider(value:$tolerance,in:0...255).accessibilityLabel("Tolerancia de color")
          .accessibilityAdjustableAction { direction in
            tolerance = min(255,max(0,tolerance.rounded() + (direction == .increment ? 1 : -1)))
          }
          .onChange(of:Int(tolerance)) { _ in
            if let colorPoint { selectRegion(colorPoint,debounce:true) }
          }
      }
      Text(selectionMessage.isEmpty ? "Pulsa una zona de color en la imagen." : selectionMessage)
        .lineLimit(2).foregroundStyle(.secondary)
      if colorSelection != nil {
        HStack {
          Button { constrainBrush(.paint) } label: { Label("Pincel",systemImage:"paintbrush") }
          Button { constrainBrush(.erase) } label: { Label("Borrador",systemImage:"eraser") }
          Button { constrainBrush(.sketch) } label: { Label("Boceto",systemImage:"pencil") }
          Spacer(minLength:0)
        }.controlSize(.small)
      }
      HStack {
        Button("Cancelar") { endSelection() }
        Spacer()
        if flow.mode == .still {
          Button(flow.masked ? "Reemplazar máscara" : "Crear máscara") { applySelection(true) }
            .disabled(colorSelection == nil)
        }
        Button("Crear capa") { applySelection(false) }.disabled(colorSelection?.hasVisiblePixels != true)
      }.controlSize(.small)
    }.font(.caption).padding(.horizontal,12).padding(.top,6)
  }
}
