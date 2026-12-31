import SwiftUI
import UniformTypeIdentifiers
import DrawThingsCLILib

@MainActor final class DatasetPreparation:ObservableObject {
  @Published var completed = 0
  @Published var total = 0
  @Published var stopping = false
  private var worker:Process?
  private var task:Task<Void,Never>?

  func cancel() {
    stopping = true
    task?.cancel()
    if let worker, worker.isRunning { worker.terminate() }
  }

  private func analyze(_ request:AnalysisRequest) async throws -> String {
    try Task.checkCancellation()
    let process = Process()
    worker = process
    defer { worker = nil }
    return try await request.execute(process:process)
  }

  func start(_ files:[URL],parent:URL,automatic:Bool,caption:String,model:String?,session:Session) {
    guard !session.preparingDataset, session.trainingWorker == nil else { return }
    let directory = session.flow.models
    if model != nil {
      guard !session.analyzing, !session.running, session.service == nil, !session.analysisDownloads.busy else {
        session.trainingMessage = "Detén el servidor o espera a que termine el trabajo actual."
        return
      }
      session.analyzing = true
    }
    session.trainingMessage = ""
    session.preparingDataset = true
    total = files.count
    completed = 0
    stopping = false
    task = Task {
      defer {
        if model != nil { session.analyzing = false }
        session.preparingDataset = false
        task = nil
      }
      do {
        var describe:(@Sendable (URL) async throws -> String)?
        if let model {
          describe = { [self] url in
            try await analyze(AnalysisRequest(directory:directory,image:url,prompt:nil,interpreter:model))
          }
        }
        let output = try await TrainingDataset.create(files,in:parent,automatic:automatic,
          caption:caption,describe:describe,progress:{ [self] count in await self.update(count) })
        session.createdDataset = output
        session.training.dataset = output
      } catch {
        session.trainingMessage = Task.isCancelled ? "Preparación cancelada." : error.localizedDescription
      }
    }
  }

  private func update(_ count:Int) { completed = count }
}

struct TrainingDatasetPanel:View {
  @ObservedObject var session:Session
  @StateObject private var job = DatasetPreparation()
  @ObservedObject private var downloads:ModelOperations
  @ViewState private var fixed = true
  @ViewState private var interpreter = "moondream1_q6p.ckpt"
  @ViewState private var confirm = false
  private var model:DrawThingsCLI.WorkspaceModel? {
    fixed ? nil : DrawThingsCLI.captionModels.first { $0.file == interpreter }
  }
  private var missing:Bool {
    guard let model else { return false }
    return !session.components.missing(model.components).isEmpty
  }

  init(session:Session) {
    self.session = session
    downloads = session.analysisDownloads
  }
  @ViewState private var caption = "a photograph"
  private var preparing:Bool { session.preparingDataset }
  @ViewState private var selected:URL?
  @ViewState private var examples = [URL]()

  private func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.title = "Abrir conjunto de datos"
    if panel.runModal() == .OK {
      session.createdDataset = nil
      session.training.dataset = panel.url
    }
  }

  private func create() {
    let files = NSOpenPanel()
    files.title = "Seleccionar imágenes"
    files.allowedContentTypes = [.image]
    files.allowsMultipleSelection = true
    guard files.runModal() == .OK, !files.urls.isEmpty else { return }
    let target = NSOpenPanel()
    target.title = "Guardar una copia del conjunto de datos"
    target.message = "Elige la carpeta donde crear un conjunto nuevo. Las imágenes y los textos originales se conservarán."
    target.canChooseDirectories = true
    target.canChooseFiles = false
    target.canCreateDirectories = true
    guard target.runModal() == .OK, let parent = target.url else { return }
    job.start(files.urls,parent:parent,automatic:!fixed,caption:caption,model:model?.file,session:session)
  }

  var body:some View {
    if preparing {
      HStack {
        ProgressView(value:Double(job.completed),total:Double(max(1,job.total)))
        Text("\(job.completed) de \(job.total)").monospacedDigit()
        Button(job.stopping ? "Cancelando…" : "Cancelar") { job.cancel() }.disabled(job.stopping)
      }.controlSize(.small)
    }
    if !fixed && !downloads.message.isEmpty {
      HStack {
        Text(downloads.message).font(.caption).lineLimit(3)
        if downloads.cancellable { Button("Cancelar descarga") { downloads.cancel() } }
      }
    }
    VStack(spacing:18) {
      VStack(alignment:.leading,spacing:9) {
        Text("Auto Completar Indicación").font(.system(size:15,weight:.semibold)).padding(.leading,9)
        HStack {
          HStack(spacing:0) {
            ForEach([true,false],id:\.self) { value in
              Button { fixed = value } label: {
                Text(value ? "Fijo" : "Automático").font(.system(size:12))
                  .frame(maxWidth:.infinity,minHeight:26).background(fixed == value ? Color.white : .clear,in:Capsule())
                  .contentShape(Capsule())
              }.buttonStyle(.plain).accessibilityAddTraits(fixed == value ? .isSelected : [])
            }
          }.padding(2).frame(width:157).background(.black.opacity(0.04),in:Capsule())
          if fixed {
            TextField("Descripción predeterminada",text:$caption).textFieldStyle(.plain).well()
          } else {
            Picker("Intérprete de imagen",selection:$interpreter) {
              Text("Solo archivos .txt").tag("")
              ForEach(DrawThingsCLI.captionModels,id:\.file) { item in
                Text(item.name).tag(item.file)
              }
            }.labelsHidden().frame(maxWidth:.infinity)
          }
        }
        if !fixed {
          if let model {
            Text("Se conservan los textos .txt. \(model.name) describirá las imágenes sin texto en este Mac al crear el conjunto. Se utilizará la GPU.").font(.caption).foregroundStyle(.secondary)
            if missing {
              Button("Descargar componentes de " + model.name + "…") { confirm = true }
            }
          } else {
            TextField("Descripción si falta el archivo .txt",text:$caption).textFieldStyle(.plain).well()
            Text("Se usa esta descripción cuando el texto .txt falta o está vacío.").font(.caption).foregroundStyle(.secondary)
          }
        }
      }.padding(10).padding(.top,7).overlay(RoundedRectangle(cornerRadius:12).stroke(.black.opacity(0.11)))
      HStack {
        VStack(alignment:.leading,spacing:3) {
          Text(session.training.dataset?.lastPathComponent ?? "Todavía no has añadido ninguna imagen").font(.system(size:13,weight:.semibold)).lineLimit(1)
          Text("Crea un conjunto con copias de tus imágenes y sus descripciones.").font(.system(size:10)).foregroundStyle(.secondary)
        }
        Spacer()
        Button(action:create) {
          Label("Crear",systemImage:"camera").font(.system(size:13,weight:.semibold)).padding(.horizontal,12).frame(height:31)
            .foregroundStyle(.white).background(Color(white:0.16),in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain).disabled(missing || selected != nil)
      }.padding(.horizontal,18).frame(minHeight:69).overlay(RoundedRectangle(cornerRadius:12).stroke(.black.opacity(0.11)))
      HStack {
        Button("Abrir carpeta existente…",action:chooseFolder).help("Usa las imágenes y sus archivos .txt sin modificarlos.")
        if let folder = session.training.dataset {
          Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
          Button("Quitar") { session.training.dataset = nil }
        }
        Spacer()
      }.controlSize(.small).disabled(selected != nil)
      if !examples.isEmpty {
        Text("El intérprete puede inventar detalles. Selecciona cada imagen para revisar su descripción antes de entrenar.").font(.caption).foregroundStyle(.secondary)
        if let selected, examples.contains(selected) {
          CaptionReview(session:session,url:selected,close:{ self.selected = nil }).id(selected)
        }
        LazyVGrid(columns:[GridItem(.adaptive(minimum:76))]) {
          ForEach(examples,id:\.self) { url in DatasetThumbnail(url:url) { selected = url }.disabled(selected != nil) }
        }
      }
    }.disabled(preparing || downloads.busy)
      .alert("Descargar componentes",isPresented:$confirm,presenting:model) { item in
        Button("Descargar") { downloads.download(item,session:session) }
        Button("Cancelar",role:.cancel) {}
      } message: { item in
        Text(([item.name] + session.components.missing(item.components) + [session.flow.models.path]).joined(separator:"\n"))
      }
      .task(id:session.training.dataset) {
        selected = nil
        examples = []
        guard let folder = session.training.dataset else { return }
        let urls = await Task.detached(priority:.utility) {
          ((try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? [])
            .filter { TrainingDataset.supports($0) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        }.value
        if !Task.isCancelled { examples = urls }
      }
  }
}

private struct CaptionReview:View {
  @ObservedObject var session:Session
  let url:URL
  let close:() -> Void
  @ViewState private var original:String?
  @ViewState private var draft = ""
  @ViewState private var issue = ""

  private var editable:Bool { session.createdDataset != nil && session.createdDataset == session.training.dataset }

  var body:some View {
    VStack(alignment:.leading,spacing:8) {
      HStack {
        Text(url.lastPathComponent).lineLimit(1).font(.headline)
        Spacer()
        Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
      }
      HStack {
        DatasetThumbnail(url:url) { NSWorkspace.shared.activateFileViewerSelecting([url]) }.frame(width:100)
        if editable && original != nil {
          TextEditor(text:$draft).frame(height:90).accessibilityLabel("Descripción de la copia")
        } else {
          ScrollView { Text(draft.isEmpty ? "Sin descripción" : draft).textSelection(.enabled) }.frame(height:90)
        }
      }
      if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
      HStack {
        if !editable { Text("Carpeta existente · Solo lectura").foregroundStyle(.secondary) }
        Spacer()
        Button(editable && draft != original ? "Descartar cambios" : "Cerrar descripción",action:close)
        if editable {
          Button("Guardar en la copia") {
            guard let folder = session.createdDataset, let original else { return }
            do {
              try TrainingDataset.revise(url,in:folder,original:original,text:draft)
              session.trainingReview = nil
              session.trainingMessage = "Descripción guardada. Vuelve a validar el conjunto."
              close()
            } catch { issue = error.localizedDescription }
          }.disabled(original == nil || original == draft)
        }
      }
    }.padding(10).background(.white,in:RoundedRectangle(cornerRadius:10))
      .task(id:url) {
        do { draft = try TrainingDataset.read(url); original = draft }
        catch { issue = error.localizedDescription }
      }
  }
}

private struct DatasetThumbnail:View {
  let url:URL
  let select:() -> Void
  @ViewState private var thumbnail:CGImage?
  var body:some View {
    Button(action:select) {
      ZStack {
        Color.gray.opacity(0.09)
        if let thumbnail { Image(decorative:thumbnail,scale:1).resizable().scaledToFit() }
      }.frame(height:76).clipShape(RoundedRectangle(cornerRadius:6))
    }.buttonStyle(.plain).help(url.lastPathComponent).accessibilityLabel(url.lastPathComponent)
      .task(id:url) {
        let image = await Task.detached(priority:.utility) { TrainingDataset.preview(url) }.value
        if !Task.isCancelled { thumbnail = image }
      }
  }
}
