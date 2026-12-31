import SwiftUI

struct TrainingPanel: View {
  @ObservedObject var session:Session
  @AppStorage("WorkspaceLoRAPlans") private var saved = Data()
  @ViewState private var confirm = false
  @Environment(\.dismiss) private var dismiss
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

  private var busy:Bool { session.trainingWorker != nil || session.preparingDataset }

  var body:some View {
    HStack(spacing:0) {
      VStack(spacing:0) {
        HStack {
          Text("Hiperparámetros").font(.system(size:14,weight:.semibold))
          Spacer()
          Menu {
            Button("Guardar ajustes") { save() }.disabled(plan.name.isEmpty)
            Button("Duplicar ajustes") {
              var copy = plan
              copy.id = UUID()
              copy.name += " · copia"
              session.training = copy
            }
            ForEach(plans) { item in Button(item.name) { session.training = item } }
            if plans.contains(where:{ $0.id == plan.id }) {
              Divider()
              Button("Quitar de Mis ajustes…",role:.destructive) { remove = true }
            }
          } label: { Image(systemName:"ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Opciones de entrenamiento")
        }.padding(.horizontal,18).frame(height:40)
        Divider()
        ScrollView {
          VStack(spacing:10) { modelCards; parameters; moreParameters }.padding(10)
        }
        HStack {
          Button("Restablecer") { session.training = TrainingPlan() }
          Spacer()
          Button { confirm = true } label: {
            Label("Iniciar Entrenamiento",systemImage:"play.circle").font(.system(size:12,weight:.semibold))
              .foregroundStyle(.white).frame(height:31).padding(.horizontal,8).background(Color(white:0.16),in:RoundedRectangle(cornerRadius:6))
          }.buttonStyle(.plain).disabled(!session.canTrain).opacity(session.canTrain ? 1 : 0.55)
        }.padding(10)
      }.frame(width:287).disabled(busy)
      Divider()
      VStack(spacing:0) {
        HStack {
          Text("Conjunto de Datos").font(.system(size:14,weight:.semibold))
          Spacer()
          Button { dismiss() } label: { Image(systemName:"xmark").font(.title3) }
            .buttonStyle(.plain).keyboardShortcut(.cancelAction).disabled(busy).accessibilityLabel("Cerrar")
        }.padding(.horizontal,18).frame(height:40)
        Divider()
        ScrollView {
          VStack(spacing:18) {
            TrainingDatasetPanel(session:session).disabled(session.trainingWorker != nil)
            if plan.dataset != nil || !session.trainingMessage.isEmpty { review }
          }.padding(18)
        }
      }
    }.alert("¿Quitar estos ajustes guardados?",isPresented:$remove) {
      Button("Cancelar",role:.cancel) {}
      Button("Quitar",role:.destructive) {
        if let data = try? JSONEncoder().encode(plans.filter { $0.id != plan.id }) { saved = data }
      }
    } message: { Text("Se conservan las imágenes y los adaptadores.") }
    .alert("Entrenar adaptador local",isPresented:$confirm) {
      Button("Cancelar",role:.cancel) {}
      Button("Entrenar") { session.launchTraining(check:false) }
    } message: {
      Text((plan.ema == nil ? "" : "Se guardarán dos perfiles EMA adicionales.\n") + (plan.tensorBoard == nil ? "" : "Se escribirán métricas de TensorBoard.\n") + "\(plan.name) · \(plan.steps) pasos · \(plan.width) × \(plan.height)\n\(plan.model)\n\(plan.dataset?.path ?? "")\n\nSe utilizará la GPU y se guardarán adaptadores nuevos en \(session.flow.models.path).")
    }
  }

  @ViewBuilder private var modelCards:some View {
    Card("Modelo Base","Un adaptador LoRA aprende cambios en un modelo base. Elige un modelo cercano al estilo que buscas para reducir los pasos de entrenamiento. Puedes validar las imágenes antes de instalar los pesos.") {
      let models = eligible
      Menu {
        Button("Desactivado") { session.training.selectBase("") }
        ForEach(models,id:\.file) { item in
          Button {
            session.training.selectBase(item.file,version:item.version)
          } label: {
            Label(item.name,systemImage:session.components.bytes[item.file] == nil ? "icloud.and.arrow.down" : "internaldrive")
          }
        }
      } label: {
        Text(models.first(where:{ $0.file == plan.model })?.name ?? "Desactivado").lineLimit(1)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden)
        .padding(.trailing,16).well().overlay(alignment:.trailing) {
          Image(systemName:"chevron.down").font(.caption).padding(.trailing,9).allowsHitTesting(false)
        }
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
    Card("Nombre de Salida LoRA","Este nombre identifica el adaptador en la lista de modelos LoRA. Cada punto de control añade su número de paso. Guarda los ajustes en el menú superior para recuperar en otra sesión la carpeta de imágenes, las descripciones y los hiperparámetros de entrenamiento.") {
      TextField("Ingresa un nombre…",text:$session.training.name).textFieldStyle(.plain).well()
    }
    Card("Palabra de activación","Usa una palabra poco frecuente para identificar el concepto aprendido. Se guardará junto al adaptador para poder incluirla en tus descripciones.") {
      TextField("Ingresa palabras de activación…",text:$session.training.trigger).textFieldStyle(.plain).well()
    }
  }

  @ViewBuilder private var parameters:some View {
    Card("Dimensión de la Red","El rango determina la capacidad del adaptador. Los valores altos requieren más datos y memoria.") { integer("Rango",\.rank) }
    Card("Escala de la Red","Ajusta la influencia inicial del adaptador en el entrenamiento.") { decimal("Escala",\.scale) }
    Card("Tasa de Aprendizaje","La tasa varía entre los dos límites durante cada ciclo. Para mantenerla constante, usa dos límites iguales.") {
      decimal("Límite superior",\.rate)
      if plan.schedule != nil {
        decimal("Límite inferior",\.timing.minimum)
        integer("Pasos entre reinicios",\.timing.restarts)
      } else { Button("Configurar intervalos") { session.training.schedule = TrainingSchedule() }.well() }
    }
    ImageSizeCard(session:session,training:true)
    TrainingAdvanced(session:session)
  }

  @ViewBuilder private var moreParameters:some View {
    Card("Pasos de Entrenamiento","Elige la duración y cada cuántos pasos guardar un adaptador. Cero guarda solo la versión final.") {
      integer("Pasos",\.steps)
      integer("Guardar cada",\.saveEvery)
      integer("Calentamiento",\.warmup)
      integer("Acumulación",\.accumulation)
    }
    if plan.schedule != nil {
      Card("Programa de Reducción de Ruido","Define el tramo del proceso de difusión entre 0 y 1. El inicio debe ser menor que el final.") {
        decimal("Compensación",\.timing.noise)
        decimal("Desplazamiento",\.timing.shift)
        decimal("Inicio",\.timing.start)
        decimal("Fin",\.timing.end)
        integer("Longitud del texto",\.timing.length)
      }
    }
    Card("Tasa de Abandono de Descripción","Fracción de ejemplos que se entrenan sin su descripción, entre 0 y 1.") {
      decimal("Omitir textos",\.dropout)
    }
    Card("LoRA Ortonormal Fijo Abajo","Inicializa la matriz de proyección descendente con una base ortonormal.") {
      TrainingSwitch(name:"LoRA Ortonormal Fijo Abajo",isOn:$session.training.orthogonal)
    }
    Card("Función de Potencia EMA","Guarda dos adaptadores promediados junto al resultado final. Los promedios requieren memoria adicional durante el entrenamiento.") {
      TrainingSwitch(name:"Función de Potencia EMA",isOn:Binding(get:{ plan.ema != nil },set:{ session.training.ema = $0 ? TrainingEMA() : nil }))
      if let ema = plan.ema {
        decimal("Límite inferior",\.profiles.lower)
        decimal("Límite superior",\.profiles.upper)
        if !ema.valid { Text("Usa límites crecientes entre 0,001 y 0,28.").font(.caption).foregroundStyle(.red) }
      }
    }
    Card("Ahorro de memoria","Elige el equilibrio entre memoria y velocidad de entrenamiento.") {
      Picker("Memoria",selection:$session.training.memory) {
        Text("Mínimo").tag("minimal")
        Text("Equilibrado").tag("balanced")
        Text("Velocidad").tag("speed")
        Text("Turbo").tag("turbo")
      }.labelsHidden().pickerStyle(.segmented).controlSize(.small)
    }
    Card("Gestión de Memoria de Pesos","En caché mantiene los pesos en memoria. Just-in-Time los carga a medida que se necesitan.") {
      Picker("Gestión de Memoria de Pesos",selection:$session.training.streamed) {
        Text("En caché").tag(false)
        Text("Just-in-Time").tag(true)
      }.labelsHidden().pickerStyle(.segmented).well()
    }
    Card("Guardar en TensorBoard","Registra las métricas de entrenamiento en una subcarpeta runs del directorio elegido. No se inicia ningún servidor.") {
      HStack {
        Button {
          let panel = NSOpenPanel()
          panel.title = "Elegir carpeta de registros"
          panel.canChooseDirectories = true
          panel.canChooseFiles = false
          panel.canCreateDirectories = true
          if panel.runModal() == .OK { session.training.tensorBoard = panel.url }
        } label: {
          HStack {
            Text(plan.tensorBoard?.lastPathComponent ?? "Desactivado").lineLimit(1)
            Spacer()
            Image(systemName:"folder")
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
        if let url = plan.tensorBoard {
          Button { NSWorkspace.shared.open(url) } label: { Image(systemName:"arrow.up.forward.square") }.help("Ver registros")
          Button { session.training.tensorBoard = nil } label: { Image(systemName:"xmark.circle") }.help("Desactivar TensorBoard")
        }
      }.buttonStyle(.plain).well()
    }
  }

  private var review:some View {
    Card("Validar y entrenar","Valida los datos antes de entrenar. Se requieren pesos locales y una confirmación adicional.") {
      if let review = session.trainingReview, review.directory == session.flow.models {
        Text("\(review.images) " + (review.images == 1 ? "imagen" : "imágenes") + " · \(review.captions) con descripción").well()
        if !review.missing.isEmpty {
          Text(review.missing.joined(separator:"\n")).font(.caption).textSelection(.enabled)
          Button("Abrir en Modelos") {
            session.libraryFilter = 0
            session.search = plan.model
            session.showModelsAfterTraining = true
            dismiss()
          }.well()
        }
      }
      if !session.trainingMessage.isEmpty { Text(session.trainingMessage).font(.caption).textSelection(.enabled) }
      if let file = session.trainedFile {
        Button("Mostrar adaptador") { NSWorkspace.shared.activateFileViewerSelecting([session.flow.models.appendingPathComponent(file)]) }.well()
      }
      if session.trainingWorker != nil {
        ProgressView(value:Double(session.trainingStep),total:Double(max(1,plan.steps)))
        Button("Cancelar",role:.destructive) { session.stop() }
      } else {
        if !plan.valid { Text("Revisa el modelo, la carpeta y los valores numéricos.").font(.caption) }
        if session.service != nil { Text("Detén el servidor para entrenar.").font(.caption) }
        Button("Validar") { session.launchTraining(check:true) }.disabled(busy || !session.canCheckTraining).well()
      }
    }
  }
}
