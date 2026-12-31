import SwiftUI

struct TrainingSwitch:View {
  let name:String
  @Binding var isOn:Bool
  var body:some View {
    HStack {
      Text("Habilitar").font(.system(size:12.5,weight:.semibold))
      Spacer()
      Toggle(name,isOn:$isOn).toggleStyle(.switch).labelsHidden()
        .tint(Color(red:0.99,green:0.37,blue:0.30)).accessibilityLabel(name)
    }.well()
  }
}

struct TrainingAdvanced:View {
  @ObservedObject var session:Session
  private var plan:TrainingPlan { session.training }
  private var layout:TrainingLayers? {
    if plan.model.isEmpty { return TrainingLayers("") }
    guard let base = session.models.first(where:{ $0.file == plan.model }) else { return nil }
    return TrainingLayers(base.version)
  }
  private var scales:[Int] {
    [256,384,512,640,768,896,1024,1280,1536,2048].filter { $0 * $0 < plan.width * plan.height }
  }
  private var seed:some View {
    Card("Semilla","La semilla inicial controla la secuencia aleatoria del entrenamiento. Puedes conservarla para repetir una configuración.") {
      HStack {
        TextField("Semilla",value:$session.training.seed,format:.number.grouping(.never)).textFieldStyle(.plain)
        Divider().frame(height:28)
        Menu {
          Button("Semilla aleatoria") { session.training.seed = Int.random(in:Workflow.seedRange) }
          Button("Usar semilla del lienzo") { session.training.seed = session.flow.seed }
          Button("Copiar semilla") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(String(plan.seed),forType:.string) }
        } label: { Image(systemName:"chevron.down") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Opciones de semilla")
      }.well()
    }
  }

  private func layerSwitch(_ index:Int,_ options:TrainingLayers) -> some View {
    let selected = Set(plan.layers ?? options.groups)
    let enabled = selected.contains(index)
    return VStack(alignment:.leading,spacing:6) {
      Text(TrainingLayers.titles[index]).font(.system(size:10)).padding(.leading,9)
      TrainingSwitch(name:TrainingLayers.titles[index],isOn:Binding(get:{ enabled },set:{ value in
        var items = selected
        if value { items.insert(index) } else { items.remove(index) }
        session.training.layers = items.count == options.groups.count ? nil : items.sorted()
      }))
    }
  }

  private func layerCard(_ options:TrainingLayers) -> some View {
    Card("Capas Entrenables","Elige qué partes del transformador aprenderán del conjunto de datos. Limitar el ajuste puede ayudar a conservar la respuesta del modelo a otras descripciones.") {
      ForEach(options.groups,id:\.self) { index in layerSwitch(index,options) }
      Text("Índices de Capas").font(.system(size:10)).padding(.leading,9)
      TextField(plan.model.isEmpty ? "Todos" : "Todos · 0–\(options.count - 1)",text:$session.training.layerText).textFieldStyle(.plain).well()
      Text("Separa índices con comas o indica intervalos como 0-3, 6. En blanco se usan todos los bloques.")
        .font(.caption).foregroundStyle(.secondary).padding(.horizontal,9)
      if let issue = options.issue(layers:plan.layers,text:plan.layerText) {
        Text(issue).font(.caption).foregroundStyle(.red)
      }
      Button("Restablecer capas") { session.training.layers = nil; session.training.indices = nil }
        .disabled(plan.layers == nil && plan.layerText.isEmpty).controlSize(.small)
    }
  }

  var body:some View {
    Card("Relación de aspecto y Multi-escala","Con la opción desactivada se recorta el centro de cada imagen para ajustarla al tamaño elegido. Al activarla, el entrenador conserva la proporción original y aproxima el número de píxeles. Añade resoluciones menores para estudiar la misma escena a diferentes escalas.") {
      Text("Usar la relación de aspecto de la imagen").font(.system(size:10)).padding(.leading,9)
      TrainingSwitch(name:"Usar la relación de aspecto de la imagen",isOn:$session.training.aspect)
      if plan.aspect && !scales.isEmpty {
        Text("Escalas adicionales").font(.system(size:10)).padding(.leading,9)
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())]) {
          ForEach(scales,id:\.self) { size in
            Toggle("\(size) × \(size)",isOn:Binding(get:{ plan.selectedScales.contains(size) },set:{ value in
              var active = Set(plan.selectedScales)
              if value { active.insert(size) } else { active.remove(size) }
              session.training.scales = active.sorted()
            })).font(.caption)
          }
        }.well()
      }
    }.onChange(of:scales) { choices in
      if let previous = plan.scales { session.training.scales = previous.filter(choices.contains) }
    }
    seed
    if let layout { layerCard(layout) }
  }
}
