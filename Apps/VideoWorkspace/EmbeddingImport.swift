import Foundation
import DrawThingsCLILib

struct EmbeddingEntry: Codable, Identifiable {
  let name: String
  let file: String
  let keyword: String
  let length: Int
  let version: String
  var digest: String? = nil
  var id: String { file }
  var family: String { DrawThingsCLI.embeddingFamily(version)?.label ?? version }
  func compatible(with base: String?) -> Bool {
    guard let base else { return false }
    return DrawThingsCLI.embeddingFamily(version)?.version == base
  }
  static func local(_ folder: URL) throws -> [EmbeddingEntry] {
    let url = folder.appendingPathComponent("custom_textual_inversions.json")
    guard FileManager.default.fileExists(atPath:url.path) else { return [] }
    let entries = try JSONDecoder().decode([Self].self,from:Data(contentsOf:url))
    return entries.filter { !$0.file.hasPrefix(".") && ($0.file as NSString).lastPathComponent == $0.file }
  }
}

struct EmbeddingImport: Codable, LocalImportRequest {
  let directory: URL
  let source: URL
  let name: String
  let keyword: String
  let communityFile: String?

  static func valid(_ keyword: String) -> Bool {
    !keyword.isEmpty && keyword.count <= 100 && keyword == keyword.lowercased() &&
      keyword.allSatisfy { $0.isLetter || $0.isNumber || "-_.".contains($0) }
  }
  static func failure(_ text: String) -> NSError {
    NSError(domain:"Embedding",code:1,userInfo:[NSLocalizedDescriptionKey:text])
  }

  static func run() -> Int32 {
    do {
      let request = try JSONDecoder().decode(Self.self,from:FileHandle.standardInput.readDataToEndOfFile())
      let entry = try request.install()
      FileHandle.standardOutput.write(Data("Importada · \(entry.name) · <\(entry.keyword)> · \(entry.family)".utf8))
      return 0
    } catch {
      FileHandle.standardOutput.write(Data(error.localizedDescription.utf8))
      return 1
    }
  }

  func install() throws -> EmbeddingEntry {
    let fm = FileManager.default
    guard directory.isFileURL, source.isFileURL, Self.valid(keyword),
      !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
      try source.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true,
      let size = try source.resourceValues(forKeys:[.fileSizeKey]).fileSize, (1...33_554_432).contains(size)
    else { throw Self.failure("Comprueba la palabra clave, el nombre y el archivo de hasta 32 MiB.") }
    let registry = directory.appendingPathComponent("custom_textual_inversions.json")
    let lock = Darwin.open(directory.path,O_RDONLY | O_DIRECTORY)
    guard lock >= 0 else { throw Self.failure("No se puede abrir la carpeta de modelos.") }
    defer { Darwin.close(lock) }
    guard flock(lock,LOCK_EX | LOCK_NB) == 0 else { throw Self.failure("La carpeta está ocupada.") }
    let previous = fm.fileExists(atPath:registry.path) ? try Data(contentsOf:registry) : nil
    var records: [[String:Any]] = []
    if let previous {
      guard let list = try JSONSerialization.jsonObject(with:previous) as? [[String:Any]] else {
        throw Self.failure("El catálogo existente no se puede leer.")
      }
      records = list
    }
    let catalog = EmbeddingEntry.community.first { $0.file == communityFile }
    let filename = catalog?.file ?? UUID().uuidString.lowercased() + "_ti_f16.ckpt"
    let destination = directory.appendingPathComponent(filename)
    guard !records.contains(where:{ ($0["keyword"] as? String)?.lowercased() == keyword || $0["file"] as? String == filename }),
      !fm.fileExists(atPath:destination.path) else { throw Self.failure("La palabra clave o el archivo ya existe.") }
    if communityFile != nil {
      guard let catalog, catalog.name == name, catalog.keyword == keyword,
        try ComponentCheck.check(source,expected:catalog.digest,progress:{ _ in }) == .verified
      else { throw Self.failure("El archivo no coincide con la huella SHA-256 del catálogo.") }
    }
    let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    try fm.createDirectory(at:scratch,withIntermediateDirectories:false)
    defer { try? fm.removeItem(at:scratch) }
    let data = try DrawThingsCLI.stageEmbedding(directory:scratch,source:source,name:name,keyword:keyword,
      filename:filename,catalogSpec:try catalog.map { try JSONEncoder().encode($0) })
    let entry = try JSONDecoder().decode(EmbeddingEntry.self,from:data)
    guard let record = try JSONSerialization.jsonObject(with:data) as? [String:Any] else {
      throw Self.failure("No se pudo preparar la ficha.")
    }
    records.append(record)
    let updated = try JSONSerialization.data(withJSONObject:records,options:[.prettyPrinted,.sortedKeys])
    let staged = scratch.appendingPathComponent(filename)
    try fm.copyItem(at:staged,to:destination)
    do {
      if let previous {
        guard try Data(contentsOf:registry) == previous else { throw Self.failure("El catálogo ha cambiado.") }
        try updated.write(to:registry,options:.atomic)
      } else {
        try updated.write(to:registry,options:.withoutOverwriting)
      }
    } catch {
      try? fm.removeItem(at:destination)
      throw error
    }
    return entry
  }

  func execute() async throws -> String { try await execute(command:"--workspace-embedding") }
}

protocol LocalImportRequest: Encodable {}

extension LocalImportRequest {
  func execute(command:String) async throws -> String {
    let request = try JSONEncoder().encode(self)
    return try await Task.detached(priority:.utility) {
      let child = Process(), input = Pipe(), output = Pipe()
      child.executableURL = Bundle.main.executableURL
      child.arguments = [command]
      child.standardInput = input
      child.standardOutput = output
      child.standardError = FileHandle.nullDevice
      try child.run()
      defer { if child.isRunning { child.terminate() } }
      try input.fileHandleForWriting.write(contentsOf:request)
      try input.fileHandleForWriting.close()
      let data = output.fileHandleForReading.readDataToEndOfFile()
      child.waitUntilExit()
      let text = String(decoding:data,as:UTF8.self)
      guard child.terminationStatus == 0 else {
        throw EmbeddingImport.failure(text.isEmpty ? "El importador no pudo leer el archivo." : text)
      }
      return text
    }.value
  }
}
