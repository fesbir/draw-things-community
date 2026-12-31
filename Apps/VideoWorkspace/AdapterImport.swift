import Foundation
import DrawThingsCLILib

struct AdapterImport:Codable, LocalImportRequest {
  let directory:URL
  let source:URL
  let family:String
  let name:String
  let trigger:String
  let scale:Double

  var metadata:Data?

  static func entry(_ url:URL) throws -> (String,Data) {
    let registry = url.deletingLastPathComponent().appendingPathComponent("custom_lora.json")
    try ProjectArchive.check(url)
    try ProjectArchive.check(registry)
    guard AdapterStorage.valid(url.lastPathComponent),
      let entries = try JSONSerialization.jsonObject(with:Data(contentsOf:registry)) as? [[String:Any]],
      let item = entries.first(where:{ $0["file"] as? String == url.lastPathComponent }),
      let title = item["name"] as? String else {
      throw TrainingError("Selecciona un .ckpt registrado en el custom_lora.json de su carpeta.")
    }
    return (title,try JSONSerialization.data(withJSONObject:item,options:.sortedKeys))
  }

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
    let filename:String
    let json:Data
    if let metadata {
      let entry = try Self.entry(source)
      filename = source.lastPathComponent
      guard entry.0 == name, entry.1 == metadata,
        !list.contains(where:{ $0["file"] as? String == filename }),
        !AdapterStorage.items(directory).contains(filename)
      else { throw TrainingError("La ficha cambió o el archivo ya está registrado.") }
      try AdapterStorage.transfer(filename,from:source.deletingLastPathComponent(),to:folder,copy:true)
      try DrawThingsCLI.verifyLocalAdapter(folder.appendingPathComponent(filename),metadata:metadata)
      json = metadata
    } else {
      filename = UUID().uuidString.lowercased() + "_lora_f16.ckpt"
      json = try DrawThingsCLI.convertAdapter(source:source,folder:folder,filename:filename,
        name:name,trigger:trigger,family:family,scale:scale)
    }
    guard let spec = try JSONSerialization.jsonObject(with:json) as? [String:Any],
      (fm.fileExists(atPath:registry.path) ? try Data(contentsOf:registry) : nil) == original
    else { throw TrainingError("El catálogo ha cambiado. Repite la importación.") }
    list.append(spec)
    let data = try JSONSerialization.data(withJSONObject:list,options:[.prettyPrinted,.sortedKeys])
    try AdapterStorage.transfer(filename,from:folder,to:directory,copy:false)
    do { try data.write(to:registry,options:.atomic) }
    catch { try AdapterStorage.transfer(filename,from:directory,to:folder,copy:false); throw error }
  }
}
