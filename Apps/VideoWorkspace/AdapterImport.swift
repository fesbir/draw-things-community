import Foundation
import DrawThingsCLILib

struct AdapterImport:Codable, LocalImportRequest {
  let directory:URL
  let source:URL
  let family:String
  let name:String
  let trigger:String
  let scale:Double

  static func run() -> Int32 {
    do {
      let request = try JSONDecoder().decode(Self.self,from:FileHandle.standardInput.readDataToEndOfFile())
      try request.install()
      print("Adaptador importado · " + request.name)
      return 0
    } catch { print(error.localizedDescription); return 1 }
  }

  func install() throws {
    let fm = FileManager.default
    guard directory.isFileURL, source.isFileURL, !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
      name.count <= 160, trigger.count <= 512, scale.isFinite, scale > 0,
      !name.contains(where:\.isNewline) else { throw TrainingError("Comprueba el nombre y la escala.") }
    try ProjectArchive.check(source)
    if source.pathExtension.lowercased() == "safetensors" { try ModelTransfer.validate(source) }
    let lock = Darwin.open(directory.path,O_RDONLY | O_DIRECTORY)
    guard lock >= 0 else { throw TrainingError("No se puede abrir la carpeta de modelos.") }
    defer { Darwin.close(lock) }
    guard flock(lock,LOCK_EX | LOCK_NB) == 0 else { throw TrainingError("La carpeta está ocupada.") }
    let registry = directory.appendingPathComponent("custom_lora.json")
    let original = fm.fileExists(atPath:registry.path) ? try Data(contentsOf:registry) : nil
    var list = [[String:Any]]()
    if let original {
      try ProjectArchive.check(registry)
      guard let previous = try JSONSerialization.jsonObject(with:original) as? [[String:Any]]
      else { throw TrainingError("El catálogo no se puede leer.") }
      list = previous
    }
    guard !list.contains(where:{ ($0["name"] as? String)?.localizedCaseInsensitiveCompare(name) == .orderedSame })
    else { throw TrainingError("Ya existe un adaptador con ese nombre.") }
    let folder = directory.appendingPathComponent(".import-" + UUID().uuidString)
    try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:folder) }
    let filename = UUID().uuidString.lowercased() + "_lora_f16.ckpt"
    let json = try DrawThingsCLI.convertAdapter(source:source,folder:folder,filename:filename,
      name:name,trigger:trigger,family:family,scale:scale)
    guard let spec = try JSONSerialization.jsonObject(with:json) as? [String:Any],
      (fm.fileExists(atPath:registry.path) ? try Data(contentsOf:registry) : nil) == original
    else { throw TrainingError("El catálogo ha cambiado. Repite la importación.") }
    list.append(spec)
    let data = try JSONSerialization.data(withJSONObject:list,options:[.prettyPrinted,.sortedKeys])
    let target = directory.appendingPathComponent(filename)
    try fm.moveItem(at:folder.appendingPathComponent(filename),to:target)
    do { try data.write(to:registry,options:.atomic) }
    catch { try? fm.removeItem(at:target); throw error }
  }
}
