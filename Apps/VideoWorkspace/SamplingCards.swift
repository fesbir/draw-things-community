import SwiftUI
import AppKit

struct SeedButton: View {
  @Binding var flow: Workflow
  @ViewState private var editing = false
  var expanded = false
  private var label: String { String(flow.seed) }
  var body: some View {
    Button {
      flow.seed = Int.random(in:Workflow.seedRange)
    } label: {
      HStack(spacing:6) {
        if expanded {
          Text(label).monospacedDigit()
          Spacer()
        }
        Image(systemName:"dice").font(.system(size:14))
      }.padding(.horizontal,expanded ? 9 : 0)
        .frame(width:expanded ? nil : 40,height:31)
        .background(.white,in:RoundedRectangle(cornerRadius:expanded ? 6 : 16))
        .overlay(RoundedRectangle(cornerRadius:expanded ? 6 : 16).stroke(.black.opacity(expanded ? 0 : 0.12)))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel("Semilla aleatoria").accessibilityValue(label)
      .help("Semilla \(label). Pulsa para cambiarla o haz clic derecho para editarla.")
      .contextMenu {
        Button("Editar semilla…") { editing = true }
        Button("Copiar semilla") {
          let board = NSPasteboard.general
          board.clearContents()
          board.setString(label,forType:.string)
        }
      }.sheet(isPresented:$editing) { SeedEditor(seed:$flow.seed) }
  }
}

private struct SeedEditor: View {
  @Binding var seed: Int
  @ViewState private var text = ""
  @Environment(\.dismiss) private var dismiss
  @FocusState private var focused: Bool
  private var number: UInt32? { UInt32(text.trimmingCharacters(in:.whitespacesAndNewlines)) }
  var body: some View {
    VStack(alignment:.leading,spacing:12) {
      Text("Editar semilla").font(.headline)
      TextField("Semilla",text:$text).monospacedDigit().focused($focused)
      Text("Introduce un número entero de 0 a 4294967295.").font(.caption)
        .foregroundColor(number == nil ? .red : .secondary)
      HStack {
        Spacer()
        Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Aplicar") {
          guard let number else { return }
          seed = Int(number)
          dismiss()
        }.keyboardShortcut(.defaultAction).disabled(number == nil)
      }
    }.frame(width:290).padding(20).onAppear { text = String(seed); focused = true }
  }
}

struct SamplingCards: View {
  @Binding var flow: Workflow
  @ViewState private var editing = false
  private var guide: Binding<Double> {
    Binding(get:{ flow.guidance ?? 1 },set:{ flow.guidance = ($0 * 10).rounded()/10 })
  }

  private func menu<Options: View>(_ title: String, _ label: String,
                                    @ViewBuilder options: () -> Options) -> some View {
    Menu(content:options,label:{ Text(label).lineLimit(1) })
      .menuStyle(.borderlessButton).menuIndicator(.hidden)
      .frame(maxWidth:.infinity,alignment:.leading)
      .overlay(alignment:.trailing) { Image(systemName:"chevron.down").font(.caption).allowsHitTesting(false) }
      .well().accessibilityLabel(title + " · " + label)
  }

  private var seed: some View {
    Card("Semilla","La semilla fija el ruido inicial. Pulsa el dado para probar otra o el lápiz para introducir un valor. Conserva el modo de ruido para repetir un resultado.") {
      HStack(spacing:5) {
        SeedButton(flow:$flow,expanded:true)
        Button { editing = true } label: {
          Image(systemName:"pencil").frame(width:31,height:31).background(.white,in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain).accessibilityLabel("Editar semilla").help("Editar semilla")
      }.sheet(isPresented:$editing) { SeedEditor(seed:$flow.seed) }
      menu("Modo de semilla",flow.effectiveNoiseMode?.label ?? "Según el modelo") {
        Button("Según el modelo") { flow.effectiveNoiseMode = nil }
        Divider()
        ForEach(Workflow.NoiseMode.allCases,id:\.self) { mode in
          Button(mode.label) { flow.effectiveNoiseMode = mode }
        }
      }
      if (flow.repetitions ?? 1) > 1 {
        menu("Secuencia del lote",flow.sequence.label) {
          ForEach(Workflow.SeedSequence.allCases,id:\.self) { sequence in
            Button(sequence.label) { flow.seedSequence = sequence }
          }
        }
        let values = flow.plannedSeeds.map(String.init).joined(separator:", ")
        Text(values).lineLimit(2).help(values).font(.caption).monospacedDigit()
          .foregroundStyle(.secondary).padding(.horizontal,9)
      }
    }
  }

  private var steps: some View {
    Card("Pasos","Cada paso refina la imagen. Aumentar los pasos alarga la generación. Algunos modelos y LoRA están entrenados para un número concreto de pasos.") {
      VStack(spacing:3) {
        Stepper("Pasos   \(flow.steps)",value:$flow.steps,in:1...100).controlSize(.small)
        CoralSlider(value:Binding(get:{ Double(flow.steps) },set:{ flow.steps = Int($0.rounded()) }),range:1...100)
          .accessibilityLabel("Pasos").accessibilityValue(String(flow.steps))
          .accessibilityAdjustableAction { flow.steps = min(100,max(1,flow.steps + ($0 == .increment ? 1 : -1))) }
      }.padding(.horizontal,9).padding(.bottom,5)
      if flow.turbo && flow.checkpoint.kind == "ref2va" && flow.steps != 8 {
        Button("Restablecer 8 pasos para Turbo") { flow.steps = 8 }
          .buttonStyle(.plain).foregroundStyle(.orange).font(.caption).padding(.leading,9)
      }
    }
  }

  private var sampler: some View {
    let label = flow.sampler.flatMap { Workflow.samplers.indices.contains($0) ? Workflow.samplers[$0] : nil }
    return Card("Muestreador","El algoritmo de muestreo determina cómo se elimina el ruido en cada paso. Usa el ajuste del modelo para seguir su configuración predeterminada.") {
      menu("Muestreador",label ?? "Según el modelo") {
        Button("Según el modelo") { flow.sampler = nil }
        Divider()
        ForEach(Workflow.samplers.indices,id:\.self) { index in
          Button(Workflow.samplers[index]) { flow.sampler = index }
        }
      }
    }
  }

  private var guidance: some View {
    Card("Guía de texto","La escala de guía controla la influencia de la descripción. Los valores altos pueden producir colores saturados y pérdida de detalle.") {
      Toggle(isOn:Binding(get:{ flow.guidance != nil },set:{ flow.guidance = $0 ? 1 : nil })) {
        Text(flow.guidance == nil ? "Según el modelo" : "Guía manual").frame(maxWidth:.infinity,alignment:.leading)
      }.toggleStyle(InspectorSwitch()).well()
      if let value = flow.guidance {
        VStack(spacing:3) {
          Stepper("Guía   \(value.formatted())",value:guide,in:0...50,step:0.1).controlSize(.small)
          CoralSlider(value:guide,range:0...50).accessibilityLabel("Guía de texto")
            .accessibilityValue(value.formatted())
            .accessibilityAdjustableAction { guide.wrappedValue = min(50,max(0,value + ($0 == .increment ? 0.1 : -0.1))) }
        }.padding(.horizontal,9).padding(.bottom,5)
      }
    }
  }

  var body: some View {
    Group {
      seed
      steps
      sampler
      if flow.checkpoint.kind != "avatar" { guidance }
    }
  }
}

private protocol SamplingFields:View {
  var flow:Workflow { get nonmutating set }
}

private extension SamplingFields {
  func field<T>(_ path:WritableKeyPath<EngineOptions,T?>, _ fallback:T) -> Binding<T> {
    Binding(get:{ flow.extras?[keyPath:path] ?? fallback },set:{ value in
      var options = flow.extras ?? EngineOptions()
      options[keyPath:path] = value
      flow.extras = options
    })
  }

  func integer(_ title:String,_ value:Binding<UInt32>,_ bounds:ClosedRange<UInt32>) -> some View {
    let numeric = Binding<Double>(get:{ Double(value.wrappedValue) },
      set:{ value.wrappedValue = UInt32($0.rounded()) })
    return parameter(title,numeric,Double(bounds.lowerBound)...Double(bounds.upperBound),step:1)
  }

  func parameter(_ title:String,_ value:Binding<Double>,_ bounds:ClosedRange<Double>,
                         step:Double = 0.01,percent:Bool = false) -> some View {
    let slider = Binding<Double>(get:{ value.wrappedValue },set:{ raw in
      value.wrappedValue = min(bounds.upperBound,max(bounds.lowerBound,(raw/step).rounded()*step))
    })
    return VStack(spacing:3) {
      HStack {
        Text(title).font(.system(size:12))
        Spacer(minLength:3)
        ParameterField(title:title,value:value,range:bounds,percent:percent)
          .id(flow.id).frame(width:56).textFieldStyle(.plain)
          .multilineTextAlignment(.trailing).font(.caption).monospacedDigit()
        Stepper(title,value:slider,in:bounds,step:step).labelsHidden().controlSize(.small)
      }
      CoralSlider(value:slider,range:bounds).accessibilityLabel(title)
        .accessibilityAdjustableAction { slider.wrappedValue += $0 == .increment ? step : -step }
    }.padding(.horizontal,9).padding(.vertical,3)
  }

}

struct ModelSamplingCard:SamplingFields {
  @Binding var flow:Workflow
  let family:ModelSampling

  private var reset:some View {
    Button("Usar ajustes del modelo") { family.reset(&flow) }
      .font(.caption).buttonStyle(.link).padding(.leading,9)
  }

  var body:some View {
    switch family {
    case .cascade:
      Card("Stable Cascade · Etapa B","La etapa C define la composición. La etapa B añade detalle. El desplazamiento redistribuye los pasos entre niveles de ruido.") {
        integer("Pasos",field(\.stage2Steps,10),1...150)
        parameter("Guía de texto",field(\.stage2Guidance,1),0...25,step:0.1)
        parameter("Desplazamiento",field(\.stage2Shift,1),0.1...5)
        reset
      }
    case .kandinsky:
      Card("Kandinsky · Etapa previa","Antes de crear la imagen, Kandinsky interpreta la descripción. Ajusta los pasos de esta etapa y la influencia de CLIP.") {
        integer("Pasos",field(\.imagePriorSteps,5),3...60)
        parameter("Peso de CLIP",field(\.clipWeight,1),0...1,percent:true)
        Toggle("Descripción negativa",isOn:field(\.negativePromptForImagePrior,true))
          .toggleStyle(InspectorSwitch()).well()
        reset
      }
    case .svd:
      Card("Stable Video Diffusion","La escala de movimiento orienta la animación. El ruido modifica la imagen de referencia. La guía inicial controla el primer cuadro.") {
        integer("Movimiento",field(\.motionScale,127),0...255)
        parameter("Ruido de referencia",field(\.guidingFrameNoise,0.02),0...1,step:0.001,percent:true)
        parameter("Guía inicial",field(\.startFrameGuidance,1),0...25,step:0.1)
        reset
      }
    }
  }
}

struct AccelerationCards:SamplingFields {
  @Binding var flow:Workflow
  let version:String
  let cache:Bool

  private func count(_ title:String,_ key:WritableKeyPath<EngineOptions,Int32?>,
                     _ fallback:Int32,_ bounds:ClosedRange<Int32>) -> some View {
    let value = field(key,fallback)
    let numeric = Binding<Double>(get:{ Double(value.wrappedValue) },set:{ value.wrappedValue = Int32($0.rounded()) })
    return parameter(title,numeric,Double(bounds.lowerBound)...Double(bounds.upperBound),step:1)
  }

  private var cacheCard:some View {
    let enabled = field(\.teaCache,false)
    let end = field(\.teaCacheEnd,-1)
    let options = flow.extras ?? EngineOptions()
    let steps = Int32(flow.steps)
    let first = options.teaCacheStart ?? 5
    let h3 = version == "minimaxH3"
    return Card(h3 ? "First Block Cache" : "TeaCache",h3
      ? "Reutiliza cálculos si el primer bloque cambia poco. Se comprueban el audio y el vídeo por separado. Un umbral alto puede reducir el detalle."
      : "Reutiliza cálculos entre pasos similares. Un umbral alto permite más reutilización y puede cambiar el resultado.") {
      Toggle("Reutilizar cálculos",isOn:enabled).toggleStyle(InspectorSwitch()).well()
      if enabled.wrappedValue {
        parameter("Umbral",field(\.teaCacheThreshold,0.06),0...1,step:0.001)
        count("Inicio",\.teaCacheStart,5,0...max(steps,first))
        Toggle("Hasta el final",isOn:Binding(get:{ end.wrappedValue < 0 },set:{
          end.wrappedValue = $0 ? -1 : max(0,steps-1)
        })).toggleStyle(InspectorSwitch()).well()
        if end.wrappedValue >= 0 { count("Fin",\.teaCacheEnd,steps,0...max(steps,end.wrappedValue)) }
        count("Máx. de saltos",\.teaCacheMaxSkipSteps,3,1...max(3,steps,options.teaCacheMaxSkipSteps ?? 3))
        if first >= steps || (end.wrappedValue >= 0 && end.wrappedValue < first) {
          Text("Revisa el intervalo para los \(flow.steps) pasos de esta toma.").font(.caption).foregroundStyle(.orange)
        } else if options.teaCacheThreshold == 0 || options.teaCacheMaxSkipSteps == 0 {
          Text("Con el umbral o el máximo de saltos a cero no se reutilizan cálculos.").font(.caption).foregroundStyle(.orange)
        }
      }
    }
  }

  private var sol:some View {
    let enabled = field(\.usesSolAttention,false)
    let first = flow.extras?.solAttentionStart ?? 2
    return Card("Sol Attention","Aproxima la atención de los tokens de vídeo a partir del paso indicado. Requiere Metal Flash Attention. Tau ajusta el umbral de aproximación.") {
      Toggle("Aproximar atención",isOn:enabled).toggleStyle(InspectorSwitch()).well()
      if enabled.wrappedValue {
        count("Inicio",\.solAttentionStart,2,0...max(2,Int32(flow.steps),first))
        parameter("Tau",field(\.solAttentionTau,0.5),0...4)
        if first >= flow.steps {
          Text("El inicio queda fuera de los pasos de la toma.").font(.caption).foregroundStyle(.orange)
        }
      }
    }
  }

  private var causal:some View {
    let size = field(\.causalInference,0)
    let pad = field(\.causalInferencePad,0)
    let frames = Int32(max(1,(flow.frames-1)/4+1))
    return Card("Inferencia causal","Divide la atención temporal de Wan en bloques de cuadros latentes. El contexto amplía la información disponible en cada bloque.") {
      Toggle("Dividir en bloques",isOn:Binding(get:{ size.wrappedValue > 0 },set:{
        size.wrappedValue = $0 ? 3 : 0
      })).toggleStyle(InspectorSwitch()).well()
      if size.wrappedValue > 0 {
        count("Bloque",\.causalInference,3,1...max(3,frames,size.wrappedValue))
        count("Contexto",\.causalInferencePad,0,0...max(frames,pad.wrappedValue))
        if size.wrappedValue + pad.wrappedValue >= frames {
          Text("El bloque y el contexto cubren los cuadros previstos. Sin referencias adicionales no se dividirá la secuencia.").font(.caption).foregroundStyle(.orange)
        }
      }
    }
  }

  var body:some View {
    if cache { cacheCard }
    if version == "minimaxH3" { sol }
    if ["wan21_1_3b","wan21_14b","wan22_5b"].contains(version) { causal }
  }
}
