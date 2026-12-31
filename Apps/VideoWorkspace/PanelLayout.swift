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
