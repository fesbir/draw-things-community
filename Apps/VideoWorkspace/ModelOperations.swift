import AppKit
import SwiftUI
import DrawThingsCLILib

// The importer registers custom specifications on the main queue. Isolate it
// in the same executable so a large conversion cannot block SwiftUI.
@main enum WorkspaceEntry {
  @MainActor static func main() {
    let args = Array(CommandLine.arguments.dropFirst())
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
  var isAdapter: Bool { kind == "lora" || kind == "control" }
  var checkpoint: Checkpoint { Checkpoint(file:file,name:name,kind:kind) }
  var symbol: String {
    switch kind {
    case "lora": return "square.stack.3d.up"
    case "control": return "slider.horizontal.3"
    case "image": return "photo"
    default: return "film"
    }
  }
  var modesLabel: String {
    if isAdapter { return kind == "lora" ? "LoRA" : "Control" }
    return checkpoint.modes.map(\.rawValue).joined(separator:" · ")
  }
  func matches(_ query: String) -> Bool {
    query.isEmpty || [name,file,family,modesLabel].joined(separator:" ").localizedCaseInsensitiveContains(query)
  }
}

@MainActor final class ModelOperations: ObservableObject {
  @Published var busy = false
  @Published var message = ""
  @Published var progress: Double?
  @Published var plan = ImportPlan()
  @Published var inspected: ImportPlan?
  @Published var inspectedFolder: URL?
  @Published var report = ""
  @Published var cancellable = false
  private var context: DrawThingsCLIContext?

  func cancel() {
    context?.cancel()
    cancellable = false
    message = "Cancelando descarga…"
  }

  func download(_ model: DrawThingsCLI.WorkspaceModel, session: Session) {
    guard !busy, !session.running, model.builtin else { return }
    let directory = session.flow.models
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
      if session.flow.models == directory { session.reload(directory,restoring:true) }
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
        inspected = plan
        inspectedFolder = directory
        message = "Análisis completado. Revisa los componentes antes de importar."
      } else {
        if !inspect { session.reload(directory,restoring:true) }
        message = result.0 ? "Conversión terminada. Revisa el informe de dependencias." : "No se pudo procesar el archivo."
      }
      busy = false
    }
  }
}
