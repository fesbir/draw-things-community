import Foundation
import CryptoKit
import ImageIO
import DrawThingsCLILib
import WorkspaceTelemetry

struct TrainingSchedule:Codable,Equatable {
  var minimum = 0.0
  var restarts = 200
  var noise = 0.05
  var shift = 1.0
  var start = 0.0
  var end = 1.0
  var length = 512
  func valid(rate:Double) -> Bool {
    (0...rate).contains(minimum) && (1...1000000).contains(restarts) && (0...1).contains(noise)
      && (0.01...100).contains(shift) && (0...1).contains(start) && (0...1).contains(end)
      && start < end && (1...512).contains(length)
  }
}

struct TrainingPlan: Codable, Equatable, Identifiable {
  var id = UUID()
  var model = ""
  var dataset: URL?
  var name = "LoRA-001"
  var trigger = ""
  var steps = 2000
  var rank = 32
  var rate = 0.0004
  var scale = 1.0
  var width = 512
  var height = 512
  var aspect = false
  var accumulation = 4
  var warmup = 20
  var saveEvery = 250
  var seed = 42
  var memory = "balanced"
  var streamed = false
  var orthogonal = true
  var dropout = 0.0
  var resume: String?
  var layers:[Int]?
  var indices:String?
  var scales:[Int]?
  var ema:TrainingEMA?
  var tensorBoard:URL?
  var layerText:String {
    get { indices ?? "" }
    set { indices = newValue.isEmpty ? nil : newValue }
  }
  var selectedScales:[Int] { aspect ? (scales ?? []) : [] }
  var profiles:TrainingEMA {
    get { ema ?? TrainingEMA() }
    set { ema = newValue }
  }
  mutating func selectBase(_ file:String,version:String = "") {
    guard model != file else { return }
    let first = model.isEmpty
    model = file
    resume = nil
    if first, let allowed = TrainingLayers(version) {
      if let current = layers { layers = current.filter(allowed.groups.contains) }
    } else {
      indices = nil
      layers = nil
    }
  }

  func matches(_ version:String) -> Bool {
    guard let options = TrainingLayers(version) else { return layers == nil && layerText.isEmpty }
    return options.issue(layers:layers,text:layerText) == nil
  }
  var advancedValid:Bool {
    if let layers, layers.isEmpty || layers.contains(where:{ !(0...8).contains($0) }) { return false }
    guard ema?.valid != false, tensorBoard?.isFileURL != false,
      TrainingLayers.indices(layerText,limit:60) != nil, Set(selectedScales).count == selectedScales.count else { return false }
    return selectedScales.allSatisfy { (128...4096).contains($0) && $0 % 64 == 0 &&
      Double($0*$0) < Double(width)*Double(height) }
  }
  var schedule: TrainingSchedule? = TrainingSchedule()
  var timing:TrainingSchedule {
    get { schedule ?? TrainingSchedule() }
    set { schedule = newValue }
  }

  // Only families with a training implementation, not merely a tokenizer.
  static func supports(_ model:DrawThingsCLI.WorkspaceModel) -> Bool {
    model.kind == "image" && ["v1","v2","sdxlBase","sdxlRefiner","ssd1b","flux1",
      "flux2_4b","flux2_9b","krea2","qwenImage","zImage","ernieImage",
      "cosmos2_5_2b","cosmos2_5_2_9b"].contains(model.version)
  }

  var valid:Bool {
    advancedValid && !model.isEmpty && dataset?.isFileURL == true && !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty &&
    name.count <= 120 && trigger.count <= 256 && !name.contains(where:\.isNewline) &&
    (1...1000000).contains(steps) && (1...512).contains(rank) && (1...128).contains(accumulation) &&
    (0...steps).contains(warmup) && (0...steps).contains(saveEvery) && (0...1).contains(dropout) &&
    (0.00000001...1).contains(rate) && (0.0001...128).contains(scale) && UInt32(exactly:seed) != nil &&
    [width,height].allSatisfy { (64...4096).contains($0) && $0 % 64 == 0 } &&
    schedule?.valid(rate:rate) != false && ["minimal","balanced","speed","turbo"].contains(memory)
  }

  func arguments(directory:URL,output:String,check:Bool) throws -> [String] {
    guard valid, let dataset else { throw TrainingError("Revisa el modelo, las imágenes y los parámetros.") }
    var fields:[String:Any] = ["trigger_word":trigger]
    var learning = String(rate)
    if let schedule {
      learning = String(schedule.minimum) + ":" + learning
      fields["steps_between_restarts"] = schedule.restarts
      fields["noise_offset"] = schedule.noise
      fields["shift"] = schedule.shift
      fields["resolution_dependent_shift"] = false
      fields["denoising_start"] = schedule.start
      fields["denoising_end"] = schedule.end
      fields["max_text_length"] = schedule.length
    }
    if let layers { fields["trainable_layers"] = layers }
    if let blocks = TrainingLayers.indices(layerText,limit:60), !blocks.isEmpty { fields["layer_indices"] = blocks }
    if !selectedScales.isEmpty { fields["additional_scales"] = selectedScales.map { $0 / 64 } }
    if let ema {
      fields["power_ema_lower_bound"] = ema.lower
      fields["power_ema_upper_bound"] = ema.upper
    }
    let config = try JSONSerialization.data(withJSONObject:fields)
    var args = ["train","lora","--offline","--no-download-missing",
      "--model",model,"--models-dir",directory.path,"--dataset",dataset.path,
      "--output",output,"--name="+name,"--steps",String(steps),"--rank",String(rank),
      "--learning-rate",learning,"--scale",String(scale),"--width",String(width),"--height",String(height),
      "--gradient-accumulation",String(accumulation),"--warmup-steps",String(warmup),
      "--save-every",String(saveEvery),"--seed",String(seed),"--caption-dropout",String(dropout),
      "--memory-saver",memory,"--weights-memory",streamed ? "justInTime" : "cached",
      "--config-json",String(decoding:config,as:UTF8.self),
      aspect ? "--use-aspect-ratio" : "--no-use-aspect-ratio",
      orthogonal ? "--orthonormal-down" : "--no-orthonormal-down"]
    if let tensorBoard { args += ["--tensor-board",tensorBoard.path] }
    if ema != nil { args.append("--export-ema") }
    if let resume { args += ["--resume",directory.appendingPathComponent(resume).path] }
    if check { args.append("--dry-run") }
    return args
  }
}

struct TrainingError: LocalizedError {
  let errorDescription: String?
  init(_ message:String) { errorDescription = message }
}

struct TrainingReview: Codable, Equatable {
  let plan:TrainingPlan
  let directory:URL
  let signature:String
  let images:Int
  let captions:Int
  let missing:[String]

  init(_ plan:TrainingPlan, directory:URL) throws {
    guard directory.isFileURL, plan.valid, let folder = plan.dataset else { throw TrainingError("Ajustes no válidos.") }
    let models = DrawThingsCLI.workspaceModels(in:directory)
    guard let base = models.first(where:{ $0.file == plan.model && TrainingPlan.supports($0) })
    else { throw TrainingError("Modelo incompatible con el entrenamiento LoRA.") }
    guard plan.matches(base.version) else { throw TrainingError("Revisa las capas y sus índices para esta arquitectura.") }
    if let path = plan.tensorBoard {
      let state = try path.resourceValues(forKeys:[.isDirectoryKey,.isWritableKey])
      guard state.isDirectory == true && state.isWritable == true else {
        throw TrainingError("Elige una carpeta de TensorBoard con permiso de escritura.")
      }
    }
    let fm = FileManager.default
    var required = base.components + [base.file]
    if let resume = plan.resume {
      guard models.contains(where:{ $0.file == resume && $0.kind == "lora" && $0.version == base.version }),
        resume.hasSuffix("_lora_f32.ckpt"),
        let step = Int(resume.dropLast("_lora_f32.ckpt".count).split(separator:"_").last ?? ""),
        step > 0 && step < plan.steps else { throw TrainingError("Selecciona un punto de control anterior al paso final.") }
      required.append(resume)
    }
    let index = ComponentIndex(directory:directory,files:Set(required))
    missing = index.missing(required)
    var digest = SHA256()
    func stamp(_ file:URL) throws {
      let attrs = try fm.attributesOfItem(atPath:file.path)
      guard attrs[.type] as? FileAttributeType == .typeRegular,
        let date = attrs[.modificationDate] as? Date, let size = attrs[.size] as? NSNumber,
        let identity = attrs[.systemFileNumber] as? NSNumber else { throw TrainingError("Se necesitan archivos locales regulares.") }
      digest.update(data:Data("\(file.lastPathComponent)\0\(date.timeIntervalSince1970):\(size):\(identity)\n".utf8))
    }
    for file in Set(required).sorted() where index.bytes[file] != nil {
      try stamp(directory.appendingPathComponent(file).resolvingSymlinksInPath())
    }
    let urls = try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
    var names = Set<String>(), labelled = 0
    for url in urls.sorted(by:{ $0.lastPathComponent < $1.lastPathComponent }) {
      guard TrainingDataset.supports(url) else { continue }
      let stem = url.deletingPathExtension().lastPathComponent
      guard names.insert(stem.lowercased()).inserted else { throw TrainingError("Hay imágenes con el mismo nombre base.") }
      try stamp(url)
      guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
        CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,
          kCGImageSourceThumbnailMaxPixelSize:32] as CFDictionary) != nil
      else { throw TrainingError("Imagen ilegible · " + url.lastPathComponent) }
      let caption = folder.appendingPathComponent(stem+".txt")
      if fm.fileExists(atPath:caption.path) {
        try stamp(caption)
        let text = try String(contentsOf:caption,encoding:.utf8)
        if !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { labelled += 1 }
      }
    }
    guard !names.isEmpty else { throw TrainingError("La carpeta no contiene imágenes compatibles.") }
    images = names.count
    captions = labelled
    self.plan = plan
    self.directory = directory
    signature = digest.finalize().map { String(format:"%02x",$0) }.joined()
  }
}

struct TrainingRequest: Codable {
  let plan:TrainingPlan
  let directory:URL
  let review:TrainingReview?

  static func run(check:Bool) -> Never {
    var trainingScratch: URL?
    func finish(_ code:Int32) -> Never {
      if let trainingScratch {
        _ = FileManager.default.changeCurrentDirectoryPath("/")
        try? FileManager.default.removeItem(at:trainingScratch)
      }
      exit(code)
    }
    do {
      guard let line = readLine(), let data = Data(base64Encoded:line) else { throw TrainingError("Solicitud incompleta.") }
      let request = try JSONDecoder().decode(Self.self,from:data)
      let review = try TrainingReview(request.plan,directory:request.directory)
      guard check || (review == request.review && review.missing.isEmpty) else {
        throw TrainingError("Faltan pesos o cambiaron los datos. Vuelve a validar.")
      }
      if !check {
        guard let pressure = Sample.read(0,device:nil).pressure, [1,2].contains(pressure)
        else { throw TrainingError("Presión de memoria alta o no disponible.") }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:false,
          attributes:[.posixPermissions:0o700])
        guard FileManager.default.changeCurrentDirectoryPath(scratch.path) else { throw TrainingError("No se pudo preparar la carpeta temporal.") }
        // The CLI uses a relative intermediate training store. Keep it out of the models directory.
        trainingScratch = scratch
      }
      let prefix = "workspace_" + UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()
      let args = try request.plan.arguments(directory:request.directory,output:prefix,check:check)
      let ctx = DrawThingsCLIContext(input:stdin,output:stdout,error:stderr,environment:[:],
        isStandardOutputTTY:false,resolvePath:{ $0 })
      if !check {
        DispatchQueue.global().async { _ = readLine(); ctx.cancel() }
      }
      let reporter = check ? nil : ServiceReporter()
      reporter?.begin()
      let monitor = DispatchSource.makeTimerSource(queue:DispatchQueue(label:"workspace.training.pressure"))
      if !check {
        var critical = 0
        monitor.schedule(deadline:.now()+1,repeating:1)
        monitor.setEventHandler {
          let level = Sample.read(0,device:nil).pressure
          critical = level == 4 || level == nil ? critical+1 : 0
          if critical == 3 {
            print("PEFT_ERROR Entrenamiento interrumpido por presión de memoria.")
            fflush(stdout)
            ctx.cancel()
          }
        }
      }
      monitor.resume()
      let code = DrawThingsCLI.run(arguments:args,context:ctx)
      monitor.cancel()
      reporter?.end()
      guard code == 0 else { finish(code) }
      if check {
        print("PEFT_REVIEW " + (try JSONEncoder().encode(review)).base64EncodedString())
      } else {
        let file = "\(prefix)_\(request.plan.steps)_lora_f32.ckpt"
        guard ComponentIndex(directory:request.directory,files:[file]).bytes[file] != nil else {
          throw TrainingError("No se encontró el archivo final del adaptador.")
        }
        print("PEFT_OUTPUT " + file)
      }
      finish(0)
    } catch {
      print("PEFT_ERROR " + error.localizedDescription)
      finish(1)
    }
  }
}

extension Session {
  var canCheckTraining: Bool {
    training.valid && !preparingDataset && service == nil && !analyzing && !running && !analysisDownloads.busy &&
      !effectDownloads.busy && models.contains { $0.file == training.model && TrainingPlan.supports($0) && training.matches($0.version) }
  }
  var canTrain: Bool {
    guard canCheckTraining, let review = trainingReview else { return false }
    return review.plan == training && review.directory == flow.models && review.missing.isEmpty
  }

  func launchTraining(check:Bool) {
    guard check ? canCheckTraining : canTrain, let executable = Bundle.main.executableURL else { return }
    let request = TrainingRequest(plan:training,directory:flow.models,review:check ? nil : trainingReview)
    let task = Process(), input = Pipe(), output = Pipe()
    task.executableURL = executable
    task.arguments = [check ? "--workspace-peft-check" : "--workspace-peft-train"]
    task.standardInput = input
    task.standardOutput = output
    task.standardError = output
    do {
      let payload = try JSONEncoder().encode(request).base64EncodedString() + "\n"
      try task.run()
      try input.fileHandleForWriting.write(contentsOf:Data(payload.utf8))
    } catch {
      try? input.fileHandleForWriting.close()
      trainingMessage = error.localizedDescription
      return
    }
    batchTotal = 1
    trainingReview = nil
    trainedFile = nil
    trainingStep = 0
    trainingMetrics = nil
    trainingWorker = task
    trainingInput = input.fileHandleForWriting
    running = true
    status = check ? "Validando LoRA…" : "Preparando entrenamiento…"
    trainingMessage = status
    Task.detached(priority:.utility) { [weak self] in
      var failure = ""
      var review:TrainingReview?
      var file:String?
      do {
        for try await line in output.fileHandleForReading.bytes.lines {
          if line.hasPrefix("PEFT_REVIEW "), let bytes = Data(base64Encoded:String(line.dropFirst(12))) {
            review = try JSONDecoder().decode(TrainingReview.self,from:bytes)
          } else if line.hasPrefix("PEFT_ERROR ") { failure = String(line.dropFirst(11)) }
          else if line.hasPrefix("PEFT_OUTPUT ") { file = String(line.dropFirst(12)) }
          else if line.hasPrefix(ServiceMetrics.prefix),
            let metrics = try? JSONDecoder().decode(ServiceMetrics.self,from:Data(line.dropFirst(ServiceMetrics.prefix.count).utf8)) {
            await self?.trainingSample(metrics)
          } else if line.hasPrefix("Error:"), failure.isEmpty { failure = String(line.prefix(350)) }
          else if line.hasPrefix("[LoRA]") || line.hasPrefix("Encoding ") {
            await self?.trainingProgress(line)
          }
        }
      } catch { failure = error.localizedDescription }
      task.waitUntilExit()
      await self?.finishTraining(check:check,success:task.terminationStatus == 0,review:review,file:file,
        failure:failure,directory:request.directory)
    }
  }

  private func trainingSample(_ metrics:ServiceMetrics) {
    trainingMetrics = metrics
  }
  private func trainingProgress(_ line:String) {
    guard trainingInput != nil else { return }
    if line.hasPrefix("[LoRA] Step "), let step = Int(line.dropFirst(12).prefix(while:\.isNumber)) {
      trainingStep = step
      status = "LoRA · \(step)/\(training.steps)"
      trainingMessage = line.replacingOccurrences(of:"[LoRA] Step ",with:"Paso ").replacingOccurrences(of:"Loss:",with:"Pérdida:")
    } else if line.hasPrefix("Encoding ") {
      status = line.replacingOccurrences(of:"Encoding images:",with:"Imágenes").replacingOccurrences(of:"Encoding captions:",with:"Descripciones")
      trainingMessage = status
    } else if line.contains("Compiling") { status = "Compilando el grafo…"; trainingMessage = status }
  }

  private func finishTraining(check:Bool,success:Bool,review:TrainingReview?,file:String?,failure:String,directory:URL) {
    let cancelled = trainingInput == nil
    try? trainingInput?.close()
    trainingInput = nil
    trainingWorker = nil
    running = false
    trainingMetrics = nil
    if !check && flow.models == directory { reload(directory) }
    if cancelled { status = "Cancelado" }
    else if success, check, let review, review.plan == training, directory == flow.models {
      trainingReview = review
      status = review.missing.isEmpty ? "Datos validados" : "Datos validados · Faltan componentes"
    } else if success, !check, let file,
      models.contains(where:{ $0.file == file && $0.kind == "lora" }) {
      trainedFile = file
      status = "LoRA guardada"
    } else { status = failure.isEmpty ? "No se completó la operación de entrenamiento." : failure }
    trainingMessage = status
  }
}

enum TrainingDataset {
  static func supports(_ url:URL) -> Bool { ["png","jpg","jpeg","webp","heic","heif","avif","bmp","tif","tiff"].contains(url.pathExtension.lowercased()) }
  static func preview(_ url:URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL,nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source,0,[
      kCGImageSourceCreateThumbnailFromImageAlways:true,
      kCGImageSourceCreateThumbnailWithTransform:true,
      kCGImageSourceThumbnailMaxPixelSize:180] as CFDictionary)
  }
  static func create(_ files:[URL],in parent:URL,automatic:Bool,caption:String) throws -> URL {
    guard !files.isEmpty, parent.isFileURL else { throw TrainingError("Selecciona imágenes locales.") }
    let fm = FileManager.default
    let folder = parent.appendingPathComponent("LoRA-" + UUID().uuidString.prefix(8))
    try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    do {
      for (index,file) in files.enumerated() {
        try ProjectArchive.check(file)
        guard supports(file), preview(file) != nil else { throw TrainingError("Imagen incompatible · " + file.lastPathComponent) }
        let stem = String(format:"%06d",index+1)
        let target = folder.appendingPathComponent(stem)
        try fm.copyItem(at:file,to:target.appendingPathExtension(file.pathExtension))
        var text = caption
        let sidecar = file.deletingPathExtension().appendingPathExtension("txt")
        if automatic && fm.fileExists(atPath:sidecar.path) {
          try ProjectArchive.check(sidecar)
          let existing = try String(contentsOf:sidecar,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines)
          if !existing.isEmpty { text = existing }
        }
        try Data(text.utf8).write(to:target.appendingPathExtension("txt"),options:.withoutOverwriting)
      }
      return folder
    } catch { try? fm.removeItem(at:folder); throw error }
  }
}
