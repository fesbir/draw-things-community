import SwiftUI

extension Workspace {
  var sidePanel: some View {
    VStack(spacing:0) {
      HStack {
        Text(["Herramientas","Capas","Rendimiento"][right]).font(.system(size:14,weight:.semibold))
        Spacer()
        icon("sidebar.right","Ocultar herramientas") { session.monitoring = false }
      }.padding(.horizontal,15).frame(height:40)
      Divider()
      Picker("Panel",selection:$right) {
        Image(systemName:"wrench.and.screwdriver").tag(0).help("Herramientas")
        Image(systemName:"square.stack.3d.up").tag(1).help("Capas")
        Image(systemName:"cpu").tag(2).help("Rendimiento")
      }.labelsHidden().pickerStyle(.segmented).padding(10)
      ScrollView {
        VStack(spacing:10) {
          if right == 2 { monitor }
          else if right == 1 { layers.disabled(session.running) }
          else {
            references.disabled(session.running)
            versions.disabled(session.running)
          }
        }.padding(.horizontal,10).padding(.bottom,12)
      }
    }.background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
      .overlay(RoundedRectangle(cornerRadius:14).stroke(.black.opacity(0.15)))
      .shadow(color:.black.opacity(0.1),radius:8,y:3)
  }

  var versions: some View {
    Card("Historial de Versiones","Recupera un guardado, una edición del lienzo o el resultado de una generación.") {
      Picker("Historial",selection:$historyFilter) {
        Image(systemName:"clock.arrow.circlepath").tag(0).help("Todas")
        Image(systemName:"point.3.connected.trianglepath.dotted").tag(1).help("Árbol de versiones")
        Image(systemName:"cup.and.saucer").tag(2).help("Resultados")
      }.labelsHidden().pickerStyle(.segmented)
      let rows = session.history.rows(historyFilter)
      if rows.isEmpty { Label("Sin versiones",systemImage:"clock").well() }
      LazyVStack(spacing:4) {
        ForEach(rows) { row in revisionRow(row) }
      }
    }
  }

  var layers: some View {
    Card("Capas de imagen","La imagen base y las capas visibles se combinan al tamaño del lienzo para exportar o enviar al motor.") {
      Button("Añadir imagen…") {
        if let url = choose("Capa",[.image]) {
          if !flow.hasReference && flow.layers?.isEmpty != false { session.setImage(url) }
          else {
            session.record()
            session.flow.layers = (flow.layers ?? []) + [Workflow.Layer(url:url)]
            session.showingResult = false
            session.record(action:"Capa añadida")
          }
        }
      }.well()
      ForEach((flow.layers ?? []).reversed().map { $0 }) { layer in
        VStack {
          HStack {
            LayerPreview(layer:layer).frame(width:28,height:28).clipped()
            Text(layer.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
          }
          HStack {
            icon(layer.visible ? "eye" : "eye.slash","Visibilidad") { edit(layer) { $0.visible.toggle() }; session.record(action:"Visibilidad") }
            Slider(value: Binding(get: { layer.opacity },set: { value in edit(layer) { $0.opacity = value } }),
              in:0...1,onEditingChanged: { if !$0 { session.record(action:"Opacidad") } })
            icon("trash","Quitar capa") {
              session.record()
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
                session.flow.layers?.append(copy)
                session.showingResult = false
                session.record(action:"Capa duplicada")
              }
              icon("arrow.counterclockwise","Restablecer posición y tamaño") {
                edit(layer) { $0.x = nil; $0.y = nil; $0.angle = nil; $0.scale = nil }
                session.record(action:"Transformación restablecida")
              }
            }
          }.padding(.bottom,6)
        }.well()
      }
      if flow.hasPaint { Label("Trazos",systemImage:"paintbrush").well() }
      if flow.masked { Label("Máscara de generación",systemImage:"square.dashed").well() }
      if let image = flow.image {
        Label(image.lastPathComponent,systemImage:"photo").lineLimit(1).truncationMode(.middle).well()
      }
      if flow.hasReference {
        Button("Exportar PNG…") { exportPhoto() }.well()
      }
    }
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
        in:range,onEditingChanged:{ active in if !active { session.record(action:"Transformación") } })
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
