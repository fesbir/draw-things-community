import SwiftUI

extension Workspace {
  var moodboard: some View {
    let items = flow.moodboard ?? []
    let report = session.referenceReport(flow)
    return Card("Tablero de referencias",
      "Las referencias guían la generación sin aparecer en el lienzo. Desactiva una imagen o pon su peso a cero para excluirla.",
      accessory:AnyView(Menu {
        sourceOptions(.mood)
      } label: {
        Image(systemName:"plus")
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .frame(width:31,height:31).background(.white,in:RoundedRectangle(cornerRadius:6))
        .accessibilityLabel("Añadir referencia").help("Añadir referencia"))) {
      if let message = report.message {
        Label(message,systemImage:report.warning ? "exclamationmark.triangle" : "info.circle")
          .foregroundStyle(report.warning ? Color.orange : Color.secondary)
          .font(.caption).fixedSize(horizontal:false,vertical:true).padding(.horizontal,6)
      }
      HStack {
        Button("Ver modelos") { session.browseInputs(.board) }
        Spacer(minLength:0)
        Button("Ver Control") { session.browseInputs(.control) }
          .disabled(session.baseVersion == nil)
      }.controlSize(.small).padding(.horizontal,4)
      if items.isEmpty {
        Button {
          if let url = choose("Añadir referencia",[.image]) { receiveImage(url,as:.mood) }
        } label: {
          Label("Elegir imagen…",systemImage:"photo.badge.plus").well()
        }.buttonStyle(.plain)
      }
      ForEach(items) { item in
        MoodRow(session:session,item:item,locate:{ relink(item.url) })
      }
      Text("Arrastra imágenes aquí para añadirlas.")
        .font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity,minHeight:38)
        .overlay(RoundedRectangle(cornerRadius:6).stroke(.secondary,style:StrokeStyle(lineWidth:0.7,dash:[4,3])))
    }.dropDestination(for:URL.self) { urls,_ in
      guard !session.running, !urls.isEmpty,
        urls.allSatisfy({ $0.isFileURL && NSImage(contentsOf:$0) != nil }),
        session.preserveChanges() else { return false }
      session.flow.moodboard = (session.flow.moodboard ?? []) + urls.map { Workflow.Mood(url:$0) }
      return session.record(action:"Referencias añadidas")
    }
  }
}

private struct MoodRow: View {
  @ObservedObject var session:Session
  let item:Workflow.Mood
  let locate:()->Void

  private func edit(_ title:String?,_ apply:(inout Workflow.Mood)->Void) {
    guard var board = session.flow.moodboard, let i = board.firstIndex(where:{ $0.id == item.id }) else { return }
    apply(&board[i])
    session.flow.moodboard = board
    if let title { session.record(action:title) }
  }

  private func shift(_ distance:Int) {
    session.flow.moveMood(item.id,by:distance)
    session.record(action:"Orden de referencias")
  }

  var body:some View {
    let items = session.flow.moodboard ?? []
    let weight = Binding(get:{ item.weight },set:{ value in edit(nil) { $0.weight = value } })
    VStack(spacing:6) {
      HStack(spacing:8) {
        if FileManager.default.isReadableFile(atPath:item.url.path) {
          LayerPreview(layer:Workflow.Layer(url:item.url))
            .frame(width:56,height:56).clipShape(RoundedRectangle(cornerRadius:5))
            .opacity(item.enabled ? 1 : 0.35)
        } else {
          Button("Localizar",action:locate).controlSize(.small)
        }
        VStack(alignment:.leading,spacing:6) {
          Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
            .font(.caption).help(item.url.path)
          HStack(spacing:9) {
            Button { edit("Activar referencia") { $0.enabled.toggle() } } label: {
              Image(systemName:item.enabled ? "eye" : "eye.slash")
            }.help(item.enabled ? "Desactivar referencia" : "Activar referencia")
            Button { shift(-1) } label: { Image(systemName:"arrow.up") }
              .disabled(items.first?.id == item.id).help("Subir referencia")
            Button { shift(1) } label: { Image(systemName:"arrow.down") }
              .disabled(items.last?.id == item.id).help("Bajar referencia")
            Button {
              guard session.preserveChanges() else { return }
              session.flow.moodboard?.removeAll { $0.id == item.id }
              session.record(action:"Referencia retirada")
            } label: { Image(systemName:"trash") }.help("Quitar del tablero")
          }.buttonStyle(.plain)
        }.frame(maxWidth:.infinity,alignment:.leading)
      }
      HStack(spacing:5) {
        Text("Peso").font(.caption)
        Slider(value:weight,in:0...2,step:0.05,onEditingChanged:{ editing in
          if !editing { session.record(action:"Peso de referencia") }
        }).tint(.orange).accessibilityLabel("Peso de " + item.url.lastPathComponent)
        ParameterField(title:"Peso",value:Binding(get:{ item.weight },set:{ value in
          edit("Peso de referencia") { $0.weight = value }
        }),range:0...2).frame(width:53).multilineTextAlignment(.trailing)
      }.disabled(!item.enabled)
    }.padding(.vertical,7).well()
  }
}
