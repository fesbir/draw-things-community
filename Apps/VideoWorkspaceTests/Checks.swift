import Foundation
import Metal

@main struct Checks {
  static func main() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    var flow = Workflow()
    flow.models = dir
    flow.prompt = String(repeating: "Hola, mundo. ", count: 400)
    flow.image = dir.appendingPathComponent("picture 1.png")
    flow.audio = dir.appendingPathComponent("voice.wav")
    flow.video = dir.appendingPathComponent("movement.mov")
    let adapter = dir.appendingPathComponent("minimax_h3_ref2v_turbo_8step_v1.1_768p_bf16_externa_lora_f16.ckpt")
    for url in [flow.image!, flow.audio!, flow.video!, adapter, dir.appendingPathComponent(flow.model)] {
      try Data([0]).write(to: url)
    }
    let output = dir.appendingPathComponent("out.mp4")
    for mode in flow.checkpoint.modes {
      flow.mode = mode
      let args = try flow.arguments(output: output)
      precondition(args.contains("--image") && args.contains("--offline") && args.contains("--local"))
      precondition(args.contains("--video") == (mode == .motion || mode == .joint))
      precondition(args.contains("--audio") == (mode == .voice || mode == .joint))
      precondition(args.contains("--experimental-joint-references") == (mode == .joint))
      precondition(args.contains(flow.prompt))
      let restored = try JSONDecoder().decode(Workflow.self, from: JSONEncoder().encode(flow))
      precondition(restored.mode == mode && restored.image == flow.image)
      print(mode.rawValue, "OK")
    }
    flow.mode = .joint
    flow.frames = 21
    precondition(!flow.ready)
    flow.frames = 56
    flow.video = nil
    precondition(!flow.ready)
    for kind in ["image", "avatar", "video"] {
      flow.select(Checkpoint(file: "test.ckpt", name: "Test", kind: kind))
      try Data([1]).write(to: dir.appendingPathComponent(flow.model))
      flow.negative = "blur"
      let args = try flow.arguments(output: output)
      precondition(args.contains("--negative-prompt") && !args.contains("--config-json"))
      precondition(args.contains("--image") == (kind != "image"))
      precondition(args.contains("--cfg") == (kind == "avatar"))
      flow.mode = .joint
      precondition(!flow.ready)
    }
    let sample = Sample.read(0, device: MTLCreateSystemDefaultDevice())
    print("GPU %, Metal GB, footprint GB, RSS GB, swap GB, pressure")
    print(sample.csv)
    precondition(sample.footprint != nil && sample.pressure != nil)
  }
}
