import SwiftUI
import UniformTypeIdentifiers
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
  private var generating:Bool { session.running && session.trainingWorker == nil }
  private var active: [Sample] { generating ? Array(session.samples.suffix(90)) : recent }
  private var live: some View {
    let points = active
    let s = points.last
    return VStack(spacing:10) {
      Card("GPU del Mac","Uso de todo el sistema, incluida la actividad de otras aplicaciones.",symbol:"chart.xyaxis.line") {
        HStack {
          Text(generating ? "Generando" : "En vivo")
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
      if session.flow.checkpoint.kind == "ref2va" || session.flow.checkpoint.miniMaxVideo == true {
        Card("MiniMax H3","Libera buffers de Metal entre etapas y evita guardar pesos para otra toma. Conserva la precisión y los pasos. Se aplica al motor local.",symbol:"memorychip") {
          Toggle("Liberar entre etapas",isOn:Binding(
            get:{ session.flow.h3MemoryEnabled },
            set:{ session.flow.optimizeH3Memory = $0 }
          )).toggleStyle(InspectorSwitch()).disabled(session.running || session.service != nil).well()
          if let device {
            LabeledContent("Metal recomendado",value:number(Double(device.recommendedMaxWorkingSetSize)/1e9))
              .font(.caption).padding(.horizontal,8).help("Tamaño de trabajo recomendado por Metal para la aplicación. No es un límite estricto.")
          }
        }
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
      if let metrics = session.trainingMetrics {
        Card("Entrenamiento LoRA","Memoria del proceso local de entrenamiento.") {
          VStack(spacing:7) {
            Text(session.trainingMessage).font(.caption)
            LabeledContent("Metal",value:number(metrics.metal))
            LabeledContent("Huella",value:number(metrics.footprint))
            LabeledContent("RSS",value:number(metrics.rss))
          }.padding(.vertical,8).well()
        }
      }
      if !session.samples.isEmpty && session.trainingWorker == nil {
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
    }.task(id:generating) {
      recent = []
      guard !generating else { return }
      var index = 0
      while !Task.isCancelled {
        let reading = await Sample.background(index,device:device)
        guard !Task.isCancelled else { return }
        recent.append(reading)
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

  private func export() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = "Intervalos.csv"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try RunMetrics.csv(session.comparisons).write(to:url,atomically:true,encoding:.utf8)
      errorMessage = ""
    } catch { errorMessage = error.localizedDescription }
  }

  @ViewBuilder private func breakdown(_ item:RunMetrics) -> some View {
    if !item.windows.isEmpty {
      Divider()
      Text(item.reconstructed ? "Intervalos del registro" : "Intervalos del motor").font(.headline)
      LabeledContent("Total observado",value:number(item.intervals.reduce(0,+)," s"))
      LabeledContent("Media/paso",value:number(item.measuredMean," s"))
      LabeledContent("Mediana/paso",value:number(item.measuredMedian," s"))
      let pressure = item.windows.reduce(0) { $0 + $1.pressureReadings }
      let elevated = item.windows.reduce(0) { $0 + $1.pressureCount }
      if pressure > 0 {
        LabeledContent("Presión elevada",value:"\(elevated)/\(pressure)")
          .help("Muestras de presión amarilla o roja durante los intervalos de muestreo")
      }
      if item.reconstructed {
        Text("Estimación entre avisos de progreso. La media original puede incluir preparación.").foregroundStyle(.secondary).font(.caption)
      }
      Chart(Array(item.windows.enumerated()),id:\.offset) { i, window in
        BarMark(x:.value("Orden",String(i+1)),y:.value("Segundos",window.duration))
          .foregroundStyle(window.pressureCount > 0 ? Color.orange : Color.blue)
      }.frame(height:82)
      DisclosureGroup("Por paso · \(item.windows.count)") {
        Text("Naranja indica presión elevada durante alguna lectura. GPU, memoria no libre, comprimida y swap corresponden a todo el Mac. Los picos son máximos observados.").font(.caption)
        ForEach(Array(item.windows.enumerated()),id:\.offset) { _, w in
          StepMemoryRow(w:w)
          Divider()
        }
      }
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
        if session.comparisons.contains(where:{ !$0.windows.isEmpty }) {
          Button("Exportar intervalos…") { export() }.well()
            .help("CSV por orden de toma, sin nombres, rutas ni descripciones")
        }
        if loading { ProgressView().controlSize(.small) }
        if !errorMessage.isEmpty { Text(errorMessage).font(.caption) }
      }
      ForEach(Array(session.comparisons.enumerated()),id:\.element.id) { index,item in
        VStack(alignment:.leading,spacing:7) {
          HStack {
            Text("\(index+1) · \(item.name)").lineLimit(1).truncationMode(.middle).bold()
            Spacer()
            Button { session.comparisons.removeAll { $0.id == item.id } } label: {
              Image(systemName:"xmark.circle")
            }.buttonStyle(.plain).help("Quitar de la comparación")
          }
          LabeledContent("Motor",value:number(item.engine," s"))
          LabeledContent("Media del log",value:number(item.average," s"))
          LabeledContent("Mediana del log",value:number(item.median," s"))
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
          LabeledContent("Aumento swap",value:number(item.swapRise))
          breakdown(item)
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

struct StepMemoryRow:View {
  let w:RunMetrics.Window
  private func number(_ value:Double?,_ unit:String = " GB") -> String {
    value.map { String(format:"%.2f",$0) + unit } ?? "—"
  }
  var body:some View {
    VStack(alignment:.leading,spacing:3) {
      let title = w.pass == 0 ? "Paso \(w.step)" : "P\(w.pass) · Paso \(w.step)"
      LabeledContent(title,value:number(w.duration," s")).bold()
      LabeledContent("GPU media",value:number(w.gpu," %"))
      LabeledContent("Pico Metal",value:number(w.peakMetal))
      LabeledContent("Pico RSS",value:number(w.peakRSS))
      LabeledContent("Pico huella",value:number(w.peakFootprint))
      LabeledContent("Mac no libre",value:number(w.peakNonfree))
      LabeledContent("Comprimida",value:number(w.peakCompressed))
      LabeledContent("Aumento swap",value:number(w.swapRise))
      if w.pressureReadings > 0 {
        LabeledContent("Presión alta",value:"\(w.pressureCount)/\(w.pressureReadings)")
      }
    }.font(.caption).padding(.vertical,4)
  }
}
