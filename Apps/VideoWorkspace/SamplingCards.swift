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
