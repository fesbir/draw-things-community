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
        Image(systemName:"externaldrive").tag(1).help("Configuraciones")
        Image(systemName:"cup.and.saucer").tag(2).help("Resultados")
      }.labelsHidden().pickerStyle(.segmented)
      let rows = session.history.filter { historyFilter == 0 || ($0.output != nil) == (historyFilter == 2) }
      if rows.isEmpty { Label("Sin versiones",systemImage:"clock").well() }
      ForEach(rows) { rev in
        Button {
          session.record()
          session.restore(rev.flow,result:rev.output)
        } label: {
          VStack(alignment:.leading) {
            Label(rev.flow.name,systemImage:rev.output == nil ? "doc" : "photo").lineLimit(1)
            Text(rev.date.formatted(date:.abbreviated,time:.standard)).font(.caption)
          }.well()
        }.buttonStyle(.plain)
      }
    }
  }

  var layers: some View {
    Card("Capas de imagen","La imagen base y las capas visibles se combinan al tamaño del lienzo para exportar o enviar al motor.") {
      Button("Añadir imagen…") {
        if let url = choose("Capa",[.image]) {
          if flow.image == nil { session.setImage(url) }
          else {
            session.record()
            session.flow.layers = (flow.layers ?? []) + [Workflow.Layer(url:url)]
            session.showingResult = false
          }
        }
      }.well()
      ForEach((flow.layers ?? []).reversed().map { $0 }) { layer in
        VStack {
          Text(layer.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
          HStack {
            icon(layer.visible ? "eye" : "eye.slash","Visibilidad") { edit(layer) { $0.visible.toggle() } }
            Slider(value: Binding(get: { layer.opacity },set: { value in edit(layer) { $0.opacity = value } }),
              in:0...1,onEditingChanged: { if $0 { session.record() } })
            icon("trash","Quitar capa") {
              session.record()
              session.flow.layers?.removeAll { $0.id == layer.id }
            }
          }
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

  func edit(_ layer: Workflow.Layer, change: (inout Workflow.Layer) -> Void) {
    guard let i = flow.layers?.firstIndex(where: { $0.id == layer.id }) else { return }
    change(&session.flow.layers![i])
    session.showingResult = false
  }
}
