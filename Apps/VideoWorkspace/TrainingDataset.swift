import Foundation
import ImageIO

struct TrainingError: LocalizedError {
  let errorDescription: String?
  init(_ message:String) { errorDescription = message }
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
  static func label(_ image:URL) -> URL { image.deletingPathExtension().appendingPathExtension("txt") }

  static func read(_ image:URL) throws -> String {
    let file = label(image)
    guard FileManager.default.fileExists(atPath:file.path) else { return "" }
    try ProjectArchive.check(file)
    return try String(contentsOf:file,encoding:.utf8)
  }

  static func revise(_ image:URL,in copy:URL,original:String,text:String) throws {
    let file = label(image)
    guard image.deletingLastPathComponent().standardizedFileURL.path == copy.standardizedFileURL.path,
      try copy.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink == false
    else { throw TrainingError("La imagen ya no está en la copia creada.") }
    try ProjectArchive.check(image)
    try ProjectArchive.check(file)
    guard try read(image) == original else {
      throw TrainingError("El texto ha cambiado en disco. Vuelve a abrir la imagen.")
    }
    try Data(text.utf8).write(to:file,options:.atomic)
  }

  static func create(_ files:[URL],in parent:URL,automatic:Bool,caption:String,
    describe:(@Sendable (URL) async throws -> String)? = nil,
    progress:@Sendable (Int) async -> Void = { _ in }) async throws -> URL {
    guard !files.isEmpty, parent.isFileURL else { throw TrainingError("Selecciona imágenes locales.") }
    let fm = FileManager.default
    let folder = parent.appendingPathComponent("LoRA-" + UUID().uuidString.prefix(8))
    try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    do {
      for (index,file) in files.enumerated() {
        try Task.checkCancellation()
        try ProjectArchive.check(file)
        guard supports(file), preview(file) != nil else { throw TrainingError("Imagen incompatible · " + file.lastPathComponent) }
        let stem = String(format:"%06d",index+1)
        let target = folder.appendingPathComponent(stem)
        let copy = target.appendingPathExtension(file.pathExtension)
        try fm.copyItem(at:file,to:copy)
        var text = automatic ? "" : caption
        if automatic { text = try read(file).trimmingCharacters(in:.whitespacesAndNewlines) }
        if automatic && text.isEmpty {
          if let describe {
            try Task.checkCancellation()
            text = try await describe(copy).trimmingCharacters(in:.whitespacesAndNewlines)
            guard !text.isEmpty else { throw TrainingError("El intérprete no devolvió texto para " + file.lastPathComponent) }
          } else { text = caption }
        }
        try Task.checkCancellation()
        try Data(text.utf8).write(to:target.appendingPathExtension("txt"),options:.withoutOverwriting)
        await progress(index+1)
      }
      try Task.checkCancellation()
      return folder
    } catch { try? fm.removeItem(at:folder); throw error }
  }
}
