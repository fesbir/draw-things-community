import SwiftUI

extension Workspace {
  var sidePanel: some View {
    VStack(spacing:0) {
      HStack {
        if right != 0 {
          icon("chevron.left","Volver a herramientas") { right = 0 }
        }
        Menu {
          Button("Herramientas") { right = 0 }
          Button("Capas") { right = 1 }
          Button("Tablero de referencias") { right = 4 }
          Button("Rendimiento") { right = 2 }
          Button("Historial de Versiones") { historyGallery = true }
          Button("Árbol de versiones") { right = 3 }
        } label: {
          Text(["Herramientas","Capas","Rendimiento","Árbol de versiones","Referencias"][right])
            .font(.system(size:14,weight:.semibold))
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Cambiar panel")
        Spacer()
        icon("sidebar.right","Ocultar herramientas") { panels.toggle(.tools) }
      }.padding(.leading,12).padding(.trailing,11).frame(height:40)
      Divider()
      ScrollView {
        VStack(spacing:10) {
          if right == 4 { moodboard.disabled(session.running) }
          else if right == 3 { versions.disabled(session.running) }
          else if right == 2 { monitor }
          else if right == 1 { layers.disabled(session.running) }
          else {
            if let board = flow.moodboard, !board.isEmpty {
              Button { right = 4 } label: {
                HStack {
                  let warning = session.referenceReport(flow).warning
                  Image(systemName:warning ? "exclamationmark.triangle" : "photo.stack")
                    .foregroundStyle(warning ? Color.orange : Color.secondary)
                  Text("Referencias").fontWeight(.semibold)
                  Spacer()
                  Text("\(flow.activeMoods.count)/\(board.count)").monospacedDigit()
                  Image(systemName:"chevron.right").font(.caption)
                }.well()
              }.buttonStyle(.plain).help("Abrir tablero de referencias")
            }
            AnalysisCards(session:session)
            versions.disabled(session.running)
          }
        }.padding(.horizontal,10).padding(.vertical,10)
      }.id(right)
    }.background(Color(red:0.87,green:0.88,blue:0.89).opacity(0.65),in:RoundedRectangle(cornerRadius:14))
      .background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
      .overlay(RoundedRectangle(cornerRadius:14).stroke(.black.opacity(0.15)))
      .compositingGroup().shadow(color:.black.opacity(0.1),radius:8,y:3)
  }

  var versions: some View {
    VStack(spacing:6) {
      Button { historyGallery = true } label: {
        HStack(spacing:4) {
          Path { path in
            for y in [2.0,5.0,8.0] {
              path.move(to:CGPoint(x:0,y:y))
              path.addLine(to:CGPoint(x:y < 5 ? 12 : 6,y:y))
            }
            path.addEllipse(in:CGRect(x:8,y:5,width:4,height:4))
            path.move(to:CGPoint(x:12,y:9))
            path.addLine(to:CGPoint(x:14,y:11))
          }.stroke(style:StrokeStyle(lineWidth:1.3,lineCap:.round)).frame(width:14,height:12)
          Text("Historial de Versiones").font(.system(size:12.5,weight:.semibold))
          Image(systemName:"chevron.right").font(.caption)
          Spacer(minLength:0)
        }.padding(.horizontal,9).padding(.vertical,7).contentShape(Rectangle())
      }.buttonStyle(.plain).help("Ampliar historial")
      if right != 3 {
        HStack(spacing:0) {
          ForEach(RevisionFilter.allCases,id:\.self) { filter in
            Button { historyFilter = filter } label: {
              HistorySymbol(filter:filter)
                .frame(maxWidth:.infinity,minHeight:21).contentShape(Capsule())
                .background(historyFilter == filter ? Color.white : .clear,in:Capsule())
            }.buttonStyle(.plain).help(filter.title).accessibilityLabel(filter.title)
              .accessibilityAddTraits(historyFilter == filter ? .isSelected : [])
          }
        }.padding(2).background(.black.opacity(0.04),in:Capsule())
      }
      let rows = right == 3 ? session.history.rows(1) : session.history.gallery(historyFilter).map {
        HistoryRow(revision:$0,depth:0,fork:false)
      }
      LazyVStack(spacing:4) {
        ForEach(rows) { row in revisionRow(row) }
      }
    }.padding(6).background(paper,in:RoundedRectangle(cornerRadius:12))
      .overlay(RoundedRectangle(cornerRadius:12).stroke(.black.opacity(0.09),lineWidth:0.7))
      .shadow(color:.black.opacity(0.047),radius:4,y:1)
  }

  var layers: some View {
    Card("Capas","La composición incluye las capas visibles. La máscara solo delimita la generación de imágenes.",symbol:"square.stack.3d.up",accessory:AnyView(
      Menu {
        sourceOptions(.layer)
        Divider()
        Button(flow.pose == nil ? "Crear pose…" : "Editar pose…") { editPose() }
        Button(flow.sketch == nil ? "Dibujar boceto" : "Editar boceto") { editSketch() }
        Menu("Paleta de color") {
          Button(flow.palette == nil ? "Crear paleta…" : "Editar paleta…") { editPalette() }
          Button("Tomar colores del lienzo…") { paletteFromCanvas() }.disabled(!flow.hasReference)
          Divider()
          sourceOptions(.palette)
        }
        Menu("Importar boceto…") { sourceOptions(.sketch) }
        Menu("Imagen de control…") { sourceOptions(.control) }
        Menu("Mapa de profundidad…") { sourceOptions(.depth) }
        Menu("Añadir máscara") { sourceOptions(.mask) }.disabled(flow.mode != .still || !flow.hasReference)
      } label: {
        Image(systemName:"plus").frame(width:31,height:31).background(.white,in:RoundedRectangle(cornerRadius:6))
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().padding(5).background(.white,in:RoundedRectangle(cornerRadius:6)).help("Añadir capa").accessibilityLabel("Añadir capa")
    )) {
      if let pose = flow.pose { poseRow(pose) }
      if let palette = flow.palette { paletteRow(palette) }
      if let sketch = flow.sketch { sketchRow(sketch) }
      if let url = flow.controlImage { guideRow(url,depth:false) }
      if let url = flow.depthImage { guideRow(url,depth:true) }
      if flow.contains(.mask) && flow.mode == .still { planeRow(.mask,"square.dashed.inset.filled") }
      if flow.contains(.paint) { planeRow(.paint,"paintbrush") }
      ForEach((flow.layers ?? []).reversed().map { $0 }) { layer in
        VStack {
          HStack {
            LayerPreview(layer:Workflow.Layer(url:layer.url)).frame(width:28,height:28).clipped()
            Text(layer.title).lineLimit(1).truncationMode(.middle).help(layer.url.lastPathComponent)
            Spacer(minLength:0)
            let active = movingLayer == layer.id
            icon("arrow.up.and.down.and.arrow.left.and.right",active ? "Terminar de mover capa" : "Mover capa en el lienzo") {
              endSelection()
              brushOptions = false
              brush = .move
              session.showingResult = false
              movingLayer = active ? nil : layer.id
            }.foregroundStyle(active ? coral : Color.secondary)
              .accessibilityAddTraits(active ? .isSelected : [])
              .disabled(!layer.visible || layer.opacity <= 0)
          }
          HStack {
            icon(layer.visible ? "eye" : "eye.slash","Visibilidad") {
              if movingLayer == layer.id { movingLayer = nil }
              edit(layer) { $0.visible.toggle() }
              session.record(action:"Visibilidad")
            }
            Slider(value: Binding(get: { layer.opacity },set: { value in edit(layer) { $0.opacity = value } }),
              in:0...1,onEditingChanged: { if !$0 { session.record(action:"Opacidad") } })
            icon("trash","Quitar capa") {
              guard session.preserveChanges() else { return }
              if movingLayer == layer.id { movingLayer = nil }
              session.showingResult = false
              session.flow.layers?.removeAll { $0.id == layer.id }
              session.record(action:"Capa retirada")
            }
          }
          DisclosureGroup("Transformar") {
            transformSlider("Escala",layer,\.scale,0.1...4,1)
            transformSlider("Giro",layer,\.angle,-180...180,0)
            transformSlider("X",layer,\.x,-1...1,0)
            transformSlider("Y",layer,\.y,-1...1,0)
            HStack {
              icon("arrow.up","Subir capa") { shift(layer,1) }.disabled(flow.layers?.last?.id == layer.id)
              icon("arrow.down","Bajar capa") { shift(layer,-1) }.disabled(flow.layers?.first?.id == layer.id)
              icon("plus.square.on.square","Duplicar capa") {
                var copy = layer
                copy.id = UUID()
                copy.name = layer.title + " · copia"
                session.flow.layers?.append(copy)
                session.showingResult = false
                session.record(action:"Capa duplicada")
              }
              icon("arrow.counterclockwise","Restablecer posición y tamaño") {
                edit(layer) { $0.x = nil; $0.y = nil; $0.angle = nil; $0.scale = nil; $0.nativeExtent = nil }
                session.record(action:"Transformación restablecida")
              }
            }
          }.padding(.bottom,6)
        }.well()
      }
      if flow.image != nil { planeRow(.base,"photo") }
      if flow.hasReference {
        Button { exportPhoto() } label: {
          Label("Exportar PNG…",systemImage:"square.and.arrow.down").frame(maxWidth:.infinity)
        }.buttonStyle(.plain).disabled(!canExport || session.showingResult).well()
      } else if flow.layers?.isEmpty != false && !flow.contains(.paint) && flow.image == nil {
        Button("Añadir imagen…") { importPhoto() }.well()
      }
    }
  }

  private func sketchRow(_ sketch:Workflow.Sketch) -> some View {
    let toggle = sketch.enabled ? "Desactivar boceto" : "Activar boceto"
    return VStack(alignment:.leading,spacing:5) {
      HStack(spacing:4) {
        Button { editSketch() } label: {
          HStack(spacing:4) {
            sketchInk().aspectRatio(flow.imageSize.aspect,contentMode:.fit)
              .frame(width:30,height:30).overlay(Rectangle().stroke(.secondary.opacity(0.25)))
            Text("Boceto").font(.system(size:12))
            Image(systemName:"pencil").font(.caption)
          }.opacity(sketch.enabled ? 1 : 0.5).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Editar boceto").accessibilityLabel("Editar boceto")
        Spacer(minLength:0)
        icon(sketch.enabled ? "eye" : "eye.slash",toggle) {
          guard session.preserveChanges() else { return }
          if sketch.enabled && brush.sketchPlane { brushOptions = false; brush = .move; finishRegion() }
          session.flow.sketch?.enabled.toggle()
          session.record(action:toggle)
        }
        icon("trash","Quitar boceto") {
          guard session.preserveChanges() else { return }
          if brush.sketchPlane { brushOptions = false; brush = .move; finishRegion() }
          session.flow.sketch = nil
          session.redoSketch = []
          session.record(action:"Quitar boceto")
        }
      }
      Text(!sketch.enabled ? "Entrada desactivada" : !sketch.hasContent ? "Boceto vacío" :
        "Dibuja en negro sobre blanco. Usa una red de Control de boceto para guiar la generación.")
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
    }.padding(.vertical,4).well()
  }

  private func guideRow(_ url:URL,depth:Bool) -> some View {
    let title = depth ? "Profundidad" : "Imagen de control"
    let disabled = depth ? flow.activeDepth == nil : flow.activeControlImage == nil
    let toggle = (disabled ? "Activar " : "Desactivar ") + title.lowercased()
    let remove = "Quitar " + title.lowercased()
    return VStack(alignment:.leading,spacing:5) {
      HStack(spacing:5) {
        LayerPreview(layer:Workflow.Layer(url:url)).frame(width:32,height:32).clipped()
          .saturation(depth ? 0 : 1).opacity(disabled ? 0.4 : 1)
        Text(title).font(.system(size:12)).lineLimit(2).fixedSize(horizontal:false,vertical:true)
          .help(url.lastPathComponent)
        Spacer(minLength:0)
        icon(disabled ? "eye.slash" : "eye",toggle) {
          guard session.preserveChanges() else { return }
          if depth { session.flow.depthDisabled = disabled ? nil : true }
          else { session.flow.controlImageDisabled = disabled ? nil : true }
          session.record(action:toggle)
        }
        icon("trash",remove) {
          guard session.preserveChanges() else { return }
          if depth { session.flow.depthImage = nil; session.flow.depthDisabled = nil }
          else { session.flow.setControlImage(nil) }
          session.record(action:remove)
        }
      }
      Group {
        if disabled { Text("Entrada desactivada") }
        else if !flow.hasActiveControls { Text("Activa una red de Control compatible para usar esta entrada.") }
        else { Text(depth ? "Guía de profundidad. Se excluye del PNG." : "Entrada personalizada compartida. Se excluye del PNG.") }
      }.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
    }.padding(.vertical,4).well()
  }

  func planeRow(_ plane:Workflow.Plane,_ symbol:String) -> some View {
    let settings = flow[plane]
    let title = plane.rawValue
    return VStack(spacing:3) {
      HStack(spacing:4) {
        if plane == .base, let image = session.image {
          Image(nsImage:image).resizable().scaledToFit().frame(width:28,height:28)
        } else {
          Image(systemName:symbol).frame(width:24,height:28)
        }
        Text(title).font(.system(size:12)).lineLimit(2).fixedSize(horizontal:false,vertical:true)
          .help(plane == .base ? flow.image?.lastPathComponent ?? title : title)
        Spacer(minLength:0)
        icon(settings.visible ? "eye" : "eye.slash",(settings.visible ? "Ocultar " : "Mostrar ") + title) {
          guard session.record() else { return }
          session.showingResult = false
          session.flow[plane].visible.toggle()
          session.record(action:(settings.visible ? "Ocultar " : "Mostrar ") + title)
        }
        icon("trash","Quitar " + title) {
          guard session.record() else { return }
          session.showingResult = false
          session.flow.removePlane(plane)
          if plane != .base { session.redoStrokes.removeAll { $0.mask == (plane == .mask) } }
          session.record(action:"Quitar " + title)
        }
      }
      if plane == .mask && flow.packedMask == true {
        Text("Máscara nativa · regiones y alfa").font(.caption).foregroundStyle(.secondary)
          .help("La intensidad indica la zona editable según el alfa de Draw Things. El pincel marca zonas de generación y la goma protege los píxeles que toca.")
      }
      if plane != .mask {
        HStack(spacing:5) {
          Slider(value:Binding(get:{ flow[plane].opacity },set:{ value in
            session.showingResult = false
            session.flow[plane].opacity = value
          }),in:0...1,onEditingChanged:{ editing in
            if !editing { session.record(action:"Opacidad de " + title) }
          }).accessibilityLabel("Opacidad de " + title).tint(coral)
          Text(settings.opacity.formatted(.percent.precision(.fractionLength(0))))
            .font(.caption.monospacedDigit()).frame(width:40,alignment:.trailing)
        }.disabled(!settings.visible)
      }
    }.padding(.vertical,4).well()
  }

  func transformSlider(_ label: String, _ layer: Workflow.Layer,
    _ key: WritableKeyPath<Workflow.Layer,Double?>, _ range: ClosedRange<Double>, _ initial: Double
  ) -> some View {
    let value = layer[keyPath:key] ?? initial
    return VStack(spacing:0) {
      HStack {
        Text(label)
        Spacer()
        Text(label == "Giro" ? "\(Int(value))°" : value.formatted(.percent.precision(.fractionLength(0))))
          .monospacedDigit()
      }.font(.caption)
      Slider(value:Binding(get:{ value },set:{ next in edit(layer) { $0[keyPath:key] = next } }),
        in:min(range.lowerBound,value)...max(range.upperBound,value),onEditingChanged:{ active in if !active { session.record(action:"Transformación") } })
    }
  }

  func shift(_ layer: Workflow.Layer, _ distance: Int) {
    guard var items = flow.layers, let index = items.firstIndex(where:{ $0.id == layer.id }),
      items.indices.contains(index + distance) else { return }
    items.swapAt(index,index + distance)
    session.flow.layers = items
    session.showingResult = false
    session.record(action:"Orden de capas")
  }

  func edit(_ layer: Workflow.Layer, change: (inout Workflow.Layer) -> Void) {
    guard let i = flow.layers?.firstIndex(where: { $0.id == layer.id }) else { return }
    change(&session.flow.layers![i])
    session.showingResult = false
  }
}
