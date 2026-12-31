import SwiftUI
import Charts
import Metal
import WorkspaceTelemetry

struct PerformancePanel: View {
  @ObservedObject var session: Session
  @ViewState private var mode = 0
  @ViewState private var recent: [Sample] = []
  @ViewState private var errorMessage = ""
  @ViewState private var loading = false
  private let device = MTLCreateSystemDefaultDevice()

  private func number(_ value:Double?,_ unit:String = " GB") -> String {
    value.map { String(format:"%.2f",$0) + unit } ?? "—"
  }
  private func pressure(_ code:Int32?) -> String {
    switch code { case 1: return "Normal"; case 2: return "Amarilla"; case 4: return "Roja"; default: return "—" }
  }
  private var active: [Sample] { session.running ? Array(session.samples.suffix(90)) : recent }
  private var live: some View {
    let points = active
    let s = points.last
    return VStack(spacing:10) {
      Card("GPU del Mac","Uso de todo el sistema, incluida la actividad de otras aplicaciones.",symbol:"chart.xyaxis.line") {
        HStack {
          Text(session.running ? "Generando" : "En vivo")
          Spacer()
          Text(s?.gpu.map { "\($0) %" } ?? "—").font(.headline)
        }.well()
        Chart(points) { point in
          if let gpu = point.gpu {
            LineMark(x:.value("Muestra",point.id),y:.value("GPU",gpu)).foregroundStyle(.blue)
            PointMark(x:.value("Muestra",point.id),y:.value("GPU",gpu)).symbolSize(7).foregroundStyle(.blue)
          }
        }.chartYScale(domain:0...100).chartXAxis(.hidden).frame(height:78).padding(.horizontal,6)
      }
      Card("Memoria unificada","La memoria no libre incluye cachés. Las cifras del proceso y Metal se solapan. No deben sumarse.",symbol:"memorychip") {
        VStack(spacing:8) {
          LabeledContent("No libre",value:number(s?.nonfree))
          LabeledContent("Capacidad",value:number(Double(ProcessInfo.processInfo.physicalMemory)/1e9))
          LabeledContent("Comprimida",value:number(s?.compressed))
          LabeledContent("Swap del Mac",value:number(s?.swap))
          LabeledContent("Presión",value:pressure(s?.pressure))
            .foregroundStyle(s?.pressure == 4 ? Color.red : s?.pressure == 2 ? Color.orange : .primary)
          Divider()
          LabeledContent("Metal · app",value:number(s?.metal))
          LabeledContent("Huella · app",value:number(s?.footprint))
          LabeledContent("RSS · app",value:number(s?.rss))
        }.padding(.vertical,9).well()
      }
      if let server = session.service {
        Card("Servidor " + server.transport.rawValue,"Memoria del proceso del motor. Los intervalos corresponden a pasos consecutivos de una misma pasada.",symbol:"network") {
          if let metrics = server.metrics {
            VStack(spacing:7) {
              LabeledContent("Metal",value:number(metrics.metal))
              LabeledContent("Huella",value:number(metrics.footprint))
              LabeledContent("RSS",value:number(metrics.rss))
              Divider()
              Text(metrics.active ? "Generación en curso" : "En espera")
              if metrics.pass > 0 {
                Text("Pasada \(metrics.pass) · Paso \(metrics.step)")
                intervalView(metrics.intervals)
              }
            }.padding(.vertical,9).well()
          } else { Text("Esperando mediciones…").well() }
        }
      }
      if !session.samples.isEmpty {
        Card(session.running ? "Toma en curso" : "Última toma","Máximos registrados cada segundo. Los intervalos se calculan entre avisos consecutivos de la misma pasada.") {
          VStack(spacing:7) {
            LabeledContent("Pico Metal",value:number(session.samples.compactMap(\.metal).max()))
            LabeledContent("Pico huella",value:number(session.samples.compactMap(\.footprint).max()))
            LabeledContent("Pico RSS",value:number(session.samples.compactMap(\.rss).max()))
            if session.running {
              ProgressView(value:Double(min(session.step,session.flow.steps)),total:Double(session.flow.steps))
              Text(session.status)
            }
            intervalView(session.intervals)
          }.padding(.vertical,8).well()
        }
      }
      if let folder = session.folder {
        Button("Ver toma y mediciones") { NSWorkspace.shared.open(folder) }.well()
      }
    }.task(id:session.running) {
      recent = []
      guard !session.running else { return }
      var index = 0
      while !Task.isCancelled {
        recent.append(Sample.read(index,device:device))
        if recent.count > 90 { recent.removeFirst() }
        index += 1
        try? await Task.sleep(nanoseconds:1_000_000_000)
      }
    }
  }

  @ViewBuilder private func intervalView(_ times:[Double]) -> some View {
    if let last = times.last {
      LabeledContent("Último intervalo",value:number(last," s"))
      LabeledContent("Promedio",value:number(times.reduce(0,+)/Double(times.count)," s"))
      Chart(Array(times.enumerated()),id:\.offset) { item in
        BarMark(x:.value("Intervalo",item.offset+1),y:.value("Segundos",item.element))
          .foregroundStyle(.blue)
      }.frame(height:85)
    }
  }

  private func load(_ folders:[URL]) {
    guard !loading, !folders.isEmpty else { return }
    loading = true
    errorMessage = ""
    Task { @MainActor in
      let summaries = await Task.detached(priority:.utility) {
        folders.compactMap { try? RunMetrics.read($0) }
      }.value
      for item in summaries {
        session.comparisons.removeAll { $0.id == item.id }
        session.comparisons.append(item)
      }
      if summaries.count != folders.count {
        errorMessage = "Sin medidas válidas en \(folders.count-summaries.count) carpeta(s)."
      }
      loading = false
    }
  }

  private var comparisons: some View {
    VStack(spacing:10) {
      Card("Comparar tomas","Selecciona una o varias carpetas con medidas.csv. Los tiempos del motor proceden de motor.log. Las mediciones se leen localmente.") {
        Button("Seleccionar carpetas…") {
          let panel = NSOpenPanel()
          panel.canChooseDirectories = true
          panel.canChooseFiles = false
          panel.allowsMultipleSelection = true
          if panel.runModal() == .OK { load(panel.urls) }
        }.well().disabled(loading)
        if let folder = session.folder, !session.running {
          Button("Añadir toma actual") { load([folder]) }.well().disabled(loading)
        }
        if loading { ProgressView().controlSize(.small) }
        if !errorMessage.isEmpty { Text(errorMessage).font(.caption) }
      }
      ForEach(session.comparisons) { item in
        VStack(alignment:.leading,spacing:7) {
          HStack {
            Text(item.name).lineLimit(1).truncationMode(.middle).bold()
            Spacer()
            Button { session.comparisons.removeAll { $0.id == item.id } } label: {
              Image(systemName:"xmark.circle")
            }.buttonStyle(.plain).help("Quitar de la comparación")
          }
          LabeledContent("Motor",value:number(item.engine," s"))
          LabeledContent("Media/paso",value:number(item.average," s"))
          LabeledContent("Mediana/paso",value:number(item.median," s"))
          LabeledContent("GPU media",value:number(item.gpu," %"))
          if let ref = session.comparisons.first, item.id != ref.id,
             let base = ref.engine, base > 0, let value = item.engine {
            LabeledContent("Tiempo vs. 1.ª",value:number(value/base,"×"))
          }
          Divider()
          LabeledContent("Pico Metal",value:number(item.peakMetal))
          LabeledContent("Pico RSS",value:number(item.peakRSS))
          LabeledContent("Pico huella",value:number(item.peakFootprint))
          LabeledContent("No libre máx.",value:number(item.peakNonfree))
          LabeledContent("Pico swap",value:number(item.peakSwap))
          LabeledContent("Presión máx.",value:pressure(item.pressure.flatMap { Int32(exactly:$0) }))
          intervalView(item.intervals)
          Text("\(item.count) muestras · " + number(item.elapsed," s")).font(.caption).foregroundStyle(.secondary)
        }.padding(10).background(Color.white,in:RoundedRectangle(cornerRadius:10))
      }
    }
  }

  var body: some View {
    VStack(spacing:10) {
      Picker("Mediciones",selection:$mode) {
        Text("En vivo").tag(0)
        Text("Comparar").tag(1)
      }.pickerStyle(.segmented).labelsHidden()
      if mode == 0 { live } else { comparisons }
    }.font(.system(size:11.5)).monospacedDigit()
  }
}
