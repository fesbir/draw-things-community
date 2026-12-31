import Foundation

/// Keep manual visibility choices separate from temporary space constraints.
struct PanelLayout {
  enum Side { case inspector, tools }
  private var inspector = true
  private var tools = true
  private var preferred = Side.inspector
  var width: CGFloat = 1024
  var narrow: Bool { width < 78 + 292 + 366 + 236 + 15 }
  var showsInspector: Bool { inspector && (!narrow || !tools || preferred == .inspector) }
  var showsTools: Bool { tools && (!narrow || !inspector || preferred == .tools) }

  mutating func open(_ side: Side) {
    preferred = side
    if side == .inspector { inspector = true } else { tools = true }
  }

  mutating func toggle(_ side: Side) {
    if side == .inspector && showsInspector { inspector = false }
    else if side == .tools && showsTools { tools = false }
    else { open(side) }
  }
}

enum WorkspaceDestination: String, CaseIterable {
  case projects = "Proyectos", settings = "Configuraciones", scripts = "Scripts", peft = "PEFT"
  case flows = "Flujos", models = "Modelos", layers = "Capas", performance = "Rendimiento"
  case tools = "Herramientas"

  static let primary: [Self] = [.projects, .settings, .scripts, .peft]
  static let library: [Self] = [.flows, .models, .layers]

  var inspector: Int? {
    switch self {
    case .projects: return 0
    case .settings: return 1
    case .flows: return 2
    case .scripts: return 4
    default: return nil
    }
  }

  var tool: Int? {
    switch self {
    case .tools: return 0
    case .layers: return 1
    case .performance: return 2
    default: return nil
    }
  }

  var requiresIdle: Bool { self == .models || self == .peft }
}
