import Foundation

// Keep these rules aligned with LocalImageGenerator and ImageGeneratorUtils.
// Selection is independent of whether the weights have been downloaded.
enum BoardSupport: Equatable {
  case none, first, multiple

  init(modifier:String?,version:String) {
    switch modifier {
    case "fl2va": self = .first
    case "ref2va": self = .multiple
    case "kontext", "kontext_kv", "qwenimage_edit_plus", "qwenimage_edit_2511":
      self = ["flux1","flux2","flux2_9b","flux2_4b","flux3_5b","qwenImage","qwenImage2_1",
        "minimaxH3Image","ideogram4_6"].contains(version) ? .multiple : .none
    default: self = .none
    }
  }

  var label:String? {
    switch self {
    case .none: return nil
    case .first: return "Tablero · Una referencia"
    case .multiple: return "Tablero · Varias referencias"
    }
  }
}

struct ControlInput {
  let type:String
  let mode:String

  var readsBoard:Bool {
    switch type {
    case "controlnet","controlnetunion","controlnetlora": return mode == "shuffle"
    case "inject_kv","ipadapterplus","ipadapterfull","ipadapterfaceidplus","pulid","redux","llava": return true
    default: return false
    }
  }

  func issue(canvas:Bool,custom:Bool,board:Bool,version:String,depth:Bool = false,sketch:Bool = false,palette:Bool = false,pose:Bool = false) -> String? {
    if mode.isEmpty { return "Elige la entrada en Ajustes de Control." }
    if readsBoard {
      if board || custom && type != "inject_kv" { return nil }
      if canvas && (type == "llava" || (mode == "shuffle" && ["wan21_1_3b","wan21_14b"].contains(version))) {
        return nil
      }
      return type == "inject_kv" ? "Añade una imagen al tablero." : "Añade una referencia al tablero o una imagen de control."
    }
    switch mode {
    case "pose":
      return pose || custom ? nil : "Crea una pose en Capas o añade una imagen de control."
    case "custom","seg","segmentation","lineart","normalbae","normal bae":
      return custom ? nil : "Añade una imagen de control para esta entrada."
    case "depth":
      if depth || (canvas && type != "t2iadapter") { return nil }
      return "Añade un mapa de profundidad en Capas."
    case "color":
      guard type == "t2iadapter" else { return "Selecciona un adaptador T2I de color." }
      return canvas || palette ? nil : "Añade una paleta en Capas o una imagen en el lienzo."
    case "scribble":
      if sketch || (canvas && type != "t2iadapter") { return nil }
      return "Dibuja o importa un boceto en Capas."
    case "inpaint","ip2p","instruct pix2pix":
      return canvas ? nil : "Esta entrada necesita una imagen en el lienzo."
    case "canny","tile","gray","blur","mlsd","lowquality","low quality","softedge":
      return canvas || custom ? nil : "Añade una imagen al lienzo o a Control."
    default: return nil
    }
  }
}

struct ReferenceReport {
  var support:BoardSupport = .none
  var controlNames:[String] = []
  var issue:String?
  var count = 0
  var modelDisabled = false
  var uncertain = false

  var warning:Bool {
    issue != nil || count > 0 && (modelDisabled || support == .first && count > 1 ||
      support == .none && controlNames.isEmpty)
  }
  var message:String? {
    if let issue { return issue }
    if count == 0 { return nil }
    if modelDisabled { return "Elige un modelo para usar las referencias." }
    if support == .first && count > 1 {
      return "FL2VA solo utiliza la primera referencia activa. Cambia el orden para elegirla."
    }
    if !controlNames.isEmpty { return "Control · " + controlNames.joined(separator:", ") }
    if support != .none { return "El modelo usa las imágenes activas. La intensidad del peso puede no tener efecto." }
    return uncertain ? "No se pudo confirmar la compatibilidad del tablero con este modelo." :
      "El modelo no usa el tablero directamente. Elige otro modelo o añade una red de Control compatible."
  }
}

// LocalImageGenerator admits a v1 LoRA with Kandinsky 2.1. Samplers split
// the remaining adapters by stage only when a separate refiner is present.
struct AdapterStages {
  var base:Bool
  var refiner:Bool
  init(version:String,base:String,refiner:String?) {
    self.base = version == base || (base == "kandinsky21" && version == "v1")
    self.refiner = version == refiner
  }
  var compatible:Bool { base || refiner }
  var automaticLabel:String {
    if !compatible { return "Ninguna etapa compatible" }
    return base && refiner ? "Base y refinador" : base ? "Solo modelo base" : "Solo refinador"
  }
  var preferred:String { base && refiner ? "all" : refiner ? "refiner" : "base" }
  func accepts(_ stage:String) -> Bool {
    switch stage {
    case "base": return base
    case "refiner": return refiner
    default: return compatible
    }
  }
}
