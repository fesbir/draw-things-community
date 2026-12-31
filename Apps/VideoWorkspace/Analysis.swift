import SwiftUI
import DrawThingsCLILib

struct AnalysisRequest: Codable {
  let directory: URL
  let image: URL
  let prompt: String?
  let interpreter: String?

  static func run(prepareOnly:Bool = false) -> Int32 {
    do {
      let input = try JSONDecoder().decode(Self.self,from:FileHandle.standardInput.readDataToEndOfFile())
      let text = try DrawThingsCLI.analyzeImage(directory:input.directory,image:input.image,prompt:input.prompt,
        interpreter:input.interpreter,prepareOnly:prepareOnly)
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

struct BalanceGlyph: View {
  var body: some View {
    Path { path in
      path.move(to:CGPoint(x:6.5,y:1))
      path.addLine(to:CGPoint(x:6.5,y:11.5))
      path.move(to:CGPoint(x:4.5,y:11.5))
      path.addLine(to:CGPoint(x:8.5,y:11.5))
      path.move(to:CGPoint(x:1,y:3.5))
      path.addLine(to:CGPoint(x:12,y:1.5))
      for (x,y) in [(2.5,3.25),(10.5,1.75)] {
        path.move(to:CGPoint(x:x,y:y))
        path.addLine(to:CGPoint(x:x-2,y:y+5))
        path.addLine(to:CGPoint(x:x+2,y:y+5))
        path.closeSubpath()
        path.move(to:CGPoint(x:x-2,y:y+5))
        path.addQuadCurve(to:CGPoint(x:x+2,y:y+5),control:CGPoint(x:x,y:y+7.6))
      }
    }.stroke(style:StrokeStyle(lineWidth:0.85,lineCap:.round,lineJoin:.round)).frame(width:13,height:13)
  }
}

struct AnalysisCards: View {
  @ObservedObject var session: Session
  @ObservedObject var downloads: ModelOperations
  @ViewState private var pending: DrawThingsCLI.WorkspaceModel?
  @ViewState private var confirm = false
  @AppStorage("WorkspaceImageInterpreter") private var interpreter = ""
  private let models = DrawThingsCLI.captionModels
  private let scorer = DrawThingsCLI.clipScorer
  private var selected: DrawThingsCLI.WorkspaceModel {
    models.first(where:{ $0.file == interpreter }) ?? models[0]
  }

  init(session:Session) {
    self.session = session
    downloads = session.analysisDownloads
  }

  var busy: Bool { session.service != nil || session.running || session.analyzing || downloads.busy }
  var body: some View {
    Card("Intérprete de imagen","Un modelo de lenguaje describe la imagen del lienzo. Puedes editar el texto y usarlo para generar imágenes con un estilo similar.",symbol:"character.book.closed.fill",spacing:15.5) {
      HStack(spacing:3) {
        Button { begin(false) } label: {
          Text("Interrogar").font(.system(size:12.5,weight:.medium)).frame(maxWidth:.infinity,minHeight:30).contentShape(Rectangle())
        }
        Divider().frame(height:30)
        Menu {
          ForEach(models,id:\.file) { model in
            let local = session.components.missing(model.components).isEmpty
            Button {
              if selected.file != model.file { session.analysis.editing = false; session.analysis.caption = "" }
              interpreter = model.file
              downloads.message = ""
              prepare(model)
            } label: {
              Label(model.name,systemImage: !local ? "icloud.and.arrow.down" :
                model.file == selected.file ? "checkmark" : "internaldrive")
            }
          }
        } label: { Image(systemName:"chevron.down").font(.system(size:10)) }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Modelo del intérprete · " + selected.name)
          .accessibilityLabel("Modelo del intérprete").accessibilityValue(selected.name)
      }.buttonStyle(.plain).well().disabled(busy)
      if selected.file != models[0].file {
        HStack(spacing:4) {
          Image(systemName:session.components.missing(selected.components).isEmpty ? "internaldrive" : "icloud.and.arrow.down")
          Text(selected.name).font(.system(size:10)).lineLimit(1).minimumScaleFactor(0.9)
        }.font(.caption).foregroundStyle(Color(red:0.33,green:0.36,blue:0.41)).padding(.horizontal,8)
      }
      if session.analysis.editing {
        TextEditor(text:$session.analysis.caption).frame(height:92).accessibilityLabel("Descripción del intérprete")
        HStack {
          Button {
            session.analysis.editing = false
            session.analysis.caption = ""
          } label: {
            Image(systemName:"xmark.circle")
          }.buttonStyle(.plain).help("Descartar descripción").accessibilityLabel("Descartar descripción")
          Spacer(minLength:0)
          Button("Usar descripción") {
            guard session.preserveChanges() else { return }
            session.flow.prompt = session.analysis.caption
            session.record(action:"Descripción de imagen")
          }.disabled(session.analysis.caption.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }.well().disabled(busy)
      }
    }
    Card("Puntuación CLIP","Mide la similitud de la imagen con la descripción positiva de 0 a 100. Los valores negativos se muestran como cero.",symbol:"balance") {
      Toggle(isOn:Binding(get:{ session.analysis.scoring },set:{ value in
          session.analysis.score = ""
          session.analysis.message = ""
          session.analysis.scoring = value && session.components.missing(scorer.components).isEmpty
          if value { begin(true) }
      })) {
        Text(session.analysis.scoring ? "Activado" : "Desactivado")
      }.toggleStyle(InspectorSwitch()).well().disabled(busy).accessibilityLabel("Puntuación CLIP")
      if session.analysis.scoring {
        if !session.analysis.score.isEmpty { Text(session.analysis.score).monospacedDigit().well() }
        Button("Calcular puntuación") { begin(true) }.well().disabled(busy)
      }
    }
      .onChange(of:session.components.missing(scorer.components)) { missing in
        if !missing.isEmpty { session.analysis.scoring = false }
      }
      .onAppear {
        if !session.components.missing(scorer.components).isEmpty { session.analysis.scoring = false }
      }
      .alert("Descargar componentes",isPresented:$confirm,presenting:pending) { model in
        Button("Descargar") { downloads.download(model,session:session) }
        Button("Cancelar",role:.cancel) {}
      } message: { model in
        Text(([model.name] + session.components.missing(model.components) + [session.flow.models.path]).joined(separator:"\n"))
      }
    if session.analysisWorker != nil || !session.analysis.message.isEmpty || !downloads.message.isEmpty || downloads.cancellable {
      analysisStatus
    }
  }

  private var analysisStatus: some View {
    VStack(alignment:.leading) {
      if session.analysisWorker != nil {
        ProgressView("Analizando…").controlSize(.small)
        Button("Cancelar") { session.stopAnalysis() }
      }
      if !session.analysis.message.isEmpty { Text(session.analysis.message).textSelection(.enabled) }
      if !downloads.message.isEmpty { Text(downloads.message) }
      if downloads.cancellable { Button("Cancelar descarga") { downloads.cancel() } }
    }.font(.caption).fixedSize(horizontal:false,vertical:true)
  }

  func prepare(_ model:DrawThingsCLI.WorkspaceModel) {
    if session.components.missing(model.components).isEmpty {
      session.analysis.message = ""
    } else {
      pending = model
      confirm = true
    }
  }
  func begin(_ clip: Bool) {
    guard !busy else { return }
    downloads.message = ""
    session.analysis.message = ""
    let model = clip ? scorer : selected
    guard session.components.missing(model.components).isEmpty else { prepare(model); return }
    let flow = session.flow
    let prompt = flow.prompt.trimmingCharacters(in:.whitespacesAndNewlines)
    if clip && prompt.isEmpty { session.analysis.message = "Escribe una descripción positiva."; return }
    let still = session.showingResult && session.resultImage != nil ? session.output : nil
    guard still != nil || (!session.showingResult && flow.hasReference) else {
      session.analysis.message = "Selecciona una imagen fija o pinta en el lienzo."
      return
    }
    let worker = Process()
    session.analysisWorker = worker
    session.analyzingPrompt = clip
    session.analyzing = true
    Task { @MainActor in
      defer { session.analyzing = false; session.analysisWorker = nil }
      guard session.analysisWorker === worker else { return }
      do {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:folder) }
        let image = still ?? folder.appendingPathComponent("canvas.png")
        if still == nil { try composite(flow).write(to:image) }
        let request = AnalysisRequest(directory:flow.models,image:image,prompt:clip ? prompt : nil,
          interpreter:clip ? nil : model.file)
        let value = try await request.execute(process:worker)
        guard session.analysisWorker === worker else { return }
        if clip { session.analysis.score = value } else { session.analysis.caption = value; session.analysis.editing = true }
      } catch { if session.analysisWorker === worker { session.analysis.message = error.localizedDescription } }
    }
  }
}
