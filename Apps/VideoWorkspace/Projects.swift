import SwiftUI
import UniformTypeIdentifiers
import TextHistory

extension Workspace {
  var availableProjects: [Workflow] {
    session.localProjects.filter { !session.trash.contains($0.id.uuidString) }
  }

  private func choosePrompt(_ text:String) {
    guard !session.running else { return }
    session.textHistory.append(flow.texts)
    session.flow.prompt = text
    session.textHistory.append(flow.texts)
    tools = false
    compact = false
    negative = !flow.negative.isEmpty
  }

  private func offersHistory(_ item:Workflow) -> Bool {
    item.mode == .still || session.versions.contains { $0.flow.id == item.id && $0.clip != nil }
  }

  @ViewBuilder var titleActions:some View {
    Button("Cargar proyecto…") { importProject() }
    Button("Renombrar “" + flow.name + "”") { editName(flow) }
    Button("Exportar el proyecto…") { exportProject(flow,history:true) }
    if flow.mode == .still {
      Button("Exportar instantánea SQLite…") { exportSnapshot(flow) }
    }
    if offersHistory(flow) {
      Button("Exportar historial SQLite…") { exportSnapshot(flow,history:true) }
    }
    Button("Comenzar un nuevo proyecto") { newProject() }
    Divider()
    Menu("Indicaciones integradas…") {
      ForEach(TextLibrary.builtInPrompts,id:\.self) { prompt in
        let title = prompt.count > 78 ? String(prompt.prefix(77)) + "…" : prompt
        Button(title) { choosePrompt(prompt) }.help(prompt)
      }
    }
    Divider()
    Menu("Proyectos") {
      Button("Mostrar biblioteca") { section = 0; panels.open(.inspector) }
      Divider()
      let items = availableProjects
      let labels = ProjectLabels(items)
      ForEach(items) { item in
        Button {
          openProject(item)
        } label: {
          if item.id == flow.id { Label(labels.title(item),systemImage:"checkmark") }
          else { Text(labels.title(item)) }
        }
      }
    }
    Button("Mostrar flujos") { navigate(.flows) }
    Button("Guardar flujo") { session.save() }
  }

  func createLocalProject() {
    let previous = flow.id
    newProject()
    guard flow.id != previous else { return }
    session.record(action:"Lienzo borrado")
  }

  func duplicateProject(_ item:Workflow,name:String,asFlow:Bool) {
    if !asFlow {
      let result = item.id == flow.id
        ? (session.showingResult ? session.output : session.history.entries.first(where:{ $0.id == session.currentRevision && $0.flow == item })?.output)
        : session.recentProjects.first(where:{ $0.flow.id == item.id })?.output
      if session.duplicate(Revision(flow:item,output:result),named:name) { resetZoom(0) }
      return
    }
    var copy = item
    copy.id = UUID()
    copy.name = name
    switchProject(copy)
    if flow.id == copy.id { session.save() }
  }

  func editName(_ item:Workflow,asCopy:Bool = false) {
    savingAs = asCopy
    proposedName = item.name + (asCopy ? " · copia" : "")
    renameItem = item
  }

  func openProject(_ item:Workflow) {
    guard flow.id != item.id else { return }
    if let latest = session.recentProjects.first(where:{ $0.flow.id == item.id }) {
      session.reopenProject(latest)
    } else { switchProject(item) }
    resetZoom(0)
  }

  func relink(_ old:URL) {
    let types: [UTType] = old == flow.audio ? [.audio] : old == flow.video ? [.movie] : [.image]
    guard let url = choose("Localizar " + old.lastPathComponent,types) else { return }
    if types == [.image], NSImage(contentsOf:url) == nil { session.status = "Imagen no válida"; return }
    guard session.record() else { return }
    session.flow = flow.relinked([old:url])
    session.showingResult = false
    session.record(action:"Referencia localizada")
  }

  func exportProject(_ item:Workflow, history:Bool, revision:Revision? = nil) {
    guard let folder = choose("Elegir destino del proyecto",[],directory:true) else { return }
    let name = item.name.replacingOccurrences(of:"/",with:"-").replacingOccurrences(of:":",with:"-")
    let directory = folder.appendingPathComponent(String(name.prefix(40)) + "-" + UUID().uuidString.prefix(6) + ".vwproject")
    let archive: ProjectArchive
    if let revision {
      archive = ProjectArchive(active:revision.id,entries:[revision.standalone])
    } else { archive = session.archive(item,history:history) }
    session.transferring = true
    Task { @MainActor in
      defer { session.transferring = false }
      do {
        try await Task.detached(priority:.utility) { try archive.export(to:directory) }.value
        session.status = "Proyecto exportado"
        NSWorkspace.shared.activateFileViewerSelecting([directory])
      } catch { session.status = "No se pudo exportar. " + error.localizedDescription }
    }
  }

  private func exportSnapshot(_ item:Workflow,history:Bool = false) {
    guard !session.running, !session.transferring, history || item.mode == .still else { return }
    let archive:ProjectArchive? = {
      guard history else { return nil }
      var project = session.archive(item,history:true)
      if item.id == flow.id {
        project.editor = session.textHistory.including(item.texts)
      } else if project.editor == nil, let current = project.entries.first(where:{ $0.id == project.active }) {
        project.editor = ProjectHistory(project.entries,project:item.id).prompts(at:current.id,current:current.flow.texts)
      }
      return project
    }()
    if let problem = archive?.clipExportProblem {
      session.status = problem
      return
    }
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.title = history ? "Exportar historial SQLite experimental" : "Exportar instantánea SQLite experimental"
    panel.prompt = "Exportar copia"
    panel.message = history
      ? "Incluye ramas, resultados, textos y clips por cuadros con su audio. En las versiones sin resultado se guardan las capas visibles completas, incluso las zonas fuera del lienzo. Los trazos con selección se guardan como imagen. Para conservar capas ocultas y archivos de vídeo, exporta el proyecto completo."
      : "Incluye máscara, textos, ajustes y capas visibles completas, incluso las zonas fuera del lienzo. Los trazos con selección se guardan como imagen. Para conservar capas ocultas, historial y resultados, exporta el proyecto completo."
    guard panel.runModal() == .OK, let folder = panel.url else { return }
    let prefix = history ? "Historial-" : "Lienzo-"
    let file = folder.appendingPathComponent(prefix + UUID().uuidString.prefix(8) + ".sqlite3")
    session.transferring = true
    Task { @MainActor in
      defer { session.transferring = false }
      do {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:temp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:temp) }
        let request = try await Task.detached(priority:.utility) {
          if let archive { return try NativeSnapshot.prepare(archive,in:temp,destination:file) }
          return try NativeSnapshot.prepare(item,in:temp,destination:file)
        }.value
        _ = try await request.execute(command:"--workspace-history-export")
        session.status = history ? "Historial SQLite exportado" : "Instantánea SQLite exportada"
        NSWorkspace.shared.activateFileViewerSelecting([file])
      } catch { session.status = "No se pudo exportar la copia SQLite. " + error.localizedDescription }
    }
  }

  func importProject() {
    let panel = NSOpenPanel()
    panel.title = "Cargar proyecto"
    panel.message = "Elige una carpeta .vwproject o una copia SQLite cerrada de Draw Things. La lectura de SQLite es experimental. Algunas capas, máscaras y pistas pueden quedar fuera."
    panel.canChooseFiles = true
    panel.canChooseDirectories = true
    guard panel.runModal() == .OK, let directory = panel.url else { return }
    guard session.preserveChanges() else { return }
    let models = flow.models
    session.transferring = true
    Task { @MainActor in
      defer { session.transferring = false }
      do {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let native = try directory.resourceValues(forKeys:[.isDirectoryKey]).isDirectory != true
        let archiveURL = native ? temp.appendingPathComponent("copy.vwproject") : directory
        var message = "Proyecto importado"
        if native {
          try fm.createDirectory(at:temp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        }
        defer { if native { try? fm.removeItem(at:temp) } }
        if native {
          let request = NativeHistory(source:directory,destination:archiveURL,catalog:session.catalog)
          message = try await request.execute(command:"--workspace-history").trimmingCharacters(in:.whitespacesAndNewlines)
        }
        let archive = try await Task.detached(priority:.utility) {
          try ProjectArchive.load(from:archiveURL,models:models,store:.local)
        }.value
        session.restoreImported(archive)
        resetZoom(0)
        session.status = message
      } catch { session.status = "No se pudo importar. " + error.localizedDescription }
    }
  }

  @ViewBuilder func projectActions(_ item: Workflow) -> some View {
    Button("Exportar…") { exportProject(item,history:true) }
      .help("Incluye todas las versiones, descripciones, referencias, pistas de audio y resultados")
    Button("Exportar solo esta versión…") { exportProject(item,history:false) }
    if item.mode == .still {
      Button("Exportar instantánea SQLite…") { exportSnapshot(item) }
    }
    if offersHistory(item) {
      Button("Exportar historial SQLite…") { exportSnapshot(item,history:true) }
    }
    Button("Renombrar") { editName(item) }
    Button("Duplicar") { duplicateProject(item,name:item.name + " · copia",asFlow:false) }
    Divider()
    Button("Eliminar…",role:.destructive) { pendingRemoval = item }
  }

  private var sqliteCard:some View {
    let clips = session.history.entries.compactMap(\.clip)
    let groups = Set(clips.map(\.group))
    let audio = Set(clips.filter { $0.audio != nil }.map(\.group))
    let problem = session.archive(flow,history:true).clipExportProblem
    return Card("Intercambio SQLite","Guarda una instantánea del lienzo o el historial con sus ramas. Conserva las capas visibles y la máscara. Los trazos sin selección siguen siendo editables. Formato experimental.",symbol:"externaldrive") {
      if !groups.isEmpty {
        HStack {
          Label("\(groups.count) " + (groups.count == 1 ? "clip" : "clips"),systemImage:"film")
          Spacer()
          Text(clips.count == 1 ? "1 cuadro" : "\(clips.count) cuadros")
          if !audio.isEmpty {
            Label("\(audio.count)",systemImage:"waveform").help("Clips con pista de audio")
          }
        }.font(.caption.monospacedDigit()).padding(.horizontal,9)
      }
      if let problem {
        Label(problem,systemImage:"exclamationmark.triangle").font(.caption)
          .fixedSize(horizontal:false,vertical:true).padding(.horizontal,9)
        Button("Exportar el proyecto…") { exportProject(flow,history:true) }.buttonStyle(.link).well()
      }
      Button { exportSnapshot(flow,history:true) } label: {
        Label("Exportar historial…",systemImage:"clock.arrow.circlepath")
          .frame(maxWidth:.infinity).contentShape(Rectangle())
      }.buttonStyle(.plain).well().disabled(problem != nil)
      if flow.mode == .still {
        Button { exportSnapshot(flow) } label: {
          Label("Exportar instantánea…",systemImage:"square.and.arrow.up")
            .frame(maxWidth:.infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).well()
      }
    }
  }

  var localLibrary: some View {
    let items = availableProjects
    let labels = ProjectLabels(items)
    let removed = session.localProjects.filter { session.trash.contains($0.id.uuidString) }
    let missing = flow.media.filter { !FileManager.default.isReadableFile(atPath:$0.path) }
    return VStack(alignment:.leading,spacing:10) {
      HStack {
        Label("Local",systemImage:"laptopcomputer").font(.system(size:13,weight:.semibold))
        Spacer()
        Button { localHelp.toggle() } label: { Image(systemName:localHelp ? "info.circle.fill" : "info.circle") }
          .buttonStyle(.plain).accessibilityLabel("Ayuda de proyectos locales")
      }.padding(.horizontal,9).padding(.top,7)
      if localHelp {
        Text("Aquí aparecen los proyectos guardados en este Mac.")
          .font(.system(size:10.5)).foregroundStyle(.secondary).padding(.horizontal,9)
      }
      LazyVStack(spacing:3) {
        ForEach(items) { item in
          let current = item.id == flow.id
          HStack(spacing:5) {
            Button { openProject(item) } label: {
              HStack(spacing:6) {
                Image(systemName:item.mode == .still ? "photo" : "film")
                Text(labels.title(item)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:0)
              }.frame(height:31).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(current ? .isSelected : [])
            Menu { projectActions(item) } label: { Image(systemName:"ellipsis") }
              .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
              .accessibilityLabel("Opciones de " + labels.title(item))
          }.padding(.horizontal,9).background(current ? Color.black.opacity(0.045) : .clear,in:RoundedRectangle(cornerRadius:5))
            .contextMenu { projectActions(item) }
        }
      }
      if let entry = session.versions.first(where:{ $0.id == session.currentRevision }),
        let url = entry.output, !FileManager.default.isReadableFile(atPath:url.path) {
        Card("Resultado ausente","Selecciona el archivo original para volver a enlazarlo a esta versión.") {
          Button { locateResult(entry) } label: {
            Label("Localizar " + url.lastPathComponent,systemImage:"folder.badge.questionmark").lineLimit(1)
          }.buttonStyle(.plain).well().help(url.path)
        }
      }
      if !missing.isEmpty {
        Card("Referencias ausentes","Localiza cada archivo para reparar esta versión sin borrar las capas o los trazos.") {
          ForEach(missing,id:\.self) { url in
            Button { relink(url) } label: {
              Label(url.lastPathComponent,systemImage:"folder.badge.questionmark").lineLimit(1)
            }.buttonStyle(.plain).well().help(url.path)
          }
        }
      }
      if offersHistory(flow) { sqliteCard }
      let gallery = session.recentProjects.filter { !session.trash.contains($0.flow.id.uuidString) }
      if !gallery.isEmpty {
        DisclosureGroup("Galería") {
          LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
            ForEach(gallery) { entry in
              Button { session.open(entry) } label: {
                VStack(alignment:.leading,spacing:4) {
                  RevisionThumbnail(entry:entry).frame(height:90)
                  Text(entry.flow.name).lineLimit(1).font(.headline)
                  Text(entry.date.formatted(date:.abbreviated,time:.shortened)).font(.caption2)
                    .foregroundStyle(.secondary)
                }.padding(5).background(.white,in:RoundedRectangle(cornerRadius:8))
              }.buttonStyle(.plain)
            }
          }
        }.padding(.horizontal,8)
      }
      if !removed.isEmpty {
        DisclosureGroup("Papelera (\(removed.count))") {
          ForEach(removed) { item in
            HStack {
              Text(item.name).lineLimit(1)
              Spacer()
              Button("Restaurar") { session.trash.remove(item.id.uuidString) }
            }.well()
          }
        }.padding(.horizontal,8)
      }
    }
  }
}
