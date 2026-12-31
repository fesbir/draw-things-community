import Foundation
import JavaScriptCore
import Scripting

// A script receives only these values, never a project archive or a host object.
struct ScriptParameters: Codable, Equatable {
  var prompt, negativePrompt, model: String
  var width, height, steps, seed, numFrames: Int
  var strength, guidanceScale, shift: Double?
  var sampler: Int?

  init(_ w: Workflow) {
    prompt = w.prompt
    negativePrompt = w.negative
    model = w.model
    width = w.width
    height = w.height
    steps = w.steps
    seed = w.seed
    numFrames = w.frames
    strength = w.fixedStrength ? 1 : w.strength ?? 1
    guidanceScale = w.guidance
    shift = w.shift
    sampler = w.sampler
  }

  func applying(to w: Workflow) throws -> Workflow {
    var next = w
    guard model == w.model, !w.fixedStrength || strength == 1,
      w.mode == .still ? numFrames == w.frames : w.frameChoices.contains(numFrames),
      w.checkpoint.kind != "avatar" || guidanceScale == nil || guidanceScale == 1
    else { throw CocoaError(.fileReadCorruptFile) }
    next.prompt = prompt
    next.negative = negativePrompt
    next.width = width
    next.height = height
    next.steps = steps
    next.seed = seed
    next.frames = numFrames
    if strength != ScriptParameters(w).strength { next.strength = strength }
    next.guidance = guidanceScale
    next.shift = shift
    next.sampler = sampler
    guard next.validParameters else { throw CocoaError(.fileReadCorruptFile) }
    return next
  }

  func differences(from base: ScriptParameters) -> String {
    let fields = [("Descripción","prompt"),("Negativo","negativePrompt"),("Modelo","model"),
      ("Ancho","width"),("Alto","height"),("Pasos","steps"),("Semilla","seed"),
      ("Cuadros","numFrames"),("Fuerza","strength"),("Guía","guidanceScale"),
      ("Desplazamiento","shift"),("Muestreador","sampler")]
    func values(_ x: ScriptParameters) -> [String:Any] {
      guard let data = try? JSONEncoder().encode(x) else { return [:] }
      return (try? JSONSerialization.jsonObject(with:data) as? [String:Any]) ?? [:]
    }
    let a = values(base), b = values(self)
    return fields.compactMap { title, key in
      let old = String(describing:a[key] ?? "—"), new = String(describing:b[key] ?? "—")
      return old == new ? nil : "\(title)   \(old) → \(new)"
    }.joined(separator:"\n")
  }
}

struct ScriptInput: Codable {
  let source: String
  let parameters: ScriptParameters
}

struct ScriptReport: Codable {
  var log: String
  var plans: [ScriptParameters]
  static func error(_ text:String) -> Self { Self(log:text,plans:[]) }
}

enum ScriptRunner {
  static func child() -> Never {
    var cpu = rlimit(rlim_cur:3,rlim_max:4)
    _ = setrlimit(RLIMIT_CPU,&cpu)
    // Endpoint is a short-lived process. Stop runaway JS even while SwiftUI is closed.
    DispatchQueue.global().async {
      while true {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:info) / 4)
        let status = withUnsafeMutablePointer(to:&info) {
          $0.withMemoryRebound(to:integer_t.self,capacity:Int(count)) {
            task_info(mach_task_self_,task_flavor_t(TASK_VM_INFO),$0,&count)
          }
        }
        if status == KERN_SUCCESS && info.phys_footprint > 384 * 1024 * 1024 { _exit(75) }
        usleep(50_000)
      }
    }
    let data = FileHandle.standardInput.readDataToEndOfFile()
    guard data.count < 1_000_000, let request = try? JSONDecoder().decode(ScriptInput.self,from:data),
      let context = JSContext() else { exit(65) }
    func finish(_ report:ScriptReport) -> Never {
      guard let out = try? JSONEncoder().encode(report), out.count <= 512_000 else { exit(65) }
      FileHandle.standardOutput.write(out)
      exit(0)
    }
    func evaluate(_ source:String) -> JSValue? {
      let result = context.evaluateScript(source)
      if let error = context.exception {
        finish(.error(String((error.toString() ?? "Error de JavaScript").prefix(4096))))
      }
      return result
    }
    context.setObject(String(decoding:data,as:UTF8.self),forKeyedSubscript:"__input" as NSString)
    _ = evaluate("""
      const __params = JSON.parse(__input).parameters;
      const {prompt:__positive, negativePrompt:__negative, ...__config} = __params;
      const __plans = [], __messages = [];
      const __dtHooks = {
        existingConfiguration: () => ({...__config}),
        existingPrompts: () => ({prompt:__positive, negativePrompt:__negative}),
        log: value => { if (__messages.length < 100) __messages.push(String(value).slice(0,1000)); },
        generateImage: args => {
          if (__plans.length >= 32) throw Error("Máximo de 32 propuestas.");
          for (const key of Object.keys(args))
            if (!["configuration","prompt","negativePrompt"].includes(key)) throw Error("Entrada no disponible: " + key);
          const c = args.configuration ?? pipeline.configuration;
          for (const key of Object.keys(c))
            if (!["width","height","steps","seed","strength","numFrames","guidanceScale","shift","sampler","model"].includes(key))
              throw Error("Parámetro no disponible: " + key);
          __plans.push({...__config,...c,prompt:args.prompt ?? __positive,negativePrompt:args.negativePrompt ?? __negative});
        }
      };
      globalThis.console = {};
      """ + "\n" + ScriptExecutor.SharedScript)
    let result = evaluate(request.source)
    if let result, !result.isUndefined {
      _ = context.objectForKeyedSubscript("console")?.invokeMethod("log",withArguments:[result])
      if context.exception != nil { finish(.error("No se pudo mostrar el resultado de la consola.")) }
    }
    guard let json = evaluate("""
      if (!__plans.length) pipeline.run({configuration:pipeline.configuration});
      JSON.stringify({log:__messages.join("\\n"),plans:__plans})
      """)?.toString(), json.utf8.count <= 512_000,
      let report = try? JSONDecoder().decode(ScriptReport.self,from:Data(json.utf8))
    else { finish(.error("La respuesta contiene valores incompatibles o demasiado extensos.")) }
    finish(report)
  }

  static func preview(_ request:ScriptInput) -> ScriptReport {
    let task = Process(), input = Pipe(), output = Pipe()
    task.executableURL = Bundle.main.executableURL
    task.arguments = ["--workspace-script"]
    task.standardInput = input
    task.standardOutput = output
    task.standardError = FileHandle.nullDevice
    do {
      let data = try JSONEncoder().encode(request)
      guard data.count < 1_000_000 else { return .error("El script o las descripciones son demasiado extensos.") }
      try task.run()
      DispatchQueue.global().asyncAfter(deadline:.now()+6) {
        if task.isRunning { task.terminate() }
      }
      try input.fileHandleForWriting.write(contentsOf:data)
      try input.fileHandleForWriting.close()
      let result = output.fileHandleForReading.readDataToEndOfFile()
      task.waitUntilExit()
      return try JSONDecoder().decode(ScriptReport.self,from:result)
    } catch {
      if task.isRunning { task.terminate() }
      return .error("El proceso de JavaScript se detuvo o superó el límite de ejecución.")
    }
  }
}
