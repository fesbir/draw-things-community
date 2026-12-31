import AppKit
import SwiftUI
import DrawThingsCLILib

// The importer registers custom specifications on the main queue. Isolate it
// in the same executable so a large conversion cannot block SwiftUI.
@main enum WorkspaceEntry {
  @MainActor static func main() {
    let args = Array(CommandLine.arguments.dropFirst())
    if args == ["--workspace-script"] { ScriptRunner.child() }
    if args == ["--workspace-peft-check"] { TrainingRequest.run(check:true) }
    if args == ["--workspace-peft-train"] { TrainingRequest.run(check:false) }
    if args.first == "--workspace-http" { HTTPService.start(args) }
    if args == ["--workspace-history-export"] { exit(NativeSnapshot.run()) }
    if args == ["--workspace-history"] { exit(NativeHistory.run()) }
    if args == ["--workspace-lora"] { exit(AdapterImport.run()) }
    if args == ["--workspace-embedding"] { exit(EmbeddingImport.run()) }
    if args == ["--workspace-analysis-preflight"] { exit(AnalysisRequest.run(prepareOnly:true)) }
    if args == ["--workspace-analysis"] { exit(AnalysisRequest.run()) }
    if args.first == "--workspace-import" {
      let options = Array(args.dropFirst())
      guard options.prefix(2).elementsEqual(["models","import"]),
        options.contains("--models-dir"), options.contains("--offline"),
        options.contains("--no-download-missing"), !options.contains("--replace")
      else { exit(64) }
      exit(DrawThingsCLI.run(arguments:options))
    }
    VideoWorkspace.main()
  }
}

extension DrawThingsCLI.WorkspaceModel {
  var boardSupport:BoardSupport { BoardSupport(modifier:modifier,version:version) }
  var boardControl:Bool {
    kind == "control" && ControlInput(type:controlType ?? "",mode:modifier ?? "").readsBoard
  }
  var isAdapter: Bool { kind == "lora" || kind == "control" }
  var checkpoint: Checkpoint { Checkpoint(file:file,name:name,kind:kind,miniMaxVideo:kind == "video" && version == "minimaxH3" ? true : nil,
    videoFamily:kind == "video" ? version : nil,fps:videoFPS,textVideo:textVideo ? true : nil) }
  var symbol: String {
    switch kind {
    case "lora": return "square.stack.3d.up"
    case "control": return "slider.horizontal.3"
    case "image": return "photo"
    default: return "film"
    }
  }
  var modesLabel: String {
    if isAdapter { return kind == "lora" ? "LoRA" : boardControl ? "Control · Tablero" : "Control" }
    return (checkpoint.modes.map(\.rawValue) + [boardSupport.label].compactMap { $0 }).joined(separator:" · ")
  }
  func matches(_ query: String) -> Bool {
    query.isEmpty || [name,file,family,modesLabel].joined(separator:" ").localizedCaseInsensitiveContains(query)
  }
}

enum InputFilter:String, CaseIterable {
  case all = "Todas las entradas"
  case still = "Imagen fija"
  case text = "Texto a video"
  case animate = "Imagen a video"
  case voice = "Imagen + audio"
  case motion = "Imagen + movimiento"
  case joint = "Imagen + movimiento + voz"
  case board = "Tablero integrado"
  case control = "Control para el tablero"

  func accepts(_ model:CatalogModel,base:String?) -> Bool {
    if self == .all { return true }
    if self == .control {
      return model.boardControl && (base == nil || model.version == base)
    }
    guard !model.isAdapter else { return false }
    let modes = model.checkpoint.modes
    switch self {
    case .all: return true
    case .control: return false
    case .board: return model.boardSupport != .none
    case .still: return modes.contains(.still)
    case .text: return modes.contains(.textVideo)
    case .animate: return modes.contains(.animate)
    case .voice: return modes.contains(.voice)
    case .motion: return modes.contains(.motion)
    case .joint: return modes.contains(.joint)
    }
  }
}

extension Session {
  var baseVersion:String? { models.first { $0.file == flow.model && !$0.isAdapter }?.version }

  func browseInputs(_ filter:InputFilter) {
    search = ""
    libraryFilter = filter == .control ? 5 : 0
    inputFilter = filter
    browsing = true
  }

  func refinement(_ request:Workflow) -> CatalogModel? {
    guard request.models == flow.models, let file = request.extras?.refinerModel,
      let base = models.first(where:{ !$0.isAdapter && $0.file == request.model })
    else { return nil }
    return models.first { $0.file == file && $0.canRefine(base) }
  }

  func stages(_ spec:CatalogModel,request:Workflow) -> AdapterStages? {
    guard request.models == flow.models,
      let base = models.first(where:{ !$0.isAdapter && $0.file == request.model }) else { return nil }
    return AdapterStages(version:spec.version,base:base.version,refiner:refinement(request)?.version)
  }

  func adapterIssue(_ file:String,request:Workflow) -> String? {
    guard let spec = models.first(where:{ $0.kind == "lora" && $0.file == file }),
      let stages = stages(spec,request:request) else { return nil }
    if !stages.compatible { return spec.name + " requiere " + spec.family + "." }
    if request.extras?.refinerModel != nil && !stages.accepts(request.adapterModes?[file] ?? "all") {
      return spec.name + " no es compatible con la etapa elegida."
    }
    return nil
  }

  func referenceReport(_ request:Workflow) -> ReferenceReport {
    let count = request.activeMoods.count
    var report = ReferenceReport(count:count,modelDisabled:request.modelDisabled)
    if !request.modelDisabled, request.models == flow.models {
      if request.extras?.refinerModel != nil && refinement(request) == nil {
        report.issue = "El refinador no es compatible con el modelo. Revísalo en Avanzado."
        return report
      }
      for file in request.adapterWeights(control:false).keys.sorted() {
        if let issue = adapterIssue(file,request:request) {
          report.issue = issue
          return report
        }
      }
    }
    guard count > 0 || request.hasActiveControls else { return report }
    guard request.models == flow.models, let base = models.first(where:{ !$0.isAdapter && $0.file == request.model })
    else { report.uncertain = true; return report }
    var modifier = base.modifier
    if modifier == nil || modifier == "none" {
      for file in request.adapterWeights(control:false).keys.sorted() {
        guard let lora = models.first(where:{ $0.kind == "lora" && $0.file == file }) else {
          report.uncertain = true
          continue
        }
        if let value = lora.modifier, value != "none" { modifier = value; break }
      }
    }
    report.support = BoardSupport(modifier:modifier,version:base.version)
    let canvas = request.usesCanvas && request.hasReference
    for (file,weight) in (request.controls ?? [:]).sorted(by:{ $0.key < $1.key }) where weight > 0 {
      guard let control = models.first(where:{ $0.kind == "control" && $0.file == file }),
        let type = control.controlType else { report.uncertain = true; continue }
      if base.version != control.version {
        report.issue = control.name + " requiere " + control.family + "."
        break
      }
      let input = ControlInput(type:type,mode:control.modifier ?? request.controlSettings?[file]?.input ?? "")
      if let issue = input.issue(canvas:canvas,custom:request.activeControlImage != nil,board:count > 0,version:base.version,depth:request.activeDepth != nil,sketch:request.activeSketch != nil,palette:request.hasPalette,pose:request.hasPose) {
        report.issue = control.name + " · " + issue
        break
      }
      if input.readsBoard { report.controlNames.append(control.name) }
    }
    return report
  }
}

@MainActor final class ModelOperations: ObservableObject {
  @Published var busy = false
  @Published var message = ""
  @Published var progress: Double?
  @Published var plan = ImportPlan()
  @Published var inspected: ImportPlan?
  @Published var inspectedFolder: URL?
  private var inspectedFiles = [ImportPlan.Stamp]()
  private var transfer: Task<ModelTransfer.Receipt,Error>?
  private var transferID: UUID?
  @Published var receipt: ModelTransfer.Receipt?
  @Published var report = ""
  @Published var cancellable = false
  private var context: DrawThingsCLIContext?

  @Published var unresolved: (file:String,directory:URL,size:Int64)?
  private var references: [String:String] = [:]

  func refreshReferences() {
    guard !busy, let item = unresolved else { return }
    busy = true
    message = "Consultando el índice público de Draw Things…"
    Task {
      do {
        let url = URL(string:"https://models.drawthings.ai/models_sha256.json")!
        let client = URLSession(configuration:.ephemeral)
        defer { client.finishTasksAndInvalidate() }
        let (data,response) = try await client.data(for:URLRequest(url:url,timeoutInterval:15))
        guard (response as? HTTPURLResponse)?.statusCode == 200,
          response.url == url, data.count <= 4 << 20 else { throw URLError(.badServerResponse) }
        references = try JSONDecoder().decode([String:String].self,from:data)
        busy = false
        unresolved = nil
        guard references[item.file] != nil else {
          message = "Sin referencia SHA-256 en el índice público · " + item.file
          return
        }
        verify(item.file,directory:item.directory,size:item.size)
      } catch {
        busy = false
        message = "No se pudo consultar el índice. " + error.localizedDescription
      }
    }
  }

  private var verification: Task<ComponentCheck,Error>?

  func verify(_ file: String, directory: URL, size: Int64) {
    guard !busy else { return }
    unresolved = nil
    let expected = DrawThingsCLI.workspaceDigest(file) ?? references[file]
    busy = true
    cancellable = true
    message = "Verificando " + file
    progress = 0
    let job = Task.detached(priority:.utility) { [weak self] in
      var last = 0
      return try ComponentCheck.check(directory.appendingPathComponent(file),expected:expected) { count in
        let percent = min(100,Int(Double(count) / Double(max(1,size)) * 100))
        guard percent > last else { return }
        last = percent
        Task { @MainActor [weak self] in
          if self?.verification != nil { self?.progress = Double(percent) / 100 }
        }
      }
    }
    verification = job
    Task {
      defer {
        verification = nil
        busy = false
        cancellable = false
        progress = nil
      }
      do {
        let result = try await job.value
        guard !job.isCancelled else { throw CancellationError() }
        switch result {
        case .verified: message = "SHA-256 verificado · " + file
        case .mismatch: message = "SHA-256 diferente de la referencia. Revisa el archivo antes de usarlo · " + file
        case .unknown:
          unresolved = (file,directory,size)
          message = "Sin SHA-256 de referencia en el catálogo local · " + file
        }
      } catch is CancellationError { message = "Verificación cancelada" }
      catch { message = file + " · " + error.localizedDescription }
    }
  }

  func fetch(_ source:ModelTransfer,to destination:URL) {
    guard !busy else { return }
    busy = true
    cancellable = true
    unresolved = nil
    inspected = nil
    report = ""
    progress = nil
    message = "Conectando…"
    let id = UUID()
    transferID = id
    let job = Task.detached(priority:.utility) { [weak self] in
      try await source.download(to:destination) { [weak self] written,total in
        Task { @MainActor in
          guard let self, self.transferID == id, self.cancellable else { return }
          self.progress = total > 0 ? min(1,Double(written)/Double(total)) : nil
          self.message = "Recibidos " + ByteCountFormatter.string(fromByteCount:written,countStyle:.file)
        }
      }
    }
    transfer = job
    Task {
      defer {
        transferID = nil
        transfer = nil
        progress = nil
        cancellable = false
        busy = false
      }
      do {
        let result = try await job.value
        receipt = result
        plan.source = result.file
        message = source.expected == nil ? "Descargado sin huella de referencia. Comprueba el SHA-256." :
          "SHA-256 verificado. Ya puedes analizar el archivo."
      } catch {
        if job.isCancelled { message = "Descarga cancelada" }
        else if let failure = error as? ModelTransferError { message = failure.localizedDescription }
        else { message = "No se pudo descargar. Revisa el enlace, la conexión y el espacio disponible." }
      }
    }
  }

  func cancel() {
    if let transfer {
      cancellable = false
      message = "Cancelando descarga…"
      transfer.cancel()
      return
    }
    if let verification {
      verification.cancel()
      cancellable = false
      message = "Cancelando verificación…"
      return
    }
    context?.cancel()
    cancellable = false
    message = "Cancelando descarga…"
  }

  func download(_ model: DrawThingsCLI.WorkspaceModel, session: Session) {
    guard !busy, !session.running, model.builtin else { return }
    let directory = session.flow.models
    unresolved = nil
    busy = true
    cancellable = true
    message = "Preparando descarga…"
    progress = nil
    let ctx = DrawThingsCLIContext(input:stdin,output:stdout,error:stderr,environment:[:],
      isStandardOutputTTY:false,resolvePath:{ $0 },modelDownloadEvent:{ [weak self] event in
        guard case let .progress(_,file,_,written,total) = event else { return }
        Task { @MainActor in
          guard let self, self.busy, self.cancellable else { return }
          self.progress = total > 0 ? min(1,Double(written)/Double(total)) : nil
          self.message = file + " · " + ByteCountFormatter.string(fromByteCount:written,countStyle:.file)
        }
      })
    context = ctx
    Task {
      let failure = await Task.detached(priority:.utility) { () -> String? in
        do {
          try DrawThingsCLI.installWorkspaceModel(model,directory:directory,context:ctx)
          return nil
        } catch { return error.localizedDescription }
      }.value
      if session.flow.models == directory { session.reload(directory) }
      let missing = ComponentIndex(directory:directory,files:Set(model.components)).missing(model.components)
      message = !cancellable ? "Descarga cancelada" : failure ??
        (missing.isEmpty ? "Descarga completa" : "Faltan archivos en la carpeta elegida. Revisa los componentes.")
      busy = false
      cancellable = false
      progress = nil
      context = nil
    }
  }

  func runImport(_ session: Session, inspect: Bool) {
    let directory = session.flow.models
    guard !busy, !session.running, let executable = Bundle.main.executableURL,
      inspect || (inspected == plan && inspectedFolder == directory),
      let args = try? plan.arguments(directory:directory,inspect:inspect) else { return }
    let submitted = plan
    guard let files = try? submitted.stamps(), inspect || files == inspectedFiles else {
      inspected = nil
      message = ModelTransferError.changed.localizedDescription
      return
    }
    busy = true
    message = inspect ? "Analizando el archivo…" : "Importando el modelo…"
    report = ""
    inspected = nil
    Task {
      let result = await Task.detached(priority:.userInitiated) { () -> (Bool,String) in
        let worker = Process()
        worker.executableURL = executable
        worker.arguments = ["--workspace-import"] + args
        let pipe = Pipe()
        worker.standardOutput = pipe
        worker.standardError = pipe
        do {
          try worker.run()
          let data = pipe.fileHandleForReading.readDataToEndOfFile()
          worker.waitUntilExit()
          return (worker.terminationStatus == 0,String(decoding:data.suffix(20000),as:UTF8.self))
        } catch { return (false,error.localizedDescription) }
      }.value
      report = result.1
      if inspect && result.0 {
        guard plan == submitted, files == (try? submitted.stamps()) else {
          message = ModelTransferError.changed.localizedDescription
          busy = false
          return
        }
        inspectedFiles = files
        inspected = submitted
        inspectedFolder = directory
        message = "Análisis completado. Revisa los componentes antes de importar."
      } else {
        if !inspect { session.reload(directory) }
        message = result.0 ? "Conversión terminada. Revisa el informe de dependencias." : "No se pudo procesar el archivo."
      }
      busy = false
    }
  }
}
