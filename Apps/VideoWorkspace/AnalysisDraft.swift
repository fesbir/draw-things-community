import Foundation

// This is transient editor state. Never serialize interpreter output into a project
// until the user applies the caption.
struct AnalysisDraft: Equatable {
  var scoring = false
  var editing = false
  var caption = ""
  var score = ""
  var message = ""

  enum Change { case none, prompt, image }

  static func change(from old:Workflow, to new:Workflow, showingResult:Bool) -> Change {
    guard old.id == new.id, old.models == new.models else { return .image }
    if !showingResult {
      guard old.width == new.width, old.height == new.height,
        old.hasBase == new.hasBase, old.hasPaint == new.hasPaint else { return .image }
      if old.hasBase && (old.image != new.image || old[.base].opacity != new[.base].opacity) {
        return .image
      }
      if old.layers != new.layers {
        func visible(_ flow:Workflow) -> [Workflow.Layer] {
          (flow.layers ?? []).filter { $0.visible && $0.opacity > 0 }.map {
            var layer = $0
            layer.name = nil
            return layer
          }
        }
        if visible(old) != visible(new) { return .image }
      }
      if old.hasPaint && (old[.paint].opacity != new[.paint].opacity ||
        (old.strokes ?? []).filter({ !$0.mask }) != (new.strokes ?? []).filter({ !$0.mask })) {
        return .image
      }
    }
    return old.prompt.trimmingCharacters(in:.whitespacesAndNewlines) ==
      new.prompt.trimmingCharacters(in:.whitespacesAndNewlines) ? .none : .prompt
  }

  mutating func invalidate(_ change:Change) {
    if change == .none { return }
    if change == .image { caption = ""; editing = false }
    score = ""
    message = ""
  }
}
