import SwiftUI

enum BrushMode: Int {
  case move, paint, erase, mask, unmask
  var maskPlane: Bool { self == .mask || self == .unmask }
}

extension Workspace {
  var drawing: Bool {
    tools && brushOptions && !compact && brush != .move && !session.showingResult && !session.running &&
      (!brush.maskPlane || flow.mode == .still)
  }

  func strokeOverlay(_ size: CGSize) -> some View {
    let lines = (flow.strokes ?? []) + (draft.map { [$0] } ?? [])
    return ZStack {
      Canvas { context, area in
        context.withCGContext { paint(lines, size:area, mask:false, clips:strokeClips, in:$0) }
      }
      .opacity(draft?.mask == false && !flow.hasPaint ? 1 : flow[.paint].visible ? flow[.paint].opacity : 0)
      if flow.mode == .still && (flow[.mask].visible || draft?.mask == true) {
        coral.opacity(0.48).mask(Canvas { context, area in
          context.withCGContext { paint(lines, size:area, mask:true, raster:maskPreview, clips:strokeClips, in:$0) }
        })
      }
      if let region = brushRegion, showRegion && brushOptions && !compact {
        Color.accentColor.opacity(0.20).mask(Canvas { context, area in
          context.withCGContext { paint([],size:area,mask:true,raster:region.image,in:$0) }
        }).allowsHitTesting(false)
      }
      if drawing {
        Rectangle().fill(.clear).contentShape(Rectangle())
          .gesture(DragGesture(minimumDistance:0)
            .onChanged { value in
              let point = CGPoint(x:value.location.x/size.width,y:value.location.y/size.height)
              if draft == nil {
                if var region = brushRegion, region.file == nil {
                  do {
                    let file = try saveReference(region.png,extension:"png")
                    strokeClips[file] = region.image
                    region.file = file
                    brushRegion = region
                  } catch {
                    session.status = "No se pudo guardar la selección"
                    return
                  }
                }
                let rgb = NSColor(ink).usingColorSpace(.sRGB) ?? .black
                draft = Workflow.Stroke(points:[],width:diameter/CGFloat(flow.width),
                  red:rgb.redComponent,green:rgb.greenComponent,blue:rgb.blueComponent,
                  erase:brush == .erase || brush == .unmask,mask:brush.maskPlane,clip:brushRegion?.file)
              }
              draft?.points.append(point)
            }.onEnded { _ in
              guard let stroke = draft else { return }
              defer { draft = nil }
              guard drawing else { return }
              if !flow.hasReference && flow.mode == .still && !stroke.mask {
                session.flow.strength = 0.75
              }
              let plane: Workflow.Plane = stroke.mask ? .mask : .paint
              if !flow[plane].visible || flow[plane].opacity == 0 {
                session.flow[plane] = Workflow.PlaneSettings()
              }
              session.redoStrokes.removeAll()
              session.flow.strokes = (flow.strokes ?? []) + [stroke]
              session.record(action:stroke.mask ? "Máscara" : stroke.erase ? "Goma" : "Pincel")
            })
      }
    }.frame(width:size.width,height:size.height).allowsHitTesting(drawing)
  }

  func brushButton(_ mode: BrushMode,_ symbol: String,_ help: String) -> some View {
    icon(symbol,help) {
      brush = mode
      session.showingResult = false
    }.background(brush == mode ? coral.opacity(0.16) : Color.clear,in:RoundedRectangle(cornerRadius:6))
  }

  var brushStrip: some View {
    VStack(spacing:2) {
      if let region = brushRegion {
        HStack(spacing:5) {
          Button { showRegion.toggle() } label: {
            Image(systemName:showRegion ? "eye" : "eye.slash")
          }.buttonStyle(.plain).accessibilityLabel("Mostrar u ocultar la selección")
          Text("Selección · \(region.count.formatted()) px").lineLimit(1).minimumScaleFactor(0.8)
          Spacer(minLength:0)
          Button("Deseleccionar") { finishRegion() }.controlSize(.small)
        }.font(.caption).padding(.bottom,3)
      }
      HStack(spacing:4) {
        brushButton(.move,"hand.draw","Desplazar")
        brushButton(.paint,"paintbrush","Pincel")
        brushButton(.erase,"eraser","Borrar trazos")
        if flow.mode == .still && flow.hasReference {
          brushButton(.mask,"square.dashed.inset.filled","Pintar máscara de generación")
          brushButton(.unmask,"square.dashed","Borrar máscara")
        }
        ColorPicker("Color",selection:$ink,supportsOpacity:false).labelsHidden().frame(width:32)
        Spacer(minLength:0)
        icon("arrow.uturn.backward","Deshacer trazo") {
          if let last = session.flow.strokes?.popLast() { session.redoStrokes.append(last); session.record(action:"Deshacer") }
        }.disabled(flow.strokes?.isEmpty != false)
        icon("arrow.uturn.forward","Rehacer trazo") {
          if let last = session.redoStrokes.popLast() { session.flow.strokes = (flow.strokes ?? []) + [last]; session.record(action:"Rehacer") }
        }.disabled(session.redoStrokes.isEmpty)
      }
      HStack {
        Text("\(Int(diameter)) px").font(.caption).monospacedDigit()
        Slider(value:$diameter,in:1...200).tint(coral)
        Menu {
          Button("Capas") { right = 1; panels.open(.tools) }
          Button("Historial") { historyGallery = true }
          Button("Centrar") { resetZoom(0) }
          Button("Quitar máscara") {
            session.record()
            session.flow.removePlane(.mask)
            session.redoStrokes.removeAll()
            session.record(action:"Limpieza")
          }.disabled(!flow.contains(.mask))
          Button("Borrar trazos") {
            session.record()
            session.flow.removePlane(.paint)
            session.redoStrokes.removeAll()
            session.record(action:"Limpieza")
          }.disabled(flow.strokes?.isEmpty != false)
        } label: { Image(systemName:"ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
      }
    }.padding(.horizontal,14).padding(.vertical,5).disabled(session.running)
  }
}
