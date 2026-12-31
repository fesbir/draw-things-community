import SwiftUI

extension Workspace {
  func toggleBrush(_ mode: BrushMode) {
    endSelection()
    compact = false
    brushOptions = !brushOptions || brush != mode
    brush = brushOptions ? mode : .move
    if brushOptions { session.showingResult = false }
  }

  func endSelection() {
    colorJob?.cancel()
    colorJob = nil
    selectedFlow = nil
    selectingColor = false
    colorPoint = nil
    colorSelection = nil
    colorPreview = nil
    selectionMessage = ""
  }

  private func selectRegion(_ point: CGPoint, debounce: Bool = false) {
    colorJob?.cancel()
    colorSelection = nil
    colorPreview = nil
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
        return try ColorSelection(png:composite(snapshot),point:point,tolerance:limit)
      }
      do {
        let result = try await withTaskCancellationHandler(operation:{ try await worker.value },
          onCancel:{ worker.cancel() })
        guard !Task.isCancelled, selectingColor, flow == snapshot else { return }
        colorPreview = try result.image(asMask:true)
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
      let bytes = try selection.png(asMask:mask)
      let url = try saveReference(bytes,extension:"png")
      receiveImage(url,as:mask ? .mask : .layer)
      guard flow.maskImage == url || flow.layers?.last?.url == url else {
        selectionMessage = "No se pudo guardar la selección"
        return
      }
      endSelection()
      if !mask { right = 1; session.monitoring = true; session.status = "Selección añadida como capa" }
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
      }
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
