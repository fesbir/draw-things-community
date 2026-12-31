import SwiftUI
import DrawThingsCLILib

struct AnalysisRequest: Codable {
  let directory: URL
  let image: URL
  let prompt: String?

  static func run() -> Int32 {
    do {
      let input = try JSONDecoder().decode(Self.self,from:FileHandle.standardInput.readDataToEndOfFile())
      let text = try DrawThingsCLI.analyzeImage(directory:input.directory,image:input.image,prompt:input.prompt)
      FileHandle.standardOutput.write(Data(text.utf8))
      return 0
    } catch {
      FileHandle.standardOutput.write(Data(String(describing:error).utf8))
      return 1
    }
  }

  func execute(process: Process) async throws -> String {
    let request = try JSONEncoder().encode(self)
    let source = Pipe(), result = Pipe()
    process.executableURL = Bundle.main.executableURL
    process.arguments = ["--workspace-analysis"]
    process.standardInput = source
    process.standardOutput = result
    process.standardError = FileHandle.nullDevice
    try process.run()
    return try await Task.detached(priority:.userInitiated) {
      defer { if process.isRunning { process.terminate() } }
      try source.fileHandleForWriting.write(contentsOf:request)
      try source.fileHandleForWriting.close()
      let data = result.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      let reply = String(decoding:data,as:UTF8.self)
      guard process.terminationStatus == 0, !reply.isEmpty else {
        throw NSError(domain:"Analysis",code:1,userInfo:[NSLocalizedDescriptionKey:
          reply.isEmpty ? "El motor de análisis se detuvo. Comprueba los pesos y la memoria." : reply])
      }
      return reply
    }.value
  }
}

struct AnalysisCards: View {
  @ObservedObject var session: Session
  @ObservedObject var downloads: ModelOperations
  @ViewState private var scoring = false
  @ViewState private var caption = ""
  @ViewState private var score = ""
  @ViewState private var message = ""
  @ViewState private var process: Process?
  @ViewState private var pending: DrawThingsCLI.WorkspaceModel?
  @ViewState private var confirm = false
  private let models = DrawThingsCLI.analysisModels

  init(session:Session) {
    self.session = session
    downloads = session.analysisDownloads
  }

  var busy: Bool { session.service != nil || session.running || session.analyzing || downloads.busy }
  var body: some View {
    Card("Intérprete de imagen","Un modelo de lenguaje local analiza la imagen del lienzo y propone una descripción. Puedes editarla y usarla como punto de partida para generar imágenes con un estilo similar.",symbol:"character.book.closed.fill") {
      HStack {
        Button("Interrogar") { begin(false) }.frame(maxWidth:.infinity)
        Divider().frame(height:20)
        Menu {
          Button("Qwen 3.5 4B") { prepare(models[0]) }
        } label: { Image(systemName:"chevron.down") }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Modelo del intérprete")
      }.buttonStyle(.plain).well().disabled(busy)
      if !caption.isEmpty {
        TextEditor(text:$caption).frame(height:92)
        Button("Usar descripción") {
          session.record()
          session.flow.prompt = caption
          session.record(action:"Descripción de imagen")
        }.well().disabled(busy)
      }
    }
    Card("Puntuación CLIP","Compara la imagen con la descripción positiva. La similitud coseno se expresa de 0 a 100 y los valores negativos se muestran como cero.",symbol:"scalemass") {
      HStack {
        Text(scoring ? "Activado" : "Desactivado")
        Spacer()
        Toggle("Puntuación CLIP",isOn:Binding(get:{ scoring },set:{ value in
          score = ""
          message = ""
          scoring = value && session.components.missing(models[1].components).isEmpty
          if value { begin(true) }
        })).toggleStyle(.switch).labelsHidden()
      }.well().disabled(busy)
      if scoring {
        if !score.isEmpty { Text(score).monospacedDigit().well() }
        Button("Calcular puntuación") { begin(true) }.well().disabled(busy)
      }
    }
    VStack(alignment:.leading) {
      if session.analyzing {
        ProgressView("Analizando…").controlSize(.small)
        Button("Cancelar") { stop() }
      }
      if !message.isEmpty { Text(message).textSelection(.enabled) }
      if !downloads.message.isEmpty { Text(downloads.message) }
      if downloads.cancellable { Button("Cancelar descarga") { downloads.cancel() } }
    }.font(.caption).fixedSize(horizontal:false,vertical:true)
      .padding(.top,!session.analyzing && message.isEmpty && downloads.message.isEmpty ? -10 : 0)
      .onChange(of:session.flow) { _ in invalidate() }
      .onChange(of:session.showingResult) { _ in invalidate() }
      .onChange(of:session.output) { _ in invalidate() }
      .onDisappear { stop() }
      .alert("Descargar componentes",isPresented:$confirm,presenting:pending) { model in
        Button("Descargar") { downloads.download(model,session:session) }
        Button("Cancelar",role:.cancel) {}
      } message: { model in
        Text(([model.name] + session.components.missing(model.components) + [session.flow.models.path]).joined(separator:"\n"))
      }
  }

  func stop() {
    if let process, process.isRunning { process.terminate() }
    process = nil
  }
  func invalidate() {
    stop()
    if !session.components.missing(models[1].components).isEmpty { scoring = false }
    score = ""
    caption = ""
    message = ""
  }
  func prepare(_ model:DrawThingsCLI.WorkspaceModel) {
    if session.components.missing(model.components).isEmpty {
      message = model.name + " disponible"
    } else {
      pending = model
      confirm = true
    }
  }
  func begin(_ clip: Bool) {
    guard !busy else { return }
    downloads.message = ""
    message = ""
    let model = models[clip ? 1 : 0]
    guard session.components.missing(model.components).isEmpty else { prepare(model); return }
    let flow = session.flow
    let prompt = flow.prompt.trimmingCharacters(in:.whitespacesAndNewlines)
    if clip && prompt.isEmpty { message = "Escribe una descripción positiva."; return }
    let still = session.showingResult && session.resultImage != nil ? session.output : nil
    guard still != nil || (!session.showingResult && flow.hasReference) else {
      message = "Selecciona una imagen fija o pinta en el lienzo."
      return
    }
    let worker = Process()
    process = worker
    session.analyzing = true
    Task { @MainActor in
      defer { session.analyzing = false; process = nil }
      guard process === worker else { return }
      do {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:folder) }
        let image = still ?? folder.appendingPathComponent("canvas.png")
        if still == nil { try composite(flow).write(to:image) }
        let request = AnalysisRequest(directory:flow.models,image:image,prompt:clip ? prompt : nil)
        let value = try await request.execute(process:worker)
        guard process === worker else { return }
        if clip { score = value } else { caption = value }
      } catch { if process === worker { message = error.localizedDescription } }
    }
  }
}
