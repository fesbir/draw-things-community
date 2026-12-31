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
          Button("Rendimiento") { right = 2 }
          Button("Historial de Versiones") { historyGallery = true }
          Button("Árbol de versiones") { right = 3 }
        } label: {
          Text(["Herramientas","Capas","Rendimiento","Árbol de versiones"][right])
            .font(.system(size:14,weight:.semibold))
        }.menuStyle(.borderlessButton).fixedSize().help("Cambiar panel")
        Spacer()
        icon("sidebar.right","Ocultar herramientas") { session.monitoring = false }
      }.padding(.horizontal,15).frame(height:40)
      Divider()
      ScrollView {
        VStack(spacing:10) {
          if right == 3 { versions.disabled(session.running) }
          else if right == 2 { monitor }
          else if right == 1 { layers.disabled(session.running) }
          else {
            AnalysisCards(session:session)
            versions.disabled(session.running)
          }
        }.padding(.horizontal,10).padding(.vertical,10)
      }.id(right)
    }.background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
      .overlay(RoundedRectangle(cornerRadius:14).stroke(.black.opacity(0.15)))
      .shadow(color:.black.opacity(0.1),radius:8,y:3)
  }

  var versions: some View {
    VStack(spacing:9) {
      Button { historyGallery = true } label: {
        HStack(spacing:4) {
          Image(systemName:"text.magnifyingglass")
          Text("Historial de Versiones").font(.system(size:13,weight:.semibold))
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
        Button("Exportar PNG…") { exportPhoto() }.disabled(!canExport).well()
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
