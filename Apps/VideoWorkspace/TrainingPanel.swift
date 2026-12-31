import SwiftUI

struct TrainingPanel: View {
  @ObservedObject var session:Session
  @AppStorage("WorkspaceLoRAPlans") private var saved = Data()
  @ViewState private var confirm = false
  @ViewState private var advanced = false
  @ViewState private var remove = false
  private var plan:TrainingPlan { session.training }
  private var plans:[TrainingPlan] { (try? JSONDecoder().decode([TrainingPlan].self,from:saved)) ?? [] }
  private var eligible:[CatalogModel] {
    session.models.filter(TrainingPlan.supports).sorted {
      let lhs = session.components.bytes[$0.file] != nil, rhs = session.components.bytes[$1.file] != nil
      return lhs == rhs ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : lhs
    }
  }
  private func integer(_ title:String,_ key:WritableKeyPath<TrainingPlan,Int>) -> some View {
    HStack {
      Text(title)
      Spacer()
      TextField(title,value:$session.training[dynamicMember:key],format:.number.grouping(.never))
        .textFieldStyle(.plain).multilineTextAlignment(.trailing).frame(width:92)
    }.well()
  }
  private func decimal(_ title:String,_ key:WritableKeyPath<TrainingPlan,Double>) -> some View {
    HStack {
      Text(title)
      Spacer()
      TextField(title,value:$session.training[dynamicMember:key],format:.number.precision(.fractionLength(0...8)))
        .textFieldStyle(.plain).multilineTextAlignment(.trailing).frame(width:94)
    }.well()
  }
  private func save() {
    var list = plans.filter { $0.id != plan.id }
    list.append(plan)
    if let data = try? JSONEncoder().encode(list) {
      saved = data
      session.trainingMessage = "Ajustes guardados en este Mac"
    }
  }

  var body: some View {
    Card("Entrenamiento LoRA","Ajusta un adaptador a partir de imágenes locales. El modelo base conserva sus pesos originales.") {
      TextField("Nombre del adaptador",text:$session.training.name).textFieldStyle(.plain).well()
      HStack {
        Menu("Mis ajustes") {
          ForEach(plans) { item in Button(item.name) { session.training = item } }
          if plans.contains(where:{ $0.id == plan.id }) {
            Divider()
            Button("Quitar de Mis ajustes…",role:.destructive) { remove = true }
          }
        }.disabled(plans.isEmpty)
        Button("Guardar") { save() }.disabled(plan.name.isEmpty)
        Button("Duplicar") {
          var copy = plan
          copy.id = UUID()
          copy.name += " · copia"
          session.training = copy
        }
      }.controlSize(.small).well()
        .alert("¿Quitar estos ajustes guardados?",isPresented:$remove) {
          Button("Cancelar",role:.cancel) {}
          Button("Quitar",role:.destructive) {
            if let data = try? JSONEncoder().encode(plans.filter { $0.id != plan.id }) { saved = data }
          }
        } message: { Text("Se conservan las imágenes y los adaptadores.") }
      if session.trainingWorker != nil || session.trainedFile != nil {
        Text(session.trainingMessage).font(.caption).textSelection(.enabled).padding(.horizontal,6)
      }
      if let file = session.trainedFile {
        Button("Mostrar adaptador") {
          NSWorkspace.shared.activateFileViewerSelecting([session.flow.models.appendingPathComponent(file)])
        }.well()
      }
      if session.trainingWorker != nil {
        ProgressView(value:Double(session.trainingStep),total:Double(max(1,plan.steps)))
      }
    }
    Card("Modelo base","Se muestran las familias compatibles con el entrenador. Puedes validar los datos antes de instalar los componentes.") {
      let models = eligible
      Picker("Modelo",selection:Binding(get:{ plan.model },set:{ session.training.model = $0; session.training.resume = nil })) {
        Text("Seleccionar modelo…").tag("")
        ForEach(models,id:\.file) { item in
          Label(item.name,systemImage:session.components.bytes[item.file] == nil ? "icloud.and.arrow.down" : "internaldrive").tag(item.file)
        }
      }.labelsHidden().well()
      if let base = models.first(where:{ $0.file == plan.model }) {
        let points = session.models.filter { $0.kind == "lora" && $0.version == base.version &&
          $0.file.hasSuffix("_lora_f32.ckpt") && session.components.bytes[$0.file] != nil }
        if !points.isEmpty || plan.resume != nil {
          Picker("Reanudar",selection:$session.training.resume) {
            Text("Desde el inicio").tag(String?.none)
            ForEach(points,id:\.file) { Text($0.name).tag(Optional($0.file)) }
          }.well()
        }
      }
    }
    Card("Conjunto de datos","Elige una carpeta de imágenes. Cada descripción se lee del archivo .txt del mismo nombre. Las subcarpetas se omiten.") {
      Button {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK { session.training.dataset = panel.url }
      } label: {
        HStack {
          Text(plan.dataset?.lastPathComponent ?? "Seleccionar carpeta…").lineLimit(1)
          Spacer()
          Image(systemName:"folder")
        }.well()
      }.buttonStyle(.plain)
      TextField("Palabra de activación",text:$session.training.trigger).textFieldStyle(.plain).well()
    }
    Card("Parámetros","El rango controla la capacidad del adaptador. Usa dimensiones en múltiplos de 64 y una tasa de aprendizaje positiva.") {
      integer("Pasos",\.steps)
      integer("Rango",\.rank)
      decimal("Aprendizaje",\.rate)
      decimal("Escala",\.scale)
      integer("Ancho",\.width)
      integer("Alto",\.height)
      Toggle("Respetar proporciones",isOn:$session.training.aspect).toggleStyle(.switch).well()
      DisclosureGroup("Avanzado",isExpanded:$advanced) {
        VStack(spacing:7) {
          integer("Semilla",\.seed)
          integer("Acumulación",\.accumulation)
          integer("Calentamiento",\.warmup)
          integer("Guardar cada",\.saveEvery)
          Text("Cero guarda solo el adaptador final.").font(.caption)
          decimal("Omitir textos",\.dropout)
          Toggle("Inicio ortonormal",isOn:$session.training.orthogonal).toggleStyle(.switch).well()
          Picker("Memoria",selection:$session.training.memory) {
            Text("Mínima").tag("minimal")
            Text("Equilibrada").tag("balanced")
            Text("Velocidad").tag("speed")
            Text("Turbo").tag("turbo")
          }.well()
          Toggle("Cargar pesos a demanda",isOn:$session.training.streamed).toggleStyle(.switch).well()
        }.padding(.top,6)
      }.padding(.horizontal,6)
    }
    Card("Validar y entrenar","Comprueba las imágenes y los ajustes sin descargar pesos. El entrenamiento requiere los componentes locales.") {
      if let review = session.trainingReview, review.directory == session.flow.models {
        let images = review.images == 1 ? "1 imagen" : "\(review.images) imágenes"
        let captions = review.captions == 1 ? "1 descripción" : "\(review.captions) descripciones"
        Text(images + " · " + captions).well()
        if !review.missing.isEmpty {
          Text(review.missing.joined(separator:"\n")).font(.caption).textSelection(.enabled)
          Button("Abrir en Modelos") {
            session.libraryFilter = 0
            session.search = plan.model
            session.browsing = true
          }.well()
        }
      }
      if !session.trainingMessage.isEmpty && session.trainingWorker == nil && session.trainedFile == nil {
        Text(session.trainingMessage).font(.caption).textSelection(.enabled)
      }
      if !plan.valid { Text("Revisa el modelo, la carpeta y los valores numéricos.").font(.caption) }
      if session.service != nil { Text("Detén el servidor para entrenar.").font(.caption) }
      HStack {
        Button("Validar") { session.launchTraining(check:true) }.disabled(!session.canCheckTraining)
        Spacer()
        Button("Entrenar LoRA…") { confirm = true }.buttonStyle(.borderedProminent).disabled(!session.canTrain)
      }.well()
    }.alert("Entrenar adaptador local",isPresented:$confirm) {
      Button("Cancelar",role:.cancel) {}
      Button("Entrenar") { session.launchTraining(check:false) }
    } message: {
      Text("\(plan.name) · \(plan.steps) pasos · \(plan.width) × \(plan.height)\n\(plan.model)\n\(plan.dataset?.path ?? "")\n\nSe utilizará la GPU y se guardarán adaptadores nuevos en \(session.flow.models.path).")
    }
  }
}
