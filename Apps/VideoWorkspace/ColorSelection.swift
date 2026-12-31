import SwiftUI

struct BrushRegion {
  let image: CGImage
  let count: Int
  let png: Data
  var file: URL?
}

extension Workspace {
  func constrainBrush(_ mode:BrushMode) {
    guard colorJob == nil, let selection = colorSelection, selection.count > 0, let image = colorPreview, let png = selectionPNG,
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
    selectionBase = nil
    selectionSource = nil
    selectionInverted = false
    selectionOperation = .replace
    lastSelectionOperation = .replace
    colorSelection = nil
    colorPreview = nil
    selectionPNG = nil
    selectionMessage = ""
  }

  private func selectRegion(_ point: CGPoint, replay:Bool = false, debounce: Bool = false) {
    if !replay {
      guard colorJob == nil else { return }
      selectionBase = colorSelection?.mask
      lastSelectionOperation = selectionOperation
      selectionInverted = false
    }
    let base = selectionBase, operation = lastSelectionOperation
    let connected = contiguous, inverted = selectionInverted, cached = selectionSource
    colorJob?.cancel()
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
        let source = try cached ?? composite(snapshot)
        let result = try ColorSelection(png:source,point:point,tolerance:limit,
          contiguous:connected,operation:operation,base:base,invert:inverted)
        try Task.checkCancellation()
        return (source,result,try result.png(asMask:true))
      }
      do {
        let (source,result,png) = try await withTaskCancellationHandler(operation:{ try await worker.value },
          onCancel:{ worker.cancel() })
        guard !Task.isCancelled, selectingColor, flow == snapshot else { return }
        selectionSource = source
        colorPreview = try result.image(asMask:true)
        selectionPNG = png
        colorSelection = result
        selectionMessage = result.count == 0 ? "Selección vacía" : result.hasVisiblePixels ? "\(result.count.formatted()) píxeles" : "Zona transparente"
      } catch {
        if !Task.isCancelled {
          colorSelection = nil
          selectionPNG = nil
          colorPreview = nil
          selectionMessage = "No se pudo actualizar la selección"
        }
      }
    }
  }

  private func applySelection(_ mask: Bool) {
    guard colorJob == nil, let selection = colorSelection, selection.count > 0, selectedFlow == flow, !session.running,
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
      HStack(spacing:0) {
        ForEach(ColorSelection.Operation.allCases,id:\.self) { mode in
          let active = selectionOperation == mode
          Button { selectionOperation = mode } label: {
            Text(mode.rawValue).font(.system(size:11,weight:active ? .semibold : .regular))
              .lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth:.infinity,minHeight:21)
              .background(active ? Color.white : Color.clear,in:Capsule())
              .contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
        }
      }.padding(2).background(.black.opacity(0.06),in:Capsule())
        .disabled(colorSelection == nil || colorJob != nil)
        .help("Cómo combinar el próximo clic con la selección actual")
      HStack {
        Toggle("Contiguo",isOn:$contiguous).toggleStyle(InspectorSwitch()).fixedSize()
          .help("Desactiva para seleccionar el mismo color en zonas separadas")
          .onChange(of:contiguous) { _ in
            if let colorPoint { selectRegion(colorPoint,replay:true) }
          }
        Spacer()
        Button("Invertir") {
          guard let colorPoint else { return }
          selectionInverted.toggle()
          selectRegion(colorPoint,replay:true)
        }.disabled(colorSelection == nil || colorJob != nil)
        Button("Reiniciar") {
          endSelection()
          selectingColor = true
          selectedFlow = flow
        }.disabled(colorPoint == nil)
      }.controlSize(.small)
      HStack {
        Text("Tolerancia  \(Int(tolerance))").monospacedDigit()
        CoralSlider(value:$tolerance,range:0...255).accessibilityLabel("Tolerancia de color")
          .accessibilityAdjustableAction { direction in
            tolerance = min(255,max(0,tolerance.rounded() + (direction == .increment ? 1 : -1)))
          }
          .onChange(of:Int(tolerance)) { _ in
            if let colorPoint { selectRegion(colorPoint,replay:true,debounce:true) }
          }
      }
      Text(selectionMessage.isEmpty ? "Pulsa una zona de color en la imagen." : selectionMessage)
        .lineLimit(2).foregroundStyle(.secondary)
      HStack {
        Button { constrainBrush(.paint) } label: { Label("Pincel",systemImage:"paintbrush") }
        Button { constrainBrush(.erase) } label: { Label("Borrador",systemImage:"eraser") }
        Button { constrainBrush(.sketch) } label: { Label("Boceto",systemImage:"pencil") }
        Spacer(minLength:0)
      }.controlSize(.small).disabled(colorJob != nil || (colorSelection?.count ?? 0) == 0)
      HStack {
        Button("Cancelar") { endSelection() }
        Spacer()
        if flow.mode == .still {
          Button(flow.masked ? "Reemplazar máscara" : "Crear máscara") { applySelection(true) }
            .disabled(colorJob != nil || (colorSelection?.count ?? 0) == 0)
        }
        Button("Crear capa") { applySelection(false) }.disabled(colorJob != nil || colorSelection?.hasVisiblePixels != true)
      }.controlSize(.small)
    }.font(.caption).padding(.horizontal,12).padding(.top,6)
  }
}
