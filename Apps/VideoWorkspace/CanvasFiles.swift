import AppKit
import SwiftUI
import Photos
import PhotosUI

enum ImageDestination { case base, mask, layer, mood, depth, control, sketch, palette }

struct PhotoSelection: ViewModifier {
  @Binding var presented: Bool
  @ViewState var item: PhotosPickerItem?
  let receive: (Data?) -> Void

  func body(content: Content) -> some View {
    content.photosPicker(isPresented:$presented,selection:$item,matching:.images)
      .task(id:item) {
        guard let item else { return }
        let data = try? await item.loadTransferable(type:Data.self)
        guard !Task.isCancelled else { return }
        receive(data)
        self.item = nil
      }
  }
}

extension Workspace {
  func receiveImage(_ url: URL, as destination: ImageDestination) {
    guard !session.running, let source = NSImage(contentsOf:url) else {
      session.status = "No se puede abrir la imagen"
      return
    }
    switch destination {
    case .base: session.setImage(url)
    case .mood:
      guard session.preserveChanges() else { return }
      session.flow.moodboard = (flow.moodboard ?? []) + [Workflow.Mood(url:url)]
      session.record(action:"Referencia añadida")
      right = 4
      panels.open(.tools)
    case .layer:
      guard session.record() else { return }
      if !flow.hasReference && flow.mode == .still { session.flow.strength = 0.75 }
      session.flow.layers = (flow.layers ?? []) + [Workflow.Layer(url:url)]
      session.showingResult = false
      session.record(action:"Capa añadida")
    case .palette: importPalette(source)
    case .sketch:
      guard (try? rasterMask(url,darkInk:true)) != nil, session.preserveChanges() else { return }
      session.flow.sketch = Workflow.Sketch(image:url)
      session.redoSketch = []
      session.record(action:"Boceto importado")
      right = 1
      panels.open(.tools)
      editSketch()
    case .control:
      guard session.preserveChanges() else { return }
      session.flow.setControlImage(url)
      session.record(action:"Imagen de control")
      right = 1
      panels.open(.tools)
    case .depth:
      guard session.preserveChanges() else { return }
      session.flow.depthImage = url
      session.flow.depthDisabled = nil
      session.record(action:"Mapa de profundidad")
      right = 1
      panels.open(.tools)
    case .mask:
      guard flow.mode == .still, flow.hasReference, (try? rasterMask(url)) != nil,
        session.record() else { return }
      session.flow.maskPlane = nil
      session.flow.packedMask = nil
      session.flow.maskImage = url
      session.flow.strokes?.removeAll { $0.mask }
      session.redoStrokes = []
      session.showingResult = false
      session.record(action:"Máscara importada")
      session.status = "Blanco para generar, negro para proteger"
    }
  }

  func saveReference(_ bytes: Data, extension suffix: String) throws -> URL {
    let dir = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,
      appropriateFor:nil,create:true).appendingPathComponent(Bundle.main.bundleIdentifier ?? "VideoWorkspace")
      .appendingPathComponent("Referencias")
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    let url = dir.appendingPathComponent(UUID().uuidString).appendingPathExtension(suffix)
    try bytes.write(to:url,options:.atomic)
    return url
  }

  func importData(_ bytes:Data?, as destination:ImageDestination) {
    guard let bytes, let image = NSImage(data:bytes), let tiff = image.tiffRepresentation else {
      session.status = "No se encontró una imagen válida"
      return
    }
    if destination == .palette { importPalette(image); return }
    do {
      let url = try saveReference(tiff,extension:"tiff")
      receiveImage(url,as:destination)
    } catch { session.status = error.localizedDescription }
  }

  func pastePhoto(_ destination:ImageDestination = .base) {
    importData(NSImage(pasteboard:.general)?.tiffRepresentation,as:destination)
  }

  @ViewBuilder func sourceOptions(_ destination:ImageDestination) -> some View {
    Button(destination == .mask ? "Máscara desde Fotos…" : "Seleccionar desde Fotos…") {
      photoDestination = destination
      pickingPhoto = true
    }
    Button(destination == .mask ? "Máscara desde archivos…" : "Seleccionar desde archivos…") {
      if let url = choose("Seleccionar imagen",[.image]) { receiveImage(url,as:destination) }
    }
    Button(destination == .mask ? "Pegar como máscara" : "Pegar") { pastePhoto(destination) }
  }

  var importMenu: some View {
    Menu {
      sourceOptions(.base)
      Divider()
      Menu("Máscara…") { sourceOptions(.mask) }.disabled(flow.mode != .still || !flow.hasReference)
      Menu("Paleta de color…") { sourceOptions(.palette) }
      Menu("Boceto…") { sourceOptions(.sketch) }
      Menu("Imagen de control…") { sourceOptions(.control) }
      Menu("Mapa de profundidad…") { sourceOptions(.depth) }
      Menu("Agregar imagen…") { sourceOptions(.layer) }
      Menu("Añadir al tablero…") { sourceOptions(.mood) }
    } label: { Image(systemName:"chevron.down") }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Opciones de importación")
  }

  var canvasLocation: CanvasLocation {
    CanvasLocation(fit:fit,zoom:session.zoom,x:canvasPan.width,y:canvasPan.height)
  }

  func boardFrame(_ size:CGSize) -> CGRect {
    canvasLocation.frame(flow,viewport:size)
  }

  var canExport: Bool { session.showingResult ? session.resultImage != nil : flow.hasReference }

  func exportBytes(_ visible:Bool) throws -> Data {
    let bytes: Data
    if session.showingResult {
      guard let url = session.output, session.resultImage != nil else { throw CocoaError(.fileReadUnknown) }
      bytes = try Data(contentsOf:url)
    } else { bytes = try composite(flow) }
    return visible ? try CanvasLocation.crop(bytes,frame:boardFrame(viewport),viewport:viewport) : bytes
  }

  func exportPhoto(_ visible:Bool = false) {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.png]
    if panel.runModal() == .OK, let url = panel.url {
      do { try exportBytes(visible).write(to:url,options:.atomic) }
      catch { session.status = error.localizedDescription }
    }
  }

  func addToPhotos(_ visible:Bool) {
    guard Bundle.main.object(forInfoDictionaryKey:"NSPhotoLibraryAddUsageDescription") != nil else {
      session.status = "Abre el paquete de la aplicación para guardar en Fotos"
      return
    }
    Task { @MainActor in
      do {
        let data = try exportBytes(visible)
        let permission = await PHPhotoLibrary.requestAuthorization(for:.addOnly)
        guard permission == .authorized || permission == .limited else {
          session.status = "Sin permiso para añadir imágenes a Fotos"
          return
        }
        try await PHPhotoLibrary.shared().performChanges {
          PHAssetCreationRequest.forAsset().addResource(with:.photo,data:data,options:nil)
        }
        session.status = "Imagen guardada en Fotos"
      } catch { session.status = error.localizedDescription }
    }
  }

  @ViewBuilder func saveOptions(_ visible:Bool) -> some View {
    Button("Guardar en Fotos…") { addToPhotos(visible) }
    Button("Guardar en Archivos…") { exportPhoto(visible) }
    Button("Copiar") {
      do {
        let png = try exportBytes(visible)
        NSPasteboard.general.clearContents()
        session.status = NSPasteboard.general.setData(png,forType:.png) ? "Imagen copiada" : "Error al copiar"
      } catch { session.status = error.localizedDescription }
    }
  }

  var saveMenu: some View {
    Menu {
      saveOptions(false)
      Menu("Guardar región visible…") { saveOptions(true) }
        .disabled(!boardFrame(viewport).intersects(CGRect(origin:.zero,size:viewport)))
    } label: { Image(systemName:"chevron.down") }
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Opciones de exportación")
  }

  func copyLocation() {
    let location = canvasLocation
    guard location.valid, let bytes = try? JSONEncoder().encode(location) else { return }
    NSPasteboard.general.clearContents()
    if NSPasteboard.general.setData(bytes,forType:.init("com.fesbir.workspace.location")) {
      session.status = "Ubicación copiada"
    }
  }

  func pasteLocation() {
    guard let bytes = NSPasteboard.general.data(forType:.init("com.fesbir.workspace.location")),
      bytes.count < 1024, let location = try? JSONDecoder().decode(CanvasLocation.self,from:bytes),
      location.valid else { session.status = "No hay una ubicación de Video Workspace"; return }
    fit = location.fit
    session.zoom = location.zoom
    canvasPan = CGSize(width:location.x,height:location.y)
    session.status = "Ubicación aplicada"
  }
}
