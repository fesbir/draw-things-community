import SwiftUI
import AppKit

struct EmbeddingCard: View {
  @ObservedObject var session: Session
  @Binding var negative: Bool
  @ViewState private var showing = false
  var body: some View {
    Card("T.I. Embedding","Las inversiones textuales asocian una palabra clave a un concepto aprendido. Puedes insertarlas en la descripción positiva o negativa de un modelo compatible.") {
      Button { showing = true } label: {
        HStack { Spacer(); Text("Gestionar..."); Spacer() }.well()
      }.buttonStyle(.plain).disabled(session.running || session.analyzing)
    }.sheet(isPresented:$showing) { EmbeddingPanel(session:session,negative:$negative) }
  }
}

private struct EmbeddingPanel: View {
  @ObservedObject var session: Session
  @Binding var negative: Bool
  @Environment(\.dismiss) private var dismiss
  @ViewState private var importing = false
  @ViewState private var installed: [EmbeddingEntry] = []
  @ViewState private var source: URL?
  @ViewState private var remote = false
  @ViewState private var address = ""
  @ViewState private var name = ""
  @ViewState private var keyword = ""
  @ViewState private var pending: EmbeddingEntry?
  @ViewState private var confirm = false
  @ViewState private var message = ""
  @ViewState private var busy = false
  @ViewState private var help = true
  @ViewState private var hiddenTips = Set<String>()
  private let accent = Color(red:0.99,green:0.37,blue:0.3)
  private var base: String? { session.models.first { $0.file == session.flow.model }?.version }
  private var word: String { keyword.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() }
  private var title: String { name.trimmingCharacters(in:.whitespacesAndNewlines) }
  private var chosen: URL? {
    if let pending { return URL(string:"https://static.libnnc.org/" + pending.file) }
    guard remote else { return source }
    guard let url = URL(string:address),url.scheme == "https",url.host != nil,
      url.user == nil,url.password == nil else { return nil }
    return url
  }

  private func readLocal() {
    do { installed = try EmbeddingEntry.local(session.flow.models) }
    catch { message = "No se pudo leer custom_textual_inversions.json." }
  }

  private func install() {
    guard let url = chosen, !busy else { return }
    let entry = pending
    let display = entry?.name ?? title, key = entry?.keyword ?? word
    let folder = session.flow.models
    busy = true
    message = url.isFileURL ? "Comprobando archivo…" : "Descargando…"
    Task {
      defer { busy = false; pending = nil }
      var temporary: URL?
      defer { if let temporary { try? FileManager.default.removeItem(at:temporary) } }
      do {
        if !url.isFileURL {
          let client = URLSession(configuration:.ephemeral)
          defer { client.finishTasksAndInvalidate() }
          let (file,response) = try await client.download(from:url,delegate:EmbeddingTransfer())
          temporary = file
          guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https"
          else { throw URLError(.badServerResponse) }
        }
        message = "Validando la incrustación…"
        let request = EmbeddingImport(directory:folder,source:temporary ?? url,name:display,
          keyword:key,communityFile:entry?.file)
        message = try await request.execute()
        session.reload(folder,restoring:true)
        readLocal()
        importing = false
        name = ""; keyword = ""; source = nil; remote = false; address = ""
      } catch { message = error.localizedDescription }
    }
  }

  private func insert(_ entry: EmbeddingEntry, minus: Bool) {
    let token = "<\(entry.keyword)>"
    let text = minus ? session.flow.negative : session.flow.prompt
    let updated = text + (text.isEmpty || text.last?.isWhitespace == true ? "" : " ") + token
    if minus { session.flow.negative = updated; negative = true }
    else { session.flow.prompt = updated }
    dismiss()
  }

  var body: some View {
    VStack(spacing:0) {
      HStack {
        Text("T.I. Embedding").font(.system(size:14,weight:.semibold))
        Spacer()
        Button { dismiss() } label: { Image(systemName:"xmark").font(.title3) }
          .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Cerrar")
      }.padding(.horizontal,18).frame(height:40)
      Divider()
      if importing { form } else { catalog }
      if !message.isEmpty {
        HStack {
          if busy { ProgressView().controlSize(.small) }
          Text(message).font(.caption).lineLimit(3).textSelection(.enabled)
        }.padding(.horizontal,16).padding(.vertical,3)
      }
      HStack(spacing:0) {
        ForEach([false,true],id:\.self) { page in
          Button { importing = page; message = ""; pending = nil } label: {
            VStack(spacing:4) {
              Image(systemName:page ? "square.and.arrow.down" : "list.bullet").font(.system(size:15))
              Text(page ? "Importar" : "Incrustaciones T.I.").font(.system(size:9,weight:.semibold))
            }.frame(width:103,height:41).foregroundStyle(page == importing ? accent : .primary)
              .background(page == importing ? Color.black.opacity(0.07) : .clear,in:Capsule())
          }.buttonStyle(.plain)
        }
      }.padding(3).background(.thinMaterial,in:Capsule())
        .overlay(Capsule().stroke(.black.opacity(0.1))).padding(.vertical,10)
    }.frame(width:478,height:524).background(Color(red:0.955,green:0.96,blue:0.97))
      .disabled(busy).interactiveDismissDisabled(busy).onAppear { readLocal() }
      .alert("Importar T.I. Embedding",isPresented:$confirm) {
        Button("Cancelar",role:.cancel) { pending = nil }
        Button(chosen?.isFileURL == true ? "Importar" : "Descargar e importar") { install() }
      } message: {
        Text((pending?.name ?? title) + " · <" + (pending?.keyword ?? word) + ">\n" +
          (chosen?.host ?? chosen?.lastPathComponent ?? "") + "\n\nSe añadirá la incrustación a " +
          session.flow.models.path + (pending == nil ? "\nUsa solo archivos de confianza." : "\nSe verificará SHA-256."))
      }
  }

  private var catalog: some View {
    ScrollView {
      LazyVStack(alignment:.leading,spacing:0) {
        if !installed.isEmpty {
          Label("En la carpeta",systemImage:"laptopcomputer").font(.headline).padding(.bottom,6)
          ForEach(installed) { entry in row(entry,local:true) }
        }
        HStack {
          Label("Incrustaciones T.I. comunitarias",systemImage:"person.2.fill").font(.headline)
          Spacer()
          Button { help.toggle() } label: { Image(systemName:help ? "info.circle.fill" : "info.circle") }
            .buttonStyle(.plain).accessibilityLabel("Ayuda del catálogo")
        }.padding(.vertical,6)
        if help {
          Text("Aquí aparecen las incrustaciones T.I. publicadas por la comunidad.")
            .font(.system(size:10)).foregroundStyle(.secondary).padding(.bottom,10)
        }
        ForEach(EmbeddingEntry.community) { entry in
          if !installed.contains(where:{ $0.file == entry.file }) { row(entry,local:false) }
        }
      }.padding(.horizontal,15).padding(.top,10)
    }
  }

  private func row(_ entry: EmbeddingEntry,local: Bool) -> some View {
    let colors: [Color] = [accent,Color(red:0.74,green:0.54,blue:0.31),
      Color(red:1,green:0.65,blue:0.15),Color(red:0.19,green:0.85,blue:0.84),
      Color(red:0.96,green:0.48,blue:0.76),Color(red:0.79,green:0.69,blue:0.31),
      Color(red:0.96,green:0.48,blue:0.76),Color(red:0.32,green:0.89,blue:0.32),.purple]
    let index = EmbeddingEntry.community.firstIndex { $0.file == entry.file } ?? 8
    let file = session.flow.models.appendingPathComponent(entry.file)
    return HStack(spacing:9) {
      ZStack {
        Image(systemName:"hexagon").font(.system(size:17))
        Image(systemName:"person").font(.system(size:9))
      }.foregroundStyle(.white)
        .frame(width:37,height:37).background(colors[index % colors.count],in:RoundedRectangle(cornerRadius:9))
      VStack(alignment:.leading,spacing:4) {
        Text(entry.name).font(.system(size:13,weight:.medium)).lineLimit(1)
        Text(entry.family + (local ? " · <\(entry.keyword)>" : "")).font(.system(size:10))
          .foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer()
      if local {
        let present = FileManager.default.isReadableFile(atPath:file.path)
        let compatible = entry.compatible(with:base)
        Menu(present ? (compatible ? "Insertar" : "Otra arquitectura") : "Ausente") {
          Button("Descripción positiva") { insert(entry,minus:false) }.disabled(!compatible || !present)
          Button("Descripción negativa") { insert(entry,minus:true) }.disabled(!compatible || !present)
          Button("Copiar palabra clave") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("<\(entry.keyword)>",forType:.string)
          }
          Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }.disabled(!present)
        }.fixedSize().controlSize(.small)
      } else {
        Button { pending = entry; confirm = true } label: {
          Image(systemName:"icloud.and.arrow.down").font(.system(size:13,weight:.light)).frame(width:20,height:30)
        }.buttonStyle(.plain).accessibilityLabel("Descargar " + entry.name).help("<\(entry.keyword)>")
      }
    }.frame(height:44.5)
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK,let url = panel.url else { return }
    source = url; remote = false
    let stem = url.deletingPathExtension().lastPathComponent
    name = stem
    keyword = stem.lowercased().replacingOccurrences(of:" ",with:"_")
  }

  private func fieldHelp(_ label: String,_ note: String) -> some View {
    VStack(alignment:.leading,spacing:9) {
      HStack {
        Text(label).font(.system(size:12.5,weight:.semibold))
        Spacer()
        Button {
          if !hiddenTips.insert(label).inserted { hiddenTips.remove(label) }
        } label: {
          Image(systemName:hiddenTips.contains(label) ? "info.circle" : "info.circle.fill")
            .font(.system(size:10)).foregroundStyle(.secondary)
        }.buttonStyle(.plain).accessibilityLabel("Ayuda de " + label).help(note)
      }
      if !hiddenTips.contains(label) {
        Text(note).font(.system(size:10)).foregroundStyle(.secondary)
          .fixedSize(horizontal:false,vertical:true)
      }
    }.padding(.horizontal,9)
  }

  private var form: some View {
    VStack(alignment:.leading,spacing:12) {
      ScrollView {
        VStack(alignment:.leading,spacing:9) {
          fieldHelp("Archivo descargado","Elige un archivo SafeTensors o PyTorch ZIP de confianza o introduce una URL HTTPS. Se admiten incrustaciones de hasta 32 MiB para Stable Diffusion v1, v2 y SDXL Base.")
          Menu {
            Button("Elegir archivo…") { choose() }
            Button("Introducir URL…") { remote = true }
          } label: { Text(remote ? "URL HTTPS" : source?.lastPathComponent ?? "–") }
            .menuStyle(.borderlessButton).well()
          if remote { TextField("https://",text:$address).textFieldStyle(.plain).well()
            .overlay(RoundedRectangle(cornerRadius:6).stroke(.black.opacity(0.1)).allowsHitTesting(false)) }
          fieldHelp("Nombre","Nombre que aparecerá en la lista de inversiones textuales.").padding(.top,9)
          TextField("Ingresa un nombre…",text:$name).textFieldStyle(.plain).well()
            .overlay(RoundedRectangle(cornerRadius:6).stroke(.black.opacity(0.1)).allowsHitTesting(false))
          fieldHelp("Palabra clave","Activa la incrustación en la descripción mediante <palabra_clave>.").padding(.top,9)
          TextField("Ingresa una palabra clave…",text:$keyword).textFieldStyle(.plain).well()
            .overlay(RoundedRectangle(cornerRadius:6).stroke(.black.opacity(0.1)).allowsHitTesting(false))
          if !keyword.isEmpty && !EmbeddingImport.valid(word) {
            Text("Usa letras, cifras, punto, guion o guion bajo, sin espacios.").font(.caption).foregroundStyle(.orange)
          }
        }.padding(.top,18).padding(.horizontal,1)
      }
      HStack {
        Spacer()
        Button { pending = nil; confirm = true } label: {
          Label("Importar T.I. Embedding",systemImage:"square.and.arrow.down")
            .padding(.horizontal,12).frame(height:31).foregroundStyle(.white)
            .background(Color(white:0.17),in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain).disabled(chosen == nil || title.isEmpty || !EmbeddingImport.valid(word))
      }
    }.padding(.horizontal,16).padding(.bottom,5)
  }
}

private final class EmbeddingTransfer: NSObject, URLSessionDownloadDelegate {
  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL) {}

  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
    if max(totalBytesWritten,totalBytesExpectedToWrite) > 33_554_432 { downloadTask.cancel() }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void) {
    completionHandler(request.url?.scheme == "https" ? request : nil)
  }
}
