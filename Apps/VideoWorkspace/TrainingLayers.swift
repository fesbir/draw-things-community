import Foundation

struct TrainingLayers {
  let count:Int
  let groups:[Int]
  let contextCount:Int
  static let titles = ["Capa de Incrustación de Latentes","Capa de Incrustación de Contexto",
    "Capa de Proyección","Capas Q, K, V","Capas de Contexto Q, K, V",
    "Capas de Salida de Atención","Capas de Salida de Contexto de Atención",
    "Capas de Adelante","Capas de Contexto de Adelante"]

  init?(_ version:String) {
    switch version {
    case "flux2_4b": contextCount = 5
    case "flux2_9b": contextCount = 8
    case "flux1": contextCount = 19
    default: contextCount = 60
    }
    switch version {
    case "flux1": count = 57; groups = Array(0...8)
    case "flux2_4b": count = 25; groups = Array(0...8)
    case "flux2_9b": count = 32; groups = Array(0...8)
    case "", "qwenImage": count = 60; groups = Array(0...8)
    case "krea2": count = 28; groups = [2,3,5,7]
    case "zImage": count = 30; groups = [0,2,3,5,7]
    case "ernieImage": count = 36; groups = [0,2,3,5,7]
    case "cosmos2_5_2b": count = 28; groups = [0,2,3,4,5,6,7]
    case "cosmos2_5_2_9b": count = 40; groups = [0,2,3,4,5,6,7]
    default: return nil
    }
  }

  func issue(layers:[Int]?,text:String) -> String? {
    guard let blocks = Self.indices(text,limit:count) else { return "Usa índices entre 0 y \(count - 1)." }
    let chosen = Set(layers ?? groups)
    if chosen.isEmpty { return "Selecciona al menos un grupo." }
    if !chosen.isSubset(of:groups) { return "Hay capas incompatibles con el modelo." }
    let indexed = chosen.subtracting([0,1,2])
    if !blocks.isEmpty && indexed.isEmpty { return "Los índices requieren al menos un grupo de bloques." }
    if !blocks.isEmpty && indexed.isSubset(of:[4,6,8]) && blocks.contains(where:{ $0 >= contextCount }) {
      return "Los bloques de contexto solo admiten índices de 0 a \(contextCount - 1)."
    }
    return nil
  }

  static func indices(_ text:String,limit:Int) -> [Int]? {
    if text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { return [] }
    guard text.count <= 1024 else { return nil }
    var result = Set<Int>()
    for piece in text.split(separator:",",omittingEmptySubsequences:false) {
      let bounds = piece.split(separator:"-",omittingEmptySubsequences:false).map {
        $0.trimmingCharacters(in:.whitespaces)
      }
      guard (1...2).contains(bounds.count), let start = Int(bounds[0]),
        let end = Int(bounds[bounds.count-1]), start >= 0, end >= start, end < limit
      else { return nil }
      result.formUnion(start...end)
    }
    return result.sorted()
  }
}

struct TrainingEMA:Codable,Equatable {
  var lower = 0.05
  var upper = 0.1
  var valid:Bool {
    lower >= 0.001 && upper <= 0.28 && Float(lower) < Float(upper)
  }
}
