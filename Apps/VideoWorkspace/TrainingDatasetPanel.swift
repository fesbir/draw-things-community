import SwiftUI
import UniformTypeIdentifiers

struct TrainingDatasetPanel:View {
  @ObservedObject var session:Session
  @ViewState private var fixed = true
  @ViewState private var caption = "a photograph"
  private var preparing:Bool { session.preparingDataset }
  @ViewState private var examples = [URL]()

  private func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.title = "Abrir conjunto de datos"
    if panel.runModal() == .OK { session.training.dataset = panel.url }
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
    let sources = files.urls, text = caption, automatic = !fixed
    session.preparingDataset = true
    Task { @MainActor in
      defer { session.preparingDataset = false }
      do {
        let folder = try await Task.detached(priority:.utility) {
          try TrainingDataset.create(sources,in:parent,automatic:automatic,caption:text)
        }.value
        session.training.dataset = folder
      } catch { session.trainingMessage = error.localizedDescription }
    }
  }

  var body:some View {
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
          TextField("Descripción predeterminada",text:$caption).textFieldStyle(.plain).well()
        }
        if !fixed {
          Text("Al crear, se usa el texto .txt de cada imagen. Si falta, se aplica la descripción predeterminada.").font(.caption).foregroundStyle(.secondary)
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
        }.buttonStyle(.plain)
      }.padding(.horizontal,18).frame(minHeight:69).overlay(RoundedRectangle(cornerRadius:12).stroke(.black.opacity(0.11)))
      HStack {
        Button("Abrir carpeta existente…",action:chooseFolder).help("Usa las imágenes y sus archivos .txt sin modificarlos.")
        if let folder = session.training.dataset {
          Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
          Button("Quitar") { session.training.dataset = nil }
        }
        Spacer()
        if preparing { ProgressView().controlSize(.small) }
      }.controlSize(.small)
      if !examples.isEmpty {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:76))]) {
          ForEach(examples,id:\.self) { url in DatasetThumbnail(url:url) }
        }
      }
    }.disabled(preparing)
      .task(id:session.training.dataset) {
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

private struct DatasetThumbnail:View {
  let url:URL
  @ViewState private var thumbnail:CGImage?
  var body:some View {
    Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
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
