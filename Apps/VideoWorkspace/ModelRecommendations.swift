import DrawThingsCLILib
import SwiftUI

struct ModelRecommendations: View {
  @ObservedObject var session: Session
  @ViewState private var recommendation: DrawThingsCLI.WorkspaceRecommendation?
  @ViewState private var loaded = false
  @ViewState private var keepTurbo = true
  @Binding var showing: Bool
  @ViewState private var includeNegative = false
  private var flow: Workflow { session.flow }

  var body: some View {
    VStack(alignment:.leading,spacing:6) {
      Button("Probar configuración recomendada  →") {
        includeNegative = false
        keepTurbo = true
        loaded = false
        recommendation = nil
        showing = true
      }.popover(isPresented:$showing,arrowEdge:.trailing) {
        VStack(alignment:.leading,spacing:10) {
          Text("Configuración recomendada").font(.headline)
          Text(flow.checkpoint.name).foregroundStyle(.secondary)
          if !loaded { ProgressView().controlSize(.small) }
          else if let value = recommendation {
            let validSize = ImageSize(value.width,value.height).valid
            let validFrames = flow.mode != .still && flow.frameChoices.contains(value.frames)
            let validSampler = Workflow.samplers.indices.contains(value.sampler)
            let validSteps = (1...100).contains(value.steps)
            let turboConflict = validSteps && flow.turbo && flow.checkpoint.kind == "ref2va" && value.steps != 8
            let proposedSteps = turboConflict && keepTurbo ? 8 : value.steps
            let validShift = (0...30).contains(value.shift)
            let validGuide = (0...50).contains(value.guidance) && flow.checkpoint.kind != "avatar"
            Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:7) {
              GridRow { Text("Parámetro"); Text("Actual"); Text("Propuesta") }.font(.caption.bold())
              if validSize { row("Tamaño","\(flow.width) × \(flow.height)","\(value.width) × \(value.height)") }
              if validFrames { row("Cuadros",String(flow.frames),String(value.frames)) }
              if validSteps { row("Pasos",String(flow.steps),String(proposedSteps)) }
              if validGuide { row("Guía",number(flow.guidance),number(value.guidance)) }
              if validSampler {
                row("Muestreador",flow.sampler.flatMap { Workflow.samplers.indices.contains($0) ? Workflow.samplers[$0] : nil } ?? "Modelo",Workflow.samplers[value.sampler])
              }
              if let mode = Workflow.NoiseMode(rawValue:value.seedMode) {
                row("Ruido",flow.effectiveNoiseMode?.label ?? "Modelo",mode.label)
              }
              if validShift { row("Desplazamiento",number(flow.shift),number(value.shift)) }
              row("Según resolución",flow.dynamicShift.map { $0 ? "Sí" : "No" } ?? "Modelo",value.dynamicShift ? "Sí" : "No")
            }.frame(maxWidth:.infinity,alignment:.leading).padding(12).background(.white,in:RoundedRectangle(cornerRadius:9))
            if turboConflict {
              Toggle("Conservar Turbo y sus 8 pasos",isOn:$keepTurbo)
              Text("El motor propone \(value.steps) pasos. Desmarca esta opción para aplicarlos y desactivar Turbo.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            if let negative = value.negative, !negative.isEmpty {
              Toggle("Sustituir descripción negativa",isOn:$includeNegative)
              ScrollView { Text(negative).font(.caption).textSelection(.enabled) }.frame(maxHeight:60)
            }
            Text("El motor consulta las recomendaciones locales y sus valores predeterminados. Solo se aplican los ajustes mostrados. Se conservan la semilla y las referencias.")
              .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
              Spacer()
              Button("Cancelar") { showing = false }.keyboardShortcut(.cancelAction)
              Button("Aplicar") {
                var next = flow
                if validSize { next.width = value.width; next.height = value.height }
                if validFrames { next.frames = value.frames }
                if validSteps { next.steps = proposedSteps }
                if turboConflict && !keepTurbo {
                  next.updateAdapter(control:false,replacing:Workflow.turboFile,with:nil)
                }
                if validSampler { next.sampler = value.sampler }
                next.effectiveNoiseMode = Workflow.NoiseMode(rawValue:value.seedMode)
                if validShift { next.shift = value.shift }
                if validGuide { next.guidance = value.guidance }
                next.dynamicShift = value.dynamicShift
                if includeNegative, let negative = value.negative { next.negative = negative }
                guard session.record() else { return }
                session.flow = next
                session.record(action:"Configuración recomendada")
                showing = false
              }.keyboardShortcut(.defaultAction)
            }
          } else {
            Text("No hay una ficha local para este modelo. Actualiza el catálogo y vuelve a intentarlo.")
          }
        }.font(.body).padding(16).frame(width:380)
          .background(Color(red:0.955,green:0.96,blue:0.97))
          .onAppear {
            keepTurbo = true
            includeNegative = false
            recommendation = DrawThingsCLI.workspaceRecommendation(file:flow.model,directory:flow.models,
              loras:Array(flow.adapterWeights(control:false).keys))
            loaded = true
          }
      }
      if flow.checkpoint.kind == "ref2va" {
        Button("Perfil I · 4 bits · 768 × 1408 · 56 cuadros  →") {
          guard let model = session.installed.first(where:{ $0.file == Checkpoint.initial.file }),
            session.record() else { return }
          var next = flow
          next.select(model)
          next.width = 768
          next.height = 1408
          next.seed = 1503
          next.guidance = 1
          session.flow = next
          session.record(action:"Perfil I")
        }.disabled(!session.installed.contains(where:{ $0.file == Checkpoint.initial.file }))
      }
    }.buttonStyle(.plain).font(.caption).padding(.leading,9).padding(.bottom,5)
  }
  private func number(_ value: Double?) -> String {
    value?.formatted(.number.precision(.fractionLength(0...4))) ?? "Modelo"
  }
  private func row(_ label: String,_ current: String,_ suggested: String) -> some View {
    GridRow {
      Text(label)
      Text(current).foregroundStyle(.secondary)
      Text(suggested).fontWeight(current == suggested ? .regular : .medium)
    }.font(.caption)
  }
}

struct ScheduleCard: View {
  @ObservedObject var session: Session
  var body: some View {
    Card("Desplazamiento","Ajusta la distribución de los pasos de muestreo en los modelos compatibles. El modo automático usa los valores del modelo.") {
      Toggle("Desplazamiento manual",isOn:Binding(get:{ session.flow.shift != nil },set:{ enabled in
        if enabled {
          session.flow.shift = DrawThingsCLI.workspaceRecommendation(file:session.flow.model,
            directory:session.flow.models,loras:Array(session.flow.adapterWeights(control:false).keys))?.shift ?? 1
        } else { session.flow.shift = nil }
      })).well()
      if session.flow.shift != nil {
        HStack {
          Slider(value:Binding(get:{ session.flow.shift ?? 1 },set:{ session.flow.shift = $0 }),in:0...30,step:0.05)
            .accessibilityLabel("Desplazamiento")
          Text((session.flow.shift ?? 1).formatted(.number.precision(.fractionLength(0...3)))).monospacedDigit()
        }.well()
      }
      Text("Ajustar según resolución").font(.caption).padding(.horizontal,8)
      Picker("Ajustar según resolución",selection:$session.flow.dynamicShift) {
        Text("Modelo").tag(nil as Bool?)
        Text("Sí").tag(Optional(true))
        Text("No").tag(Optional(false))
      }.labelsHidden().pickerStyle(.segmented).well()
    }
  }
}
