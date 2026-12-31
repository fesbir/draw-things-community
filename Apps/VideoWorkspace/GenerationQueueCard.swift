import SwiftUI

struct GenerationQueueCard: View {
  @ObservedObject var session:Session
  @ViewState private var confirmation:GenerationQueue?
  @ViewState private var removal:QueuedGeneration?
  private var queue:GenerationQueue { session.queue }

  var body: some View {
    Card("Cola de generación","Cada entrada conserva la versión actual y sus semillas. Las referencias deben seguir disponibles en este Mac.",symbol:"list.bullet.rectangle") {
      Button { session.enqueue() } label: {
        Label("Añadir flujo actual",systemImage:"plus").frame(maxWidth:.infinity)
      }.well().disabled(!session.canStart || !session.queueError.isEmpty)
      if !session.queueError.isEmpty {
        Text(session.queueError).font(.caption).foregroundStyle(.red).padding(6)
      } else if queue.jobs.isEmpty {
        Text("Sin tomas pendientes").foregroundStyle(.secondary).font(.caption).padding(.horizontal,9)
      } else {
        ForEach(queue.jobs) { job in row(job) }
        Button { confirmation = queue } label: {
          Label("Iniciar cola (\(queue.remaining))",systemImage:"play.fill").frame(maxWidth:.infinity)
        }.well().disabled(!session.queueAvailable || queue.jobs.contains { session.queueIssue($0) != nil })
      }
    }
    .alert("Confirmar cola",isPresented:Binding(get:{ confirmation != nil },set:{ if !$0 { confirmation = nil } }),presenting:confirmation) { pending in
      Button("Cancelar",role:.cancel) {}
      Button("Generar") { session.startQueue(confirmed:pending) }
    } message: { pending in Text(summary(pending)) }
    .alert("Quitar de la cola",isPresented:Binding(get:{ removal != nil },set:{ if !$0 { removal = nil } }),presenting:removal) { job in
      Button("Cancelar",role:.cancel) {}
      Button("Quitar",role:.destructive) { session.editQueue { $0.jobs.removeAll { $0.id == job.id } } }
    } message: { _ in Text("Se conservarán el proyecto y las tomas ya guardadas.") }
  }

  private func summary(_ pending:GenerationQueue) -> String {
    let images = pending.jobs.reduce(0) { $0 + (session.queueSource($1)?.flow.mode == .still ? $1.remaining : 0) }
    let videos = pending.remaining - images
    var lines = [String]()
    if images > 0 { lines.append("\(images) " + (images == 1 ? "imagen" : "imágenes")) }
    if videos > 0 { lines.append("\(videos) " + (videos == 1 ? "video" : "videos")) }
    var text = lines.joined(separator:" y ") + ". Se procesarán en orden en este Mac."
    if pending.jobs.contains(where:{ $0.inFlight }) {
      text += "\n\nSe reintentará cada toma interrumpida. Revisa el historial antes de continuar para evitar duplicados."
    }
    return text
  }

  private func row(_ job:QueuedGeneration) -> some View {
    let source = session.queueSource(job)
    let issue = session.queueIssue(job)
    return VStack(alignment:.leading,spacing:6) {
      HStack(spacing:5) {
        Button { if let source { session.open(source) } } label: {
          Text(source?.flow.name ?? "Versión ausente").lineLimit(1).truncationMode(.middle)
            .font(.system(size:12,weight:.semibold))
        }.buttonStyle(.plain).help("Abrir versión").disabled(source == nil || session.trash.contains(source?.flow.id.uuidString ?? ""))
        Spacer(minLength:0)
        Text("\(job.results.count)/\(job.seeds.count)").monospacedDigit().font(.caption)
        Menu {
          Button("Subir") { session.editQueue { $0.move(job.id,by:-1) } }.disabled(queue.jobs.first?.id == job.id)
          Button("Bajar") { session.editQueue { $0.move(job.id,by:1) } }.disabled(queue.jobs.last?.id == job.id)
          Divider()
          Button("Quitar…",role:.destructive) { removal = job }
        } label: { Image(systemName:"ellipsis").frame(width:20,height:18) }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Opciones del lote")
      }
      if let flow = source?.flow {
        Text(flow.checkpoint.name).lineLimit(2).font(.caption).foregroundStyle(.secondary)
        Text("\(flow.mode.rawValue) · \(flow.width) × \(flow.height)").font(.caption)
        DisclosureGroup("Semillas pendientes") {
          Text(job.seeds.dropFirst(job.results.count).map(String.init).joined(separator:", "))
            .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
        }.font(.caption)
      }
      if job.inFlight {
        Text(session.processingQueue ? "En curso" : "Toma interrumpida · Revisa el historial").font(.caption).foregroundStyle(.orange)
      }
      if let issue { Text(issue).font(.caption).foregroundStyle(.red) }
    }.padding(.vertical,5).well()
  }
}
