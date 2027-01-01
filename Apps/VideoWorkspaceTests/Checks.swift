import AppKit
import AVFoundation
import Foundation
import Metal

@main struct Checks {
  static func main() async throws {
    precondition(TrainingLayers.indices("0-3, 2, 5",limit:6) == [0,1,2,3,5])
    for invalid in ["1-", "-1", "4-2", "3,,4", "2-999999999"] {
      precondition(TrainingLayers.indices(invalid,limit:6) == nil)
    }
    let klein = TrainingLayers("flux2_4b")!
    precondition(klein.count == 25 && klein.issue(layers:[4],text:"0-4") == nil)
    precondition(klein.issue(layers:[4],text:"5") != nil)
    precondition(klein.issue(layers:[],text:"") != nil)
    precondition(TrainingLayers("krea2")!.issue(layers:[1],text:"") != nil)
    precondition(TrainingLayers("unknown") == nil)
    precondition(TrainingEMA().valid && !TrainingEMA(lower:0.1,upper:0.1).valid)
    do {
      var base = Workflow.emptyCanvas()
      base.image = URL(fileURLWithPath:"/test/base.png")
      base.layers = [.init(url:URL(fileURLWithPath:"/test/overlay.png"))]
      var edited = base
      edited.seed = 901
      edited.negative = "ruido"
      edited.layers?[0].name = "Renombrada"
      edited.maskImage = URL(fileURLWithPath:"/test/mask.png")
      precondition(AnalysisDraft.change(from:base,to:edited,showingResult:false) == .none)
      edited.prompt = "nuevo"
      var draft = AnalysisDraft(scoring:true,editing:true,caption:"borrador",score:"21")
      draft.invalidate(AnalysisDraft.change(from:base,to:edited,showingResult:false))
      precondition(draft.editing && draft.caption == "borrador" && draft.score.isEmpty)
      edited.layers?[0].angle = 12
      precondition(AnalysisDraft.change(from:base,to:edited,showingResult:true) == .prompt)
      draft.invalidate(AnalysisDraft.change(from:base,to:edited,showingResult:false))
      precondition(!draft.editing && draft.caption.isEmpty && draft.scoring)
      edited = base
      edited[.base].visible = false
      precondition(AnalysisDraft.change(from:base,to:edited,showingResult:false) == .image)
      edited = base
      edited.id = UUID()
      precondition(AnalysisDraft.change(from:base,to:edited,showingResult:true) == .image)
      print("Analysis draft checks OK")
    }
    do {
      precondition(BoardSupport(modifier:"ref2va",version:"minimaxH3") == .multiple)
      precondition(BoardSupport(modifier:"fl2va",version:"minimaxH3") == .first)
      precondition(BoardSupport(modifier:"kontext",version:"flux2_4b") == .multiple)
      precondition(BoardSupport(modifier:"kontext",version:"ltx2") == .none)
      precondition(BoardSupport(modifier:"qwenimage_layered",version:"qwenImage") == .none)
      let ip = ControlInput(type:"ipadapterplus",mode:"shuffle")
      precondition(ip.readsBoard && ip.issue(canvas:true,custom:false,board:false,version:"v1") != nil)
      precondition(ip.issue(canvas:false,custom:false,board:true,version:"v1") == nil)
      let edges = ControlInput(type:"controlnet",mode:"canny")
      precondition(!edges.readsBoard && edges.issue(canvas:false,custom:false,board:true,version:"v1") != nil)
      precondition(edges.issue(canvas:true,custom:false,board:false,version:"v1") == nil)
      let kv = ControlInput(type:"inject_kv",mode:"shuffle")
      precondition(kv.issue(canvas:false,custom:true,board:false,version:"v1") != nil)
      let vace = ControlInput(type:"controlnet",mode:"shuffle")
      precondition(vace.issue(canvas:true,custom:false,board:false,version:"wan21_14b") == nil)
      var draft = Workflow()
      draft.mode = .joint
      draft.frames = 90
      draft.soundtrack = false
      draft.changeModel(to:Checkpoint(file:"other.ckpt",name:"Other",kind:"ref2va"))
      precondition(draft.mode == .joint && draft.frames == 90 && !draft.soundtrack)
      draft.changeModel(to:Checkpoint(file:"avatar.ckpt",name:"Avatar",kind:"avatar"))
      precondition(draft.mode == .voice && draft.frames == 93)
      print("Reference compatibility checks OK")
    }
    let destinations = WorkspaceDestination.allCases
    precondition(destinations.count == 9 && Set(destinations).count == 9)
    precondition(WorkspaceDestination.primary == [.projects,.settings,.scripts,.peft])
    precondition(WorkspaceDestination.library == [.flows,.models,.layers])
    precondition(destinations.compactMap(\.inspector) == [0,1,4,2])
    precondition(destinations.compactMap(\.tool) == [1,2,0])
    precondition(destinations.filter(\.requiresIdle) == [.peft,.models])
    print("Panel destinations OK")
    var layout = PanelLayout()
    for width in [1024,987,986,760,987,1440] {
      layout.width = CGFloat(width)
      precondition(layout.showsInspector && layout.showsTools == (width >= 987))
    }
    layout.width = 760
    layout.open(.tools)
    precondition(layout.showsTools && !layout.showsInspector)
    layout.toggle(.inspector)
    precondition(layout.showsInspector && !layout.showsTools)
    layout.width = 1440
    precondition(layout.showsInspector && layout.showsTools)
    layout.toggle(.tools)
    layout.width = 760
    layout.width = 1440
    precondition(layout.showsInspector && !layout.showsTools)
    layout.toggle(.inspector)
    precondition(!layout.showsInspector && !layout.showsTools)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    precondition(ParameterNumber.parse("62,5 %",percent:true,range:0...1) == 0.625)
    precondition(ParameterNumber.parse("0,0625",percent:false,range:-2...2) == 0.0625)
    precondition(ParameterNumber.parse("−0.25",percent:false,range:-2...2) == -0.25)
    for invalid in ["-","1.2,4","NaN","101%","-1","5%%"] {
      precondition(ParameterNumber.parse(invalid,percent:true,range:0...1) == nil)
    }
    do {
      let reporter = ServiceReporter()
      reporter.begin()
      reporter.sample(pass:1,index:0,now:1)
      reporter.sample(pass:1,index:1,now:3)
      reporter.sample(pass:2,index:0,now:10)
      reporter.sample(pass:2,index:1,now:14)
      reporter.sample(pass:2,index:4,now:16)
      let snapshot = reporter.snapshot()
      precondition(snapshot.active && snapshot.intervals == [2,4] && snapshot.pass == 2)
      reporter.begin()
      precondition(reporter.snapshot().intervals.isEmpty)
    }
    var blank = Workflow.emptyCanvas()
    let originalName = blank.name
    precondition(originalName.hasPrefix("Untitled-"))
    blank.assignUntitledName(excluding:[originalName])
    precondition(blank.name != originalName)
    var same = blank
    same.id = UUID()
    same.name = "Proyecto"
    let uniqueLabels = ProjectLabels([blank,same])
    precondition(uniqueLabels.title(same) == same.name)
    same.name = blank.name
    let labels = ProjectLabels([blank,same])
    precondition(labels.title(same) != labels.title(blank))
    precondition(ProjectLabels([same,blank]).title(blank) == labels.title(blank))
    blank.models = dir
    blank.prompt = "Test"
    precondition(blank.modelDisabled && blank.mode == .still && blank.imageSize == ImageSize(512,512))
    precondition(!blank.ready && !blank.turbo && blank.adapterWeights(control:false).isEmpty)
    precondition((try? blank.arguments(output:dir.appendingPathComponent("unused.png"))) == nil)
    let disabledPreset = try Preset(blank,name:"Disabled")
    let disabledCopy = try disabledPreset.applying(to:Workflow(),checkpoint:.disabled)
    precondition(disabledCopy.modelDisabled && !disabledCopy.ready)
    let emptyRevision = Revision(flow:blank,initial:true)
    let emptyProject = dir.appendingPathComponent("Blank.vwproject")
    try ProjectArchive(active:emptyRevision.id,entries:[emptyRevision]).export(to:emptyProject)
    let emptyImport = try ProjectArchive.load(from:emptyProject,models:dir,
      store:RevisionStore(folder:dir.appendingPathComponent("BlankStore")))
    precondition(emptyImport.entries.first?.flow.modelDisabled == true)
    blank.image = dir.appendingPathComponent("test.png")
    blank.audio = dir.appendingPathComponent("test.wav")
    blank.configureProfileI(.initial)
    precondition(blank.ready && blank.mode == .voice && blank.width == 768 && blank.height == 1408)
    precondition(blank.steps == 8 && blank.frames == 56 && blank.seed == 1503 && blank.guidance == 1)
    precondition(blank.adapterWeights(control:false)[Workflow.turboFile] == 0.0625)
    do {
      let queueFile = dir.appendingPathComponent("Queue.json")
      var queue = try GenerationQueue.read(from:queueFile)
      precondition(queue.jobs.isEmpty && QueuedGeneration(emptyRevision) == nil)
      var profile = blank
      profile.repetitions = 3
      profile.seedSequence = .incremental
      let entry = Revision(flow:profile)
      let first = QueuedGeneration(entry)!
      let second = QueuedGeneration(entry)!
      queue.jobs = [first,second]
      queue.move(second.id,by:-1)
      precondition(queue.jobs[0].id == second.id && queue.remaining == 6)
      queue.jobs[0].begin()
      try queue.save(to:queueFile)
      let encoded = try String(contentsOf:queueFile,encoding:.utf8)
      precondition(!encoded.contains(dir.path) && !encoded.contains("prompt"))
      var pending = try GenerationQueue.read(from:queueFile)
      precondition(pending == queue && pending.jobs[0].inFlight)
      var crashed = pending
      let expectedID = crashed.jobs[0].pendingResult!
      let committed = Revision(id:expectedID,flow:crashed.jobs[0].next(from:entry)!,
        output:dir.appendingPathComponent("test.mp4"),parent:entry.id)
      crashed.recover(from:[entry])
      precondition(crashed == pending)
      crashed.recover(from:[entry,committed])
      precondition(crashed.remaining == 5 && !crashed.jobs[0].inFlight && crashed.jobs[0].parent == expectedID)
      crashed.recover(from:[entry,committed])
      precondition(crashed.remaining == 5)
      pending.jobs[0].finish(nil)
      precondition(pending.remaining == 6 && !pending.jobs[0].inFlight)
      pending.jobs[0].begin()
      let result = UUID()
      pending.jobs[0].finish(result)
      try pending.save(to:queueFile)
      let resumed = try GenerationQueue.read(from:queueFile)
      let request = resumed.jobs[0].next(from:entry)!
      precondition(resumed.remaining == 5 && resumed.jobs[0].parent == result)
      precondition(request.seed == 1504 && request.repetitions == nil && request.media == profile.media)
      precondition(resumed.jobs[0].next(from:emptyRevision) == nil)
      var invalid = queue
      invalid.jobs = [first,first]
      do { try invalid.save(to:queueFile); preconditionFailure() } catch {}
      let previous = try GenerationQueue.read(from:queueFile)
      precondition(previous == resumed)
      try Data("bad".utf8).write(to:queueFile)
      do { _ = try GenerationQueue.read(from:queueFile); preconditionFailure() } catch {}
      print("Queue ordering, interrupted job, restart, seeds, invalid records and atomic writes OK")
    }
    let mediaBefore = blank.media
    blank.changeModel(to:.disabled)
    precondition(!blank.ready && blank.media == mediaBefore && blank.width == 768 && blank.height == 1408)
    blank.changeModel(to:Checkpoint(file:"test.ckpt",name:"Sample",kind:"image"))
    precondition(blank.ready && blank.mode == .still && !blank.turbo && blank.media == mediaBefore)
    print("Disabled model, archive, preset, Profile I and switching architectures OK")
    var resizing = Workflow()
    resizing.imageSize = ImageSize(768,1408)
    resizing.imageSize = ImageSize(769,1408)
    precondition(resizing.imageSize == ImageSize(768,1408))
    precondition(resizing.imageSize.flipped.ratio == "11:6")
    let initialSize = ImageSize(512,512)
    let normal = initialSize.dimensionRange
    precondition((512-normal.lowerBound)/(normal.upperBound-normal.lowerBound) == 0.2)
    precondition(ImageSize(2048,512).dimensionRange == normal)
    precondition(ImageSize(512,2112).dimensionRange == 128...4096)
    precondition(initialSize.changing(width:true,to:576) == ImageSize(576,512))
    precondition(initialSize.changing(width:false,to:448) == ImageSize(512,448))
    precondition(initialSize.changing(width:true,to:64).width == 128)
    precondition(initialSize.changing(width:false,to:4160).height == 4096)
    precondition(ImageSize(512,512).closestTier(512) == .normal)
    precondition(ImageSize(1,1).scaled(to:512) == ImageSize(512,512))
    precondition(ImageSize(16,9).scaled(to:768) == ImageSize(1024,576))
    precondition(Set(ImageSize.ratios.map { $0.scaled(to:512) }).count == 10)
    for ratio in ImageSize.ratios {
      for tier in ImageSize.Tier.allCases {
        for base in [256,512,768,1024,2048] {
          let size = ratio.scaled(to:tier.side(base))
          precondition(size.valid && size.flipped.flipped == size)
          precondition(size.flipped == ratio.flipped.scaled(to:tier.side(base)))
        }
      }
    }
    print("Image dimensions, aspect ratios, tiers and transposition OK")
    do {
      let refiner = AdapterStages(version:"sdxlRefiner",base:"sdxlBase",refiner:"sdxlRefiner")
      precondition(refiner.preferred == "refiner" && refiner.accepts("all") && !refiner.accepts("base"))
      let base = AdapterStages(version:"sdxlBase",base:"sdxlBase",refiner:"sdxlRefiner")
      precondition(base.preferred == "base" && !base.accepts("refiner"))
      precondition(AdapterStages(version:"v1",base:"kandinsky21",refiner:nil).compatible)
      precondition(!AdapterStages(version:"v1",base:"sdxlBase",refiner:"sdxlRefiner").compatible)
      precondition(AdapterStages(version:"v1",base:"v1",refiner:"v1").preferred == "all")
      var draft = Workflow.emptyCanvas()
      draft.select(Checkpoint(file:"base.ckpt",name:"Base",kind:"image"))
      draft.updateAdapter(control:false,replacing:nil,with:"stage.ckpt")
      draft.setRefiner("final.ckpt")
      precondition(draft.extras?.refinerStart == 0.85)
      draft.extras?.refinerStart = 0.625
      draft.setAdapterStage("refiner",for:"stage.ckpt")
      draft.setAdapterStage("bad",for:"stage.ckpt")
      let json = try Preset.exportSettings(draft)
      let next = try Preset.exchange(json)[0].applying(to:draft,checkpoint:draft.checkpoint)
      let settings = try next.engineSettings()
      precondition(settings["refinerModel"] as? String == "final.ckpt" && settings["refinerStart"] as? Double == 0.625)
      precondition((settings["loras"] as? [[String:Any]])?.first?["mode"] as? String == "refiner")
      draft.setRefiner(nil)
      precondition(draft.extras == nil && draft.adapterModes == nil && draft.adapters?["stage.ckpt"] == 1)
      draft.extras = EngineOptions(clipSkip:2)
      draft.setRefiner("more.ckpt")
      draft.setRefiner(nil)
      precondition(draft.extras == EngineOptions(clipSkip:2))
      print("Refiner stage selection, engine arguments and JSON round trip OK")
    }
    do {
      var draft = Workflow.emptyCanvas()
      draft.select(Checkpoint(file:"base.ckpt",name:"Base",kind:"image"))
      draft.setRefiner("final.ckpt")
      draft.imageSize = ImageSize(1280,768)
      draft.setHighResolution(true)
      precondition(draft.firstPass == ImageSize(640,384) && draft.passScale == "2")
      draft.setFirstPass(ImageSize(1280,128))
      precondition(draft.passScale == "2")
      draft.imageSize = ImageSize(1152,768)
      draft.setFirstPass(draft.suggestedPass(scale:1.5))
      draft.extras?.hiresFixStrength = 0.625
      draft.setHighResolution(false)
      precondition(draft.extras?.hiresFix == false)
      draft.setHighResolution(true)
      let json = try Preset.exportSettings(draft)
      let next = try Preset.exchange(json)[0].applying(to:draft,checkpoint:draft.checkpoint)
      let settings = try next.engineSettings()
      precondition(next.firstPass == ImageSize(768,512) && next.passScale == "1.5")
      precondition(settings["hiresFix"] as? Bool == true && settings["hiresFixStrength"] as? Double == 0.625)
      precondition(next.extras?.refinerModel == "final.ckpt")
      draft.imageSize = ImageSize(128,128)
      precondition(draft.passWarning != nil)
      draft.setHighResolution(true)
      precondition(draft.firstPass == ImageSize(64,64))
      print("First pass sizing, strength and JSON round trip OK")
    }
    do {
      var draft = Workflow.emptyCanvas()
      draft.select(Checkpoint(file:"base.ckpt",name:"Base",kind:"image"))
      draft.extras = EngineOptions(clipSkip:2,clipWeight:0.75,guidingFrameNoise:0.125,
        startFrameGuidance:2.5,negativePromptForImagePrior:false,motionScale:192,
        imagePriorSteps:12,stage2Steps:22,stage2Guidance:3.25,stage2Shift:1.5)
      let json = try Preset.exportSettings(draft)
      var next = try Preset.exchange(json)[0].applying(to:Workflow.emptyCanvas(),checkpoint:draft.checkpoint)
      let settings = try next.engineSettings()
      precondition(settings["stage2Steps"] as? Int == 22 && settings["stage2Guidance"] as? Double == 3.25)
      precondition(settings["stage2Shift"] as? Double == 1.5 && settings["clipWeight"] as? Double == 0.75)
      precondition(settings["imagePriorSteps"] as? Int == 12 && settings["negativePromptForImagePrior"] as? Bool == false)
      precondition(settings["motionScale"] as? Int == 192 && settings["guidingFrameNoise"] as? Double == 0.125)
      precondition(settings["startFrameGuidance"] as? Double == 2.5)
      ModelSampling.cascade.reset(&next)
      precondition(next.extras?.stage2Steps == nil && next.extras?.imagePriorSteps == 12)
      ModelSampling.kandinsky.reset(&next)
      precondition(next.extras?.clipWeight == nil && next.extras?.motionScale == 192)
      ModelSampling.svd.reset(&next)
      precondition(next.extras?.motionScale == nil && next.extras?.clipSkip == 2)
      draft.select(Checkpoint(file:"next.ckpt",name:"Other",kind:"image"))
      precondition(draft.extras == nil && ModelSampling(rawValue:"v1") == nil)
      print("Family controls, independent defaults and JSON round trip OK")
    }
    do {
      var draft = Workflow.emptyCanvas()
      draft.models = dir
      draft.select(Checkpoint(file:"encoders.ckpt",name:"Encoders",kind:"image"))
      try Data().write(to:dir.appendingPathComponent(draft.model))
      draft.prompt = "Original"
      precondition(PromptEncoder.supported("sd3") == [.clipL,.openClipG])
      precondition(PromptEncoder.supported("hiDreamI1") == PromptEncoder.allCases)
      precondition(PromptEncoder.supported("flux1") == [.clipL] && PromptEncoder.supported("v1").isEmpty)
      for key in PromptEncoder.allCases {
        draft.setEncoder(key,enabled:true)
        precondition(draft.encoderPrompts?[key]?.text == "Original")
        draft.encoderPrompts?[key]?.text = "private-" + key.title
      }
      draft.setEncoder(.openClipG,enabled:false)
      draft.prompt = "Updated"
      let args = try draft.arguments(output:dir.appendingPathComponent("unused.png"))
      let data = Data(args[args.firstIndex(of:"--config-json")!+1].utf8)
      let config = try JSONSerialization.jsonObject(with:data) as! [String:Any]
      precondition(config["clipLText"] as? String == "private-CLIP-L" && config["separateClipL"] as? Bool == true)
      precondition(config["openClipGText"] == nil && config["separateOpenClipG"] as? Bool == false)
      precondition(config["t5Text"] as? String == "private-T5" && config["separateT5"] as? Bool == true)
      let preset = try Preset(draft,name:"Settings")
      for bytes in [preset.settings,try Preset.exportSettings(draft)] {
        let json = String(decoding:bytes,as:UTF8.self)
        precondition(!json.contains("private-") && !json.contains("separateClipL") && !json.contains("encoderPrompts"))
      }
      let restored = try preset.applying(to:draft,checkpoint:draft.checkpoint)
      precondition(restored.encoderPrompts == draft.encoderPrompts)
      let revision = Revision(flow:draft,initial:true)
      let target = dir.appendingPathComponent("Encoders.vwproject")
      try ProjectArchive(active:revision.id,entries:[revision]).export(to:target)
      let project = try ProjectArchive.load(from:target,models:dir,store:RevisionStore(folder:dir.appendingPathComponent("EncodersStore")))
      precondition(project.entries.first?.flow.encoderPrompts == draft.encoderPrompts)
      draft.setEncoder(.openClipG,enabled:true)
      precondition(draft.encoderPrompts?.openClipG?.text == "private-OpenCLIP-G")
      draft.encoderPrompts?.clipL?.text = String(repeating:"x",count:256001)
      precondition(!draft.validParameters)
      draft.select(.disabled)
      precondition(draft.encoderPrompts == nil)
      print("Encoder overrides, arguments, privacy and project round trip OK")
    }
    do {
      var draft = Workflow.emptyCanvas()
      draft.select(Checkpoint(file:"cache.ckpt",name:"Test",kind:"image"))
      draft.extras = EngineOptions(teaCache:true,teaCacheStart:2,teaCacheEnd:-1,teaCacheMaxSkipSteps:2,
        causalInference:4,causalInferencePad:1,teaCacheThreshold:0.125,usesSolAttention:true,
        solAttentionTau:0.75,solAttentionStart:3)
      let json = try Preset.exportSettings(draft)
      let next = try Preset.exchange(json)[0].applying(to:Workflow.emptyCanvas(),checkpoint:draft.checkpoint)
      let settings = try next.inferenceSettings()
      precondition(settings["teaCacheThreshold"] as? Double == 0.125 && settings["teaCacheEnd"] as? Int == -1)
      precondition(settings["causalInference"] as? Int == 4 && settings["causalInferencePad"] as? Int == 1)
      precondition(settings["usesSolAttention"] as? Bool == true && settings["solAttentionTau"] as? Double == 0.75)
      draft.extras?.teaCacheThreshold = 1.2
      precondition(!draft.validParameters)
      draft.extras?.teaCacheThreshold = nil
      draft.extras?.solAttentionTau = -0.1
      precondition(!draft.validParameters)
      print("Sampling acceleration JSON and range checks OK")
    }
    var source = Workflow()
    source.prompt = "private text"
    source.image = dir.appendingPathComponent("private.png")
    source.models = dir
    source.width = 768
    let saved = try Preset(source,name:"Test")
    let clean = String(decoding:saved.settings,as:UTF8.self)
    precondition(!clean.contains("private") && !clean.contains(dir.lastPathComponent))
    var presetTarget = Workflow()
    presetTarget.controlImage = dir.appendingPathComponent("destination.png")
    presetTarget.negative = "keep"
    let presetCopy = try saved.applying(to:presetTarget,checkpoint:presetTarget.checkpoint)
    precondition(presetCopy.width == 768 && presetCopy.controlImage == presetTarget.controlImage && presetCopy.models == presetTarget.models)
    precondition(presetCopy.id == presetTarget.id && presetCopy.negative == "keep" && presetCopy.image == nil)
    do {
      var input = source
      input.mode = .motion
      input.width = 768
      input.height = 1408
      input.frames = 56
      input.seed = 1503
      input.guidance = 1
      input.maskBlur = 3.25
      input.maskOutset = -2
      input.preserve = false
      input.negative = "private negative"
      input.sampler = 16
      input.repetitions = 3
      input.controls = ["pose.ckpt":0.75]
      input.controlSettings = ["pose.ckpt":ControlSettings(start:0.1,end:0.9,priority:.control,
        input:"pose",pooling:true,downsampling:2,blocks:"one, two, three",noPrompt:true,
        originalTargets:["one, two","three"])]
      input.diffusionTiles = true
      input.diffusionGeometry = .diffusion
      input.extras = EngineOptions(teaCache:true,teaCacheStart:5,teaCacheEnd:-1,teaCacheMaxSkipSteps:3)
      input.extras?.cropLeft = -32
      input.extras?.colorCalibration = "lab"
      input.extras?.stage2Steps = 21
      input.extras?.solAttentionStart = 5
      input.extras?.compressionArtifacts = "jpeg"
      input.extras?.snapbackBlur = 8
      input.extras?.imagePriorSteps = 4
      input.extras?.cfgZeroInitSteps = 3
      var dest = presetTarget
      dest.mode = .joint
      dest.video = dir.appendingPathComponent("selected.mov")
      for name in [String?.none,"Settings"] {
        let blob = try Preset.exportSettings(input,named:name)
        let text = String(decoding:blob,as:UTF8.self)
        precondition(!text.contains("private") && !text.contains(dir.path) && !text.contains("file://"))
        let preset = try Preset.exchange(blob)[0]
        precondition(preset.omitted == nil)
        let next = try preset.applying(to:dest,checkpoint:dest.checkpoint)
        precondition(next.seed == 1503 && next.mode == .joint && next.video == dest.video)
        precondition(next.width == 768 && next.height == 1408 && next.frames == 56 && next.steps == 8)
        precondition(next.guidance == 1 && next.repetitions == 3 && next.turbo && next.turboWeight == 0.0625)
        precondition(next.controls == input.controls && next.controlSettings == input.controlSettings)
        precondition(next.diffusionGeometry == .diffusion && next.extras?.teaCacheEnd == -1)
        precondition(next.negative == "keep" && next.image == nil && next.models == dest.models)
        precondition(next.maskBlur == 3.25 && next.maskOutset == -2 && next.preserve == false)
        precondition(next.extras == input.extras)
      }
      let partial = try Preset.exchange(Data(#"{"model":"a.ckpt","steps":21,"seed":-1,"prompt":"ignore","source":"ignore"}"#.utf8))[0]
      let result = try partial.applying(to:dest,checkpoint:Checkpoint(file:"a.ckpt",name:"Image",kind:"image"))
      precondition(result.steps == 21 && result.seed == dest.seed && result.prompt == dest.prompt)
      precondition(partial.omitted == ["prompt","source"])
      let invalidSettings = [#"{"model":"../x.ckpt","steps":1}"#,
        #"{"model":"x.ckpt","steps":true}"#, #"{"model":"x.ckpt","steps":1,"seed":4294967296}"#,
        #"{"model":"x.ckpt","steps":1,"controls":[{"file":"c.ckpt","weight":1,"guidanceStart":0.8,"guidanceEnd":0.3}]}"#,
        #"{"model":"x.ckpt","steps":1,"loras":[{"file":"a.ckpt","weight":1},{"file":"a.ckpt","weight":0}]}"#,
        #"{"model":"x.ckpt","steps":1,"batchSize":2}"#]
      for invalid in invalidSettings { precondition((try? Preset.exchange(Data(invalid.utf8))) == nil) }
      print("ConfigurationZoo JSON, controls, Turbo, privacy and rejection checks OK")
    }
    if let path = ProcessInfo.processInfo.environment["CONFIG_INDEX"] {
      let data = try Data(contentsOf:URL(fileURLWithPath:path))
      let presets = try Preset.community(data)
      let rows = try JSONSerialization.jsonObject(with:data) as! [[String:Any]]
      print("Community settings",presets.count, "of",rows.count)
      for row in rows where !presets.contains(where:{ $0.name == row["name"] as? String }) {
        print("Unparsed",row["name"]!)
      }
      precondition(presets.count == rows.count)
      for preset in presets {
        let model = Checkpoint(file:preset.model,name:preset.name,kind:preset.model.contains("ref2va") ? "ref2va" : "image")
        let next = try preset.applying(to:presetTarget,checkpoint:model)
        precondition(next.controlImage == presetTarget.controlImage && next.seed == presetTarget.seed && next.extras != nil)
        if preset.name == "MiniMax H3 [ref2va]" {
          var changed = next
          precondition(changed.effectiveNoiseMode == .scaleAlike)
          changed.effectiveNoiseMode = .torchCPU
          precondition(changed.effectiveNoiseMode == .torchCPU && changed.extras?.seedMode == nil)
          changed.effectiveNoiseMode = nil
          precondition(changed.effectiveNoiseMode == nil && changed.validParameters)
          precondition(next.steps == 50 && next.frames == 124 && !next.turbo && next.extras?.shiftForAudio == 3)
          var test = next
          test.models = dir
          test.prompt = "test"
          let placeholder = dir.appendingPathComponent(test.model)
          try Data().write(to:placeholder)
          test.image = placeholder
          test.audio = placeholder
          let args = try test.arguments(output:dir.appendingPathComponent("unused.mov"))
          let index = args.firstIndex(of:"--config-json")!
          let config = try JSONSerialization.jsonObject(with:Data(args[index+1].utf8)) as! [String:Any]
          precondition((config["loras"] as? [Any])?.isEmpty == true && config["shiftForAudio"] as? Double == 3)
          precondition(config["decodingTileWidth"] as? Int == 256 && config["sampler"] as? Int == 16)
          precondition(!args.contains(Workflow.turboFile))
        }
      }
    }
    var flow = Workflow()
    flow.models = dir
    flow.prompt = String(repeating: "Hola, mundo. ", count: 400)
    flow.image = dir.appendingPathComponent("picture 1.png")
    flow.audio = dir.appendingPathComponent("voice.wav")
    flow.video = dir.appendingPathComponent("movement.mov")
    let original = PromptPair(positive:"mountains",negative:"fog")
    let styled = PromptStyle.presets[0].apply(to:original)
    precondition(styled.positive.contains("mountains") && styled.negative.contains("fog"))
    do {
      var project = Workflow.emptyCanvas()
      project.texts = original
      var first = Revision(flow:project)
      let earlier = PromptPair(positive:"antes",negative:"")
      first.promptEdits = [earlier]
      project.texts = styled
      let second = Revision(flow:project,parent:first.id)
      project.prompt = "other branch"
      let sibling = Revision(flow:project,parent:first.id)
      let history = ProjectHistory([sibling,second,first],project:project.id)
      let slider = history.prompts(at:second.id,current:styled)
      precondition(slider.items == [earlier,original,styled] && slider.index == 2)
      precondition(history.prompts(at:first.id,current:original).items == [earlier,original])
      precondition(history.prompts(at:nil,current:original).items == [original])
      precondition(first.standalone.promptEdits == nil && first.duplicate(named:"copy").promptEdits == nil)
      let store = RevisionStore(folder:dir.appendingPathComponent("Text"))
      let output = dir.appendingPathComponent("Drafts.vwproject")
      try ProjectArchive(active:second.id,entries:[sibling,second,first]).export(to:output)
      let archive = try ProjectArchive.load(from:output,models:dir,store:store)
      let reopened = ProjectHistory(archive.entries,project:archive.entries[0].flow.id)
      precondition(reopened.prompts(at:archive.active,current:styled).items == slider.items)
      let branches = dir.appendingPathComponent("Position.vwproject")
      var editor = PromptHistory(earlier)
      editor.append(original)
      editor.append(styled)
      _ = editor.move(1)
      try ProjectArchive(active:first.id,entries:[sibling,second,first],head:second.id,editor:editor).export(to:branches)
      let positioned = try ProjectArchive.load(from:branches,models:dir,store:store)
      let branchID = positioned.entries[0].flow.id
      let persisted = try store.read().entries
      let local = ProjectHistory(persisted,project:branchID)
      let position = ImportedPosition.read(local,store:store)!
      precondition(position.active == positioned.active && position.head == positioned.entries[1].id)
      precondition(position.editor?.index == 1 && position.editor?.items == editor.items)
      precondition(ImportedPosition.read(ProjectHistory(Array(local.entries.dropLast()),project:branchID),store:store) == nil)
      let heads = local.branchTips
      precondition(Set(heads.map(\.id)) == Set(positioned.entries.prefix(2).map(\.id)))
      let right = positioned.entries[0].id
      precondition(local.continuation(from:positioned.active,preferred:right) == right)
      precondition(local.continuation(from:right,preferred:positioned.entries[1].id) == right)
      let moved = ImportedPosition(active:positioned.active,head:right,editor:nil,count:local.entries.count)
      try moved.write(local,store:store)
      let afterMove = ImportedPosition.read(local,store:store)!
      precondition(afterMove.active == moved.active && afterMove.head == right && afterMove.editor == nil)
      let unrelated = ImportedPosition(active:right,head:positioned.entries[1].id,editor:nil,count:local.entries.count)
      do {
        try unrelated.write(local,store:store)
        preconditionFailure("Accepted a cursor on an unrelated branch")
      } catch CocoaError.fileWriteUnknown {}
      precondition(ImportedPosition.read(local,store:store)?.head == right)
      print("Local branch head and cursor persistence OK")
      let invalid = dir.appendingPathComponent("InvalidPosition.vwproject")
      try ProjectArchive(active:sibling.id,entries:[sibling,second,first],head:second.id).export(to:invalid)
      do {
        _ = try ProjectArchive.load(from:invalid,models:dir,store:store)
        preconditionFailure("Accepted unrelated branch head")
      } catch CocoaError.fileReadCorruptFile {}
      print("Cursor restoration and branch rejection OK")
      print("Text branches and portable archive OK")
    }
    var timeline = PromptHistory(original)
    timeline.append(styled)
    timeline.append(styled)
    precondition(timeline.index == 1 && timeline.items.count == 2)
    let previous = timeline.move(0)
    precondition(previous == original && timeline.move(1) == styled)
    _ = timeline.move(0)
    timeline.append(PromptPair(positive:"clouds",negative:""))
    precondition(timeline.items.count == 2 && timeline.items.last?.positive == "clouds")
    let unsaved = PromptPair(positive:"late edit",negative:"draft")
    var active = timeline.including(unsaved)
    precondition(active.index == 2 && timeline.index == 1)
    precondition(active.move(1) == timeline.items[1] && active.move(2) == unsaved)
    _ = active.move(0)
    let branched = active.including(styled)
    precondition(branched.index == 1 && branched.items == [original,styled])
    for number in 0..<120 { active.append(PromptPair(positive:String(number),negative:"")) }
    let capped = active.including(unsaved)
    precondition(capped.items.count == 100 && capped.index == 99 && capped.items.last == unsaved)
    for height in [96.0,106,160,280] {
      for shift in [-400.0,-10,0,20,350] {
        let split = PromptSplit(height:height,ratio:0.5,translation:shift)
        precondition(split.positive >= 40 && split.negative >= 40)
        precondition(split.positive + split.negative + 14 == height)
        let resized = PromptSplit(height:height,ratio:split.ratio)
        precondition(abs(resized.positive-split.positive)<0.001)
      }
    }
    print("Prompt draft undo/redo, history cap and split editor bounds OK")
    var series = flow
    series.repetitions = 3
    series.seed = 1503
    precondition(series.plannedSeeds == [1503,398939586,1385301213])
    var previousJSON = try JSONSerialization.jsonObject(with:JSONEncoder().encode(series)) as! [String:Any]
    previousJSON["seedSequence"] = nil
    let oldSeries = try JSONDecoder().decode(Workflow.self,from:JSONSerialization.data(withJSONObject:previousJSON))
    precondition(oldSeries.plannedSeeds == [1503,1504,1505])
    let oldPreset = try Preset(oldSeries,name:"Legacy workflow")
    let migrated = try oldPreset.applying(to:series,checkpoint:series.checkpoint)
    precondition(migrated.plannedSeeds == oldSeries.plannedSeeds)
    series.seedSequence = .fixed
    precondition(series.plannedSeeds == [1503,1503,1503])
    series.seedSequence = .incremental
    series.seed = 4294967294
    var batch = BatchPlan(series)!
    var seeds = [Int]()
    while let item = batch.next() {
      seeds.append(item.seed)
      precondition(item.repetitions == nil && item.id == series.id && item.audio == series.audio)
    }
    precondition(seeds == [4294967294,4294967295,0] && series.seed == 4294967294)
    series.seed = 4294967296
    precondition(BatchPlan(series) == nil && !series.ready)
    series.seed = 2147483647
    precondition(series.plannedSeeds == [2147483647,2147483648,2147483649])
    var interrupted = BatchPlan(series)!
    _ = interrupted.next()
    interrupted.cancel()
    precondition(interrupted.next() == nil && interrupted.dispatched == 1)
    series.repetitions = 33
    precondition(BatchPlan(series) == nil && !series.ready)
    print("Style templates, prompt undo/redo and branching, batch seed wrap and cancellation OK")
    let adapter = dir.appendingPathComponent("minimax_h3_ref2v_turbo_8step_v1.1_768p_bf16_externa_lora_f16.ckpt")
    for url in [flow.image!, flow.audio!, flow.video!, adapter, dir.appendingPathComponent(flow.model)] {
      try Data([0]).write(to: url)
    }
    let output = dir.appendingPathComponent("out.mp4")
    for kind in Workflow.NoiseMode.allCases {
      var original = flow
      original.seed = 4294967295
      original.effectiveNoiseMode = kind
      let preset = try Preset(original,name:"Mode")
      let pasted = try preset.applying(to:flow,checkpoint:flow.checkpoint)
      precondition(pasted.effectiveNoiseMode == kind && pasted.seedSequence == .derived)
      let args = try pasted.arguments(output:output)
      precondition(args[args.firstIndex(of:"--seed")!+1] == "4294967295")
      let encoded = Data(args[args.firstIndex(of:"--config-json")!+1].utf8)
      let decoded = try JSONSerialization.jsonObject(with:encoded) as! [String:Any]
      precondition(decoded["seedMode"] as? Int == kind.rawValue)
    }
    print("UInt32 seed, all noise modes and saved configurations OK")
    for mode in flow.checkpoint.modes {
      flow.mode = mode
      let args = try flow.arguments(output: output)
      precondition(args.contains("--image") == (mode != .textVideo))
      precondition(args.contains("--offline") && args.contains("--local"))
      precondition(args.contains("--video") == (mode == .motion || mode == .joint))
      precondition(args.contains("--audio") == (mode == .voice || mode == .joint))
      precondition(args.contains("--experimental-joint-references") == (mode == .joint))
      precondition(args.contains(flow.prompt))
      let restored = try JSONDecoder().decode(Workflow.self, from: JSONEncoder().encode(flow))
      precondition(restored.mode == mode && restored.image == flow.image)
      print(mode.rawValue, "OK")
    }
    do {
      var cine = flow
      cine.mode = .textVideo
      cine.image = nil
      cine.audio = nil
      cine.video = nil
      cine.frames = 243
      cine.imageSize = ImageSize(1344,768)
      precondition(cine.h3MemoryEnabled && cine.ready)
      let optimized = try cine.arguments(output:output)
      precondition(!optimized.contains("--image") && !optimized.contains("--audio") && !optimized.contains("--video"))
      cine.optimizeH3Memory = false
      let restored = try JSONDecoder().decode(Workflow.self,from:JSONEncoder().encode(cine))
      let baseline = try restored.arguments(output:output)
      precondition(!restored.h3MemoryEnabled && baseline == optimized)
      cine.optimizeH3Memory = true
      cine.select(Checkpoint(file:"other.ckpt",name:"Other",kind:"image"))
      precondition(!cine.h3MemoryEnabled)
      print("H3 memory policy, persistence and identical inference arguments OK")
    }
    flow.mode = .joint
    precondition(flow.frameChoices.prefix(3).elementsEqual([22,39,56]) && flow.frameChoices.last == 362)
    flow.frames = 57
    precondition(!flow.ready)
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
      precondition(args.contains("--crop") == (kind == "avatar"))
      flow.mode = .joint
      precondition(!flow.ready)
    }
    for family in ["wan21_14b","wan21_1_3b","wan22_5b","hunyuanVideo","ltx2","ltx2_3"] {
      var clip = flow
      clip.select(Checkpoint(file:"test.ckpt", name:"Video", kind:"video", videoFamily:family,
        fps:24, textVideo:true))
      let stride = family.hasPrefix("ltx") ? 8 : 4
      precondition(clip.frameChoices.prefix(2).elementsEqual([stride + 1,2 * stride + 1]))
      clip.mode = .textVideo
      clip.strength = 0.5
      clip.image = dir.appendingPathComponent("unused.png")
      let textArgs = try clip.arguments(output:output)
      precondition(!textArgs.contains("--image") && !textArgs.contains("--audio") && !clip.usesCanvas)
      precondition(textArgs[textArgs.firstIndex(of:"--frames")! + 1] == "49")
      precondition(textArgs[textArgs.firstIndex(of:"--strength")! + 1] == "1")
      clip.image = nil
      precondition(clip.ready)
      clip.frames = 50
      precondition(!clip.ready)
      clip.frames = 49
      clip.checkpoint.textVideo = nil
      precondition(!clip.ready)
      clip.mode = .animate
      precondition(!clip.ready)
    }
    print("Temporal grids and canvas-free video arguments OK")
    flow.select(Checkpoint(file: "test.ckpt", name: "Test", kind: "image"))
    flow.shift = 3.25
    flow.dynamicShift = false
    flow.sampler = 16
    flow.guidance = 3.5
    flow.strength = 0.6
    flow.adapters = ["local_lora.ckpt": 0.2]
    flow.controls = ["local_control.ckpt": 0.75]
    for file in ["local_lora.ckpt", "local_control.ckpt"] {
      try Data([1]).write(to: dir.appendingPathComponent(file))
    }
    let custom = try flow.arguments(output: output)
    precondition(custom.contains("--crop") && custom.contains("0.6") && custom.contains("3.5"))
    let json = Data(custom[custom.firstIndex(of: "--config-json")! + 1].utf8)
    let config = try JSONSerialization.jsonObject(with: json) as! [String: Any]
    precondition(config["sampler"] as? Int == 16)
    precondition(config["shift"] as? Double == 3.25 && config["resolutionDependentShift"] as? Bool == false)
    precondition((config["controls"] as? [[String: Any]])?.first?["weight"] as? Double == 0.75)
    precondition((config["loras"] as? [[String: Any]])?.first?["weight"] as? Double == 0.2)
    var controlled = flow
    controlled.strength = 1
    let network = "local_control.ckpt"
    controlled.controlSettings = [network:ControlSettings(start:0.2,end:0.85,priority:.prompt,
      input:"tile",pooling:false,downsampling:2,blocks:"up_blocks.1, mid_block",noPrompt:true)]
    let encodedFlow = try JSONEncoder().encode(controlled)
    let restoredControl = try JSONDecoder().decode(Workflow.self,from:encodedFlow)
    precondition(restoredControl.controlSettings == controlled.controlSettings)
    let controlledArgs = try restoredControl.arguments(output:output)
    precondition(controlledArgs.contains("--image") && controlledArgs.contains("--crop"))
    let controlledJSON = Data(controlledArgs[controlledArgs.firstIndex(of:"--config-json")! + 1].utf8)
    let interpreted = try JSONSerialization.jsonObject(with:controlledJSON) as! [String:Any]
    let settingsJSON = (interpreted["controls"] as! [[String:Any]])[0]
    precondition(settingsJSON["guidanceStart"] as? Double == 0.2 && settingsJSON["guidanceEnd"] as? Double == 0.85)
    precondition(settingsJSON["controlImportance"] as? String == "prompt" && settingsJSON["inputOverride"] as? String == "tile")
    precondition(settingsJSON["targetBlocks"] as? [String] == ["up_blocks.1","mid_block"])
    precondition(settingsJSON["downSamplingRate"] as? Double == 2)
    precondition(settingsJSON["noPrompt"] as? Bool == true)
    var nativeOptions = ControlSettings(input:"segmentation",blocks:"a, b, c",originalTargets:["a, b","c"])
    precondition(nativeOptions.parameters["targetBlocks"] as? [String] == ["a, b","c"])
    nativeOptions.blocks = "x,y"
    precondition(nativeOptions.parameters["targetBlocks"] as? [String] == ["x","y"])
    for mode in ["normal bae","segmentation","instruct pix2pix"] {
      let input = ControlInput(type:"controlnetunion",mode:mode)
      precondition(input.issue(canvas:false,custom:false,board:false,version:"v1") != nil)
    }
    controlled.controlImage = controlled.image
    controlled.image = nil
    precondition(!controlled.usesCanvas && controlled.ready && controlled.media.contains(flow.image!))
    let hintArgs = try controlled.arguments(output:output)
    precondition(!hintArgs.contains("--image"))
    let relinkedHint = controlled.relinked([flow.image!:output])
    precondition(relinkedHint.controlImage == output && relinkedHint.image == nil)
    controlled.updateAdapter(control:true,replacing:network,with:network,weight:0.5)
    precondition(controlled.controlSettings == restoredControl.controlSettings)
    controlled.controlSettings?[network]?.start = 0.9
    precondition(!controlled.ready)
    controlled.updateAdapter(control:true,replacing:network,with:nil)
    precondition(controlled.controlSettings?[network] == nil && controlled.controlImage == flow.image && !controlled.usesCanvas)
    controlled.updateAdapter(control:true,replacing:nil,with:network,weight:-0.5)
    precondition(controlled.controls?[network] == 0)
    controlled.select(.initial)
    precondition(controlled.controlSettings == nil)
    print("Full-strength control canvas, guidance, priority, blocks and persistence OK")
    flow.upscaler = "realesrgan_x4plus_f16.ckpt"
    flow.upscaleFactor = 2
    flow.restoreFace = true
    flow.preserve = false
    flow.maskBlur = 6
    flow.maskOutset = -4
    flow.tiles = true
    flow.decodeGeometry = .decoding
    flow.diffusionTiles = true
    flow.diffusionGeometry = .diffusion
    do {
      _ = try flow.arguments(output:output)
      preconditionFailure("Missing postprocessing files should block inference")
    } catch {}
    for file in flow.effectFiles { try Data([1]).write(to:dir.appendingPathComponent(file)) }
    let enhanced = try flow.arguments(output:output)
    let options = try JSONSerialization.jsonObject(with:Data(enhanced[enhanced.firstIndex(of:"--config-json")!+1].utf8)) as! [String:Any]
    precondition(options["faceRestoration"] as? String == "restoreformer_v1.0_f16.ckpt")
    precondition(options["upscaler"] as? String == flow.upscaler && options["upscalerScaleFactor"] as? Int == 2)
    precondition(options["preserveOriginalAfterInpaint"] as? Bool == false)
    precondition(options["maskBlur"] as? Double == 6 && options["maskBlurOutset"] as? Int == -4)
    precondition(options["decodingTileWidth"] as? Int == 640 && options["diffusionTileHeight"] as? Int == 1024)
    precondition(options["diffusionTileOverlap"] as? Int == 128 && options["tiledDiffusion"] as? Bool == true)
    let savedEffects = try JSONDecoder().decode(Workflow.self,from:JSONEncoder().encode(flow))
    precondition(flow == savedEffects)
    flow.decodeGeometry?.overlap = 512
    precondition(!flow.ready)
    flow.decodeGeometry = .decoding
    flow.upscaler = "../outside.ckpt"
    precondition(!flow.ready)
    flow.upscaler = savedEffects.upscaler
    let target = dir.appendingPathComponent("Final")
    try FileManager.default.createDirectory(at:target,withIntermediateDirectories:false)
    try copyFinalMedia(flow.image!,to:target)
    try copyFinalMedia(flow.image!,to:target)
    let copies = try FileManager.default.contentsOfDirectory(at:target,includingPropertiesForKeys:nil)
    precondition(copies.count == 2 && copies.allSatisfy { $0.pathExtension == "png" })
    for copy in copies {
      let contents = try Data(contentsOf:copy)
      precondition(contents == Data([0]))
    }
    print("Upscaling, RestoreFormer, mask boundaries, tile geometry and separate output copies OK")
    flow.sampler = 20
    precondition(!flow.ready)
    flow.select(.initial)
    precondition(flow.sampler == nil && flow.adapters == nil && flow.controls == nil)
    precondition(flow.effectFiles.isEmpty && flow.tiles == nil && flow.diffusionTiles == nil)
    print("Sampler, CFG, img2img, LoRA, Control OK")
    flow.video = nil
    flow.width = 768
    flow.height = 1408
    flow.guidance = 1
    let profile = try flow.arguments(output: output)
    let data = Data(profile[profile.firstIndex(of: "--config-json")! + 1].utf8)
    let settings = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    var edited = flow
    edited.updateAdapter(control:false,replacing:nil,with:Workflow.turboFile)
    precondition(edited.adapters?.isEmpty == true && edited.adapterWeights(control:false)[Workflow.turboFile] == 0.0625)
    edited.updateAdapter(control:false,replacing:Workflow.turboFile,with:"local_lora.ckpt",weight:-0.75)
    precondition(!edited.turbo && edited.adapterWeights(control:false) == ["local_lora.ckpt":-0.75])
    edited.updateAdapter(control:true,replacing:nil,with:"a.ckpt",weight:3)
    edited.updateAdapter(control:false,replacing:"local_lora.ckpt",with:nil)
    precondition(edited.controls == ["a.ckpt":2] && edited.adapterWeights(control:false).isEmpty)
    print("Adapter replacement, deactivation, bounds and unique Turbo weight OK")
    let turbo = (settings["loras"] as! [[String: Any]])[0]
    precondition(turbo["version"] as? String == "minimax_h3" && turbo["weight"] as? Double == 0.0625)
    precondition(profile.contains("768") && profile.contains("1408") && profile.contains("1503"))
    precondition(profile.contains("56") && profile.contains("8") && profile.contains("--audio"))
    print("Profile I OK")
    let second = dir.appendingPathComponent("overlay.png")
    for (file, color) in [(flow.image!, NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1)), (second, NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1))] {
      let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
      for x in 0..<2 { for y in 0..<2 { rep.setColor(color, atX:x, y:y) } }
      try rep.representation(using: .png, properties: [:])!.write(to: file)
    }
    do {
      let fm = FileManager.default
      let source = dir.appendingPathComponent("captions")
      try fm.createDirectory(at:source,withIntermediateDirectories:false)
      let images = ["existing","empty","absent"].map { source.appendingPathComponent($0+".png") }
      for url in images { try fm.copyItem(at:second,to:url) }
      let label = source.appendingPathComponent("existing.txt")
      try Data("  original\n".utf8).write(to:label)
      try Data("  ".utf8).write(to:source.appendingPathComponent("empty.txt"))
      let folder = try await TrainingDataset.create(images,in:source,automatic:true,caption:"fallback",
        describe:{ url in
          precondition(url.deletingLastPathComponent() != source && url.lastPathComponent != "000001.png")
          precondition(TrainingDataset.preview(url) != nil)
          return "  caption " + url.lastPathComponent + "\n"
        })
      func readLabel(_ folder:URL,_ index:Int) -> String? {
        try? String(contentsOf:folder.appendingPathComponent(String(format:"%06d.txt",index)),encoding:.utf8)
      }
      precondition(readLabel(folder,1) == "original")
      precondition(readLabel(folder,2) == "caption 000002.png" && readLabel(folder,3) == "caption 000003.png")
      let copied = folder.appendingPathComponent("000001.png")
      try TrainingDataset.revise(copied,in:folder,original:"original",text:"edited")
      precondition(readLabel(folder,1) == "edited")
      do {
        try TrainingDataset.revise(copied,in:folder,original:"original",text:"stale")
        preconditionFailure()
      } catch is TrainingError {}
      do {
        try TrainingDataset.revise(images[0],in:folder,original:"  original\n",text:"reject")
        preconditionFailure()
      } catch is TrainingError {}
      precondition(readLabel(folder,1) == "edited")
      for auto in [false,true] {
        let copy = try await TrainingDataset.create(images,in:source,automatic:auto,caption:"fallback")
        precondition(readLabel(copy,1) == (auto ? "original" : "fallback") && readLabel(copy,2) == "fallback")
      }
      let before = try fm.contentsOfDirectory(atPath:source.path).sorted()
      for mode in 0...2 {
        let operation = Task {
          try await TrainingDataset.create(images,in:source,automatic:true,caption:"fallback",
            describe:{ _ in
              if mode == 1 { throw TrainingError("interpreter stopped") }
              if mode == 2 { withUnsafeCurrentTask { $0?.cancel() }; return "cancelled" }
              return " "
            })
        }
        do { _ = try await operation.value; preconditionFailure() }
        catch is CancellationError { precondition(mode == 2) }
        catch is TrainingError { precondition(mode != 2) }
        let after = try fm.contentsOfDirectory(atPath:source.path).sorted()
        precondition(before == after)
      }
      let original = try String(contentsOf:label,encoding:.utf8)
      precondition(original == "  original\n")
      print("Dataset copies, caption precedence, missing and empty labels, errors and cancellation OK")
    }
    flow.layers = [Workflow.Layer(url: second)]
    let blue = NSBitmapImageRep(data: try composite(flow))!
    precondition(blue.pixelsWide == 768 && blue.pixelsHigh == 1408)
    precondition(blue.colorAt(x: 384, y: 704)!.blueComponent > 0.9)
    let imageModel = Checkpoint(file:"test.ckpt",name:"Test",kind:"image")
    func api(_ values:[String:Any], image:Bool = false) throws -> ImageRequest {
      try ImageRequest(data:JSONSerialization.data(withJSONObject:values),imageToImage:image,
        defaults:ImageDefaults(flow),installed:[imageModel,.initial],directory:dir)
    }
    let textRequest = try api(["model":"Test","prompt":"sample","cfg_scale":4.5,
      "negative_prompt":"grain","sampler_name":"DDIM","steps":9,"seed":42])
    let textArgs = try textRequest.arguments(in:dir)
    precondition(textArgs.contains("--prompt=sample") && textArgs.contains("--negative-prompt=grain"))
    precondition(textArgs.contains("--offline") && !textArgs.contains("--image"))
    precondition(textRequest.flow.sampler == 2 && textRequest.flow.guidance == 4.5)
    let inputPNG = blue.representation(using:.png,properties:[:])!
    let payload:[String:Any] = ["model":"test.ckpt","prompt":"sample","width":768,"height":1408,
      "init_images":[inputPNG.base64EncodedString()],"denoising_strength":0.64]
    let imageRequest = try api(payload,image:true)
    let imageArgs = try imageRequest.arguments(in:dir)
    precondition(imageArgs.contains("--image") && imageArgs.contains("0.64") && imageRequest.input == inputPNG)
    precondition((try? api(payload)) == nil)
    precondition((try? api(["model":Checkpoint.initial.file,"prompt":"test"])) == nil)
    precondition((try? api(["model":"Test","prompt":"test","cfg_scale":2,"guidance_scale":3])) == nil)
    precondition((try? api(["model":"Test","prompt":"test","width":-1])) == nil)
    precondition((try? api(["model":"Test","prompt":"test","video":"test"])) == nil)
    precondition((try? api(payload.merging(["width":512]) { _,new in new },image:true)) == nil)
    print("HTTP image requests, aliases, dimensions and offline engine arguments OK")
    flow.layers![0].scale = 0.25
    flow.layers![0].x = 0.25
    flow.layers![0].y = -0.125
    flow.layers![0].angle = 30
    let moved = NSBitmapImageRep(data:try composite(flow))!
    precondition(moved.colorAt(x:576,y:528)!.blueComponent > 0.9)
    precondition(moved.colorAt(x:384,y:704)!.redComponent > 0.9)
    print("Transformed layer geometry OK")
    flow.layers![0].visible = false
    let red = NSBitmapImageRep(data: try composite(flow))!
    precondition(red.colorAt(x: 384, y: 704)!.redComponent > 0.9)
    var planes = flow
    planes.layers = nil
    planes[.base].opacity = 0.5
    precondition(planes.needsComposite)
    let faded = NSBitmapImageRep(data:try composite(planes))!
    precondition(abs(faded.colorAt(x:384,y:704)!.alphaComponent - 0.5) < 0.03)
    planes[.base].visible = false
    precondition(!planes.hasReference && planes.image == flow.image)
    planes.layers = [Workflow.Layer(url:second)]
    planes.removePlane(.base)
    precondition(planes.hasReference && planes.image == nil && planes.layers?.count == 1)
    print("Layer compositing OK")
    flow.mode = .still
    flow.strokes = [Workflow.Stroke(points:[CGPoint(x:0.25,y:0.125)],width:0.1,
      red:0,green:1,blue:0,erase:false,mask:true)]
    let mask = try canvasMask(flow)!
    precondition(mask.bytes[176*768+192] == 2 && mask.bytes[1232*768+192] == 3)
    planes = flow
    planes[.mask].visible = false
    let disabledMask = try canvasMask(planes)
    precondition(disabledMask == nil && planes.contains(.mask))
    planes[.mask].visible = true
    let enabledMask = try canvasMask(planes)
    precondition(enabledMask?.bytes == mask.bytes)
    flow.strokes![0].mask = false
    let painted = NSBitmapImageRep(data: try composite(flow))!
    precondition(painted.colorAt(x:192,y:176)!.greenComponent > 0.9)
    planes.strokes?.append(flow.strokes![0])
    planes[.paint].opacity = 0.5
    let translucent = NSBitmapImageRep(data:try composite(planes))!
    // The square base is centered in a portrait frame. The stroke lies above the photo.
    let tint = translucent.colorAt(x:192,y:176)!
    precondition(tint.greenComponent > 0.9 && abs(tint.alphaComponent - 0.5) < 0.04)
    planes[.paint].visible = false
    let hidden = NSBitmapImageRep(data:try composite(planes))!
    precondition(hidden.colorAt(x:192,y:176)!.alphaComponent < 0.01 && planes.masked)
    let roundtrip = try JSONDecoder().decode(Workflow.self,from:JSONEncoder().encode(planes))
    precondition(roundtrip == planes)
    planes.removePlane(.paint)
    precondition(planes.masked && !planes.contains(.paint))
    print("Plane opacity, visibility, mask isolation and persistence OK")
    var eraser = flow.strokes![0]
    eraser.erase = true
    flow.strokes!.append(eraser)
    let cleared = NSBitmapImageRep(data: try composite(flow))!
    precondition(cleared.colorAt(x:192,y:176)!.greenComponent < 0.1)
    print("Mask orientation, brush and eraser OK")
    let matte = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2,pixelsHigh:2,
      bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
      bytesPerRow:0,bitsPerPixel:0)!
    for y in 0..<2 {
      let value: CGFloat = y == 0 ? 1 : 0
      let color = NSColor(deviceRed:value,green:value,blue:value,alpha:1)
      for x in 0..<2 { matte.setColor(color,atX:x,y:y) }
    }
    let png = matte.representation(using:.png,properties:[:])!
    do {
      let canvas = ImageSize(512,768)
      let placement = TensorPlacement(origin:CGPoint(x:16,y:48),pixels:CGSize(width:160,height:192),scale:240)
      let rect = try placement.rect(canvas:canvas,offset:CGPoint(x:32,y:16),zoom:240)!
      precondition(rect.minX == -0.0625 && rect.maxX == 0.25 && rect.height == 0.25)
      let layer = Workflow.Layer(url:second,x:rect.midX-0.5,y:rect.midY-0.5,nativeExtent:rect.size)
      var positioned = Workflow.emptyCanvas()
      positioned.imageSize = canvas
      positioned.layers = [layer]
      let firstImage = NSBitmapImageRep(data:try composite(positioned))!
      precondition(firstImage.colorAt(x:20,y:80)!.blueComponent > 0.9)
      precondition(firstImage.colorAt(x:140,y:80)!.alphaComponent < 0.01)
      precondition(firstImage.colorAt(x:20,y:260)!.alphaComponent < 0.01)
      let worker = NSBitmapImageRep(data:try TensorPlacement.render(positioned))!
      precondition(worker.colorAt(x:20,y:80)!.blueComponent > 0.9)
      precondition(worker.colorAt(x:140,y:80)!.alphaComponent < 0.01)
      precondition(worker.colorAt(x:20,y:260)!.alphaComponent < 0.01)
      let translated = layer.moved(by:CGSize(width:128,height:96),in:CGSize(width:256,height:384))
      positioned.layers = [translated]
      let shifted = NSBitmapImageRep(data:try composite(positioned))!
      precondition(shifted.colorAt(x:20,y:80)!.alphaComponent < 0.01)
      precondition(shifted.colorAt(x:240,y:270)!.blueComponent > 0.9)
      let input = dir.appendingPathComponent("half.png")
      try png.write(to:input)
      let mask = dir.appendingPathComponent("aligned.png")
      try TensorPlacement.mask([(input,rect),(input,rect.offsetBy(dx:0.5,dy:0.25))],canvas:canvas).write(to:mask)
      positioned.maskImage = mask
      let selection = try canvasMask(positioned)!
      precondition(selection.bytes[80*512+20] == 2 && selection.bytes[180*512+20] == 3)
      precondition(selection.bytes[270*512+240] == 2 && selection.bytes[270*512+20] == 3)
      let revision = Revision(flow:positioned)
      let path = dir.appendingPathComponent("positioned.vwproject")
      try ProjectArchive(active:revision.id,entries:[revision]).export(to:path)
      let loaded = try ProjectArchive.load(from:path,models:dir,store:RevisionStore(folder:dir.appendingPathComponent("Positioned")))
      precondition(loaded.format == 3 && loaded.entries[0].flow.layers?.first?.nativeExtent == rect.size)
      let saved = NSBitmapImageRep(data:try composite(loaded.entries[0].flow))!
      precondition(saved.colorAt(x:240,y:270)!.blueComponent > 0.9)
      print("Native layer clipping, signed offset, zoom, mask union, dragging and format 3 OK")
    }
    do {
      let codes:[UInt8] = [0,1,2,3,4,129,250,252]
      let packed = try NativeMask(width:4,height:2,bytes:codes)
      let url = try packed.write(to:dir)
      let decoded = try NativeMask(reading:url)
      precondition(decoded.bytes == codes)
      let preview = try decoded.image(preview:true)
      let pixels = preview.dataProvider!.data!
      precondition(Array(UnsafeBufferPointer(start:CFDataGetBytePtr(pixels),count:8)) == [255,255,255,0,255,127,7,7])
      precondition((try? NativeMask(width:1,height:1,bytes:[255])) == nil)
      var request = Workflow.emptyCanvas()
      request.imageSize = ImageSize(128,128)
      request.maskImage = url
      request.packedMask = true
      let initial = try canvasMask(request)!
      for y in 0..<128 {
        for x in 0..<128 { precondition(initial.bytes[y*128+x] == codes[(y/64)*4+x/32]) }
      }
      var placed = try NativeMask.blank(request.imageSize)
      placed.place(decoded,in:CGRect(x:-0.25,y:0.25,width:1,height:0.5))
      precondition(placed.bytes[32*128] == 1 && placed.bytes[65*128+63] == 250 && placed.bytes[65*128+96] == 3)
      let add = Workflow.Stroke(points:[CGPoint(x:0.88,y:0.25)],width:0.10,red:0,green:0,blue:0,erase:false,mask:true)
      let erase = Workflow.Stroke(points:[CGPoint(x:0.38,y:0.75)],width:0.10,red:0,green:0,blue:0,erase:true,mask:true)
      request.strokes = [add,erase]
      let edited = try canvasMask(request)!
      precondition(edited.bytes[32*128+112] == 2 && edited.bytes[96*128+48] == 3)
      precondition(edited.bytes[96*128+80] == 250 && edited.bytes[96*128+112] == 252)
      let revision = Revision(flow:request,initial:true)
      let project = dir.appendingPathComponent("Regions.vwproject")
      try ProjectArchive(active:revision.id,entries:[revision]).export(to:project)
      let restored = try ProjectArchive.load(from:project,models:dir,store:RevisionStore(folder:dir.appendingPathComponent("RegionsStore")))
      precondition(restored.format == 11 && restored.entries[0].flow.packedMask == true)
      let final = try canvasMask(restored.entries[0].flow)!
      precondition(final.bytes == edited.bytes)
      request.audioStart = 0.25
      request.motionStart = 0.375
      let timed = Revision(flow:request,initial:true)
      let timedURL = dir.appendingPathComponent("Timing.vwproject")
      try ProjectArchive(active:timed.id,entries:[timed]).export(to:timedURL)
      let reopened = try ProjectArchive.load(from:timedURL,models:dir,store:RevisionStore(folder:dir.appendingPathComponent("TimingStore")))
      precondition(reopened.format == 12 && reopened.entries[0].flow.audioStart == 0.25
        && reopened.entries[0].flow.motionStart == 0.375)
      request.removePlane(.mask)
      precondition(request.packedMask == nil && !request.masked)
      print("Packed mask alpha, nearest resizing, placement, edits and format 11 OK")
    }
    let top = try ColorSelection(png:png,point:CGPoint(x:0.1,y:0.1),tolerance:0)
    precondition(top.count == 2 && Array(top.mask) == [255,255,0,0])
    let topLayer = NSBitmapImageRep(data:try top.png(asMask:false))!
    precondition(topLayer.colorAt(x:0,y:0)!.alphaComponent == 1 && topLayer.colorAt(x:0,y:1)!.alphaComponent == 0)
    let emptyRegion = try ColorSelection(png:top.png(asMask:false),point:CGPoint(x:0.5,y:1),tolerance:0)
    precondition(top.hasVisiblePixels && !emptyRegion.hasVisiblePixels)
    let backgroundRegion = try ColorSelection(png:top.png(asMask:false),point:CGPoint(x:0.5,y:1),tolerance:255)
    precondition(!backgroundRegion.hasVisiblePixels && backgroundRegion.count == 2)
    let selectionFile = dir.appendingPathComponent("selected.png")
    try top.png(asMask:true).write(to:selectionFile)
    do {
      var drawing = flow
      drawing.image = nil
      drawing.layers = nil
      drawing.maskImage = nil
      drawing.imageSize = ImageSize(256,256)
      let line = Workflow.Stroke(points:[CGPoint(x:0.5,y:0.05),CGPoint(x:0.5,y:0.95)],width:0.2,
        red:0,green:1,blue:0,erase:false,mask:false,clip:selectionFile)
      drawing.strokes = [line]
      let clipped = NSBitmapImageRep(data:try composite(drawing))!
      precondition(clipped.colorAt(x:128,y:64)!.greenComponent > 0.95)
      precondition(clipped.colorAt(x:128,y:192)!.alphaComponent < 0.01)
      var full = line
      full.clip = nil
      var rubber = line
      rubber.erase = true
      drawing.strokes = [full,rubber]
      let erased = NSBitmapImageRep(data:try composite(drawing))!
      precondition(erased.colorAt(x:128,y:64)!.alphaComponent < 0.01)
      precondition(erased.colorAt(x:128,y:192)!.greenComponent > 0.95)
      var masking = line
      masking.mask = true
      drawing.strokes = [full,rubber,masking]
      let selectedMask = try canvasMask(drawing)!
      precondition(selectedMask.bytes[64*256+128] == 2 && selectedMask.bytes[192*256+128] == 3)
      var maskFull = full
      maskFull.mask = true
      var unmask = rubber
      unmask.mask = true
      drawing.strokes = [full,rubber,maskFull,unmask]
      let remaining = try canvasMask(drawing)!
      precondition(remaining.bytes[64*256+128] == 3 && remaining.bytes[192*256+128] == 2)
      precondition(drawing.media.filter { $0 == selectionFile }.count == 1)
      let projectURL = dir.appendingPathComponent("Selections.vwproject")
      let entry = Revision(flow:drawing)
      try ProjectArchive(active:entry.id,entries:[entry]).export(to:projectURL)
      let manifest = try Data(contentsOf:projectURL.appendingPathComponent("Project.json"))
      let encoded = try JSONDecoder().decode(ProjectArchive.self,from:manifest)
      precondition(encoded.format == 2 && !String(decoding:manifest,as:UTF8.self).contains(dir.path))
      let imported = try ProjectArchive.load(from:projectURL,models:dir,
        store:RevisionStore(folder:dir.appendingPathComponent("SelectionStore"))).entries[0].flow
      precondition(imported.clipFiles().count == 1 && !imported.media.contains(selectionFile))
      let copied = try canvasMask(imported)!
      precondition(copied.bytes == remaining.bytes)
      let offline = drawing.relinked([selectionFile:dir.appendingPathComponent("missing-region.png")])
      precondition((try? composite(offline)) == nil && (try? canvasMask(offline)) == nil)
      let legacy = try JSONDecoder().decode(Workflow.Stroke.self,from:JSONEncoder().encode(full))
      precondition(legacy.clip == nil)
      print("Bounded brush, eraser, masking, unmasking, portable clips and missing selection rejection OK")
    }
    var regionFlow = flow
    regionFlow.strokes = nil
    regionFlow.maskImage = selectionFile
    let region = try canvasMask(regionFlow)!
    precondition(region.bytes[176*768+192] == 2 && region.bytes[1232*768+192] == 3)
    matte.setColor(NSColor(deviceRed:0,green:0,blue:0,alpha:1),atX:1,y:0)
    matte.setColor(NSColor(deviceRed:1,green:1,blue:1,alpha:1),atX:1,y:1)
    let diagonal = matte.representation(using:.png,properties:[:])!
    let corner = try ColorSelection(png:diagonal,point:CGPoint(x:1,y:1),tolerance:16)
    precondition(corner.count == 1 && Array(corner.mask) == [0,0,0,255])
    let whole = try ColorSelection(png:diagonal,point:.zero,tolerance:255)
    precondition(whole.count == 4)
    do {
      let whites = try ColorSelection(png:diagonal,point:.zero,tolerance:0,contiguous:false)
      precondition(Array(whites.mask) == [255,0,0,255] && whites.count == 2)
      let added = try ColorSelection(png:diagonal,point:.zero,tolerance:0,operation:.add,base:corner.mask)
      precondition(added.mask == whites.mask)
      let removed = try ColorSelection(png:diagonal,point:.zero,tolerance:0,operation:.subtract,base:added.mask)
      precondition(removed.mask == corner.mask && removed.rgba == corner.rgba)
      let overlap = try ColorSelection(png:diagonal,point:.zero,tolerance:0,contiguous:false,
        operation:.intersect,base:top.mask)
      precondition(Array(overlap.mask) == [255,0,0,0])
      let inverted = try ColorSelection(png:diagonal,point:.zero,tolerance:0,contiguous:false,invert:true)
      precondition(Array(inverted.mask) == [0,255,255,0] && inverted.count == 2 && inverted.hasVisiblePixels)
      let cutout = NSBitmapImageRep(data:try inverted.png(asMask:false))!
      precondition(cutout.colorAt(x:0,y:0)!.alphaComponent == 0 && cutout.colorAt(x:1,y:0)!.alphaComponent == 1)
      let empty = try ColorSelection(png:diagonal,point:.zero,tolerance:255,operation:.subtract,base:top.mask)
      precondition(empty.count == 0 && !empty.hasVisiblePixels && empty.rgba.allSatisfy { $0 == 0 })
      let transparent = try ColorSelection(png:top.png(asMask:false),point:.zero,tolerance:255,
        contiguous:false,invert:true)
      precondition(!transparent.hasVisiblePixels && transparent.count == 2 && transparent.mask == emptyRegion.mask)
      precondition((try? ColorSelection(png:diagonal,point:.zero,tolerance:0,base:Data([255]))) == nil)
      print("Combined selections, disconnected regions, inversion and transparent cutouts OK")
    }
    print("Contiguous color selection, alpha cutout, tolerance and mask orientation OK")
    let file = dir.appendingPathComponent("mask.png")
    try png.write(to:file)
    flow.maskImage = file
    eraser.mask = true
    flow.strokes!.append(eraser)
    let imported = try canvasMask(flow)!
    precondition(imported.bytes[176*768+192] == 3)
    precondition(imported.bytes[176*768+576] == 2 && imported.bytes[1232*768+576] == 3)
    let cropped = try CanvasLocation.crop(png,frame:CGRect(x:0,y:0,width:100,height:100),
      viewport:CGSize(width:100,height:50))
    let upper = NSBitmapImageRep(data:cropped)!
    precondition(upper.pixelsWide == 2 && upper.pixelsHigh == 1 && upper.colorAt(x:0,y:0)!.redComponent > 0.95)
    let viewport = CGSize(width:798,height:1434)
    let frame = CanvasLocation.frame(flow,viewport:viewport,fit:0,zoom:1,offset:.zero)
    precondition(frame.width == 768 && frame.height == 1408 && frame.midX == 399 && frame.midY == 717)
    let location = CanvasLocation(fit:1,zoom:2,x:0.125,y:-0.25)
    for size in [viewport,CGSize(width:403,height:519),CGSize(width:620,height:294)] {
      let fitted = location.frame(flow,viewport:size)
      precondition(abs((fitted.midX-size.width/2)/fitted.width - 0.125) < 0.0001)
      precondition(abs((fitted.midY-size.height/2)/fitted.height + 0.25) < 0.0001)
      let shift = location.panned(CGSize(width:-fitted.width/8,height:fitted.height/4),in:fitted)
      precondition(shift == .zero)
    }
    var square = flow
    square.imageSize = ImageSize(512,512)
    let ref = CanvasLocation.frame(square,viewport:CGSize(width:403,height:519),fit:0,zoom:1,offset:.zero)
    precondition(ref.width == 373 && ref.minY+55 == 128)
    let visibleSize = CGSize(width:403,height:519)
    precondition(CanvasLocation.badgeOffset(frame:ref,viewport:visibleSize) == .zero)
    let fill = CanvasLocation.frame(square,viewport:visibleSize,fit:2,zoom:1,offset:.zero)
    precondition(CanvasLocation.badgeOffset(frame:fill,viewport:visibleSize) == CGSize(width:45,height:0))
    precondition(CanvasLocation.badgeOffset(frame:fill.offsetBy(dx:0,dy:-200),viewport:visibleSize) == CGSize(width:45,height:187))
    precondition(CanvasLocation.badgeOffset(frame:ref.offsetBy(dx:400,dy:0),viewport:visibleSize) == nil)
    for fit in 0...2 {
      let base = CanvasLocation(fit:fit,zoom:1.5,x:-0.18,y:0.26)
      for anchor in [CGPoint.zero,CGPoint(x:0.8,y:0.25),CGPoint(x:0.5,y:0.5)] {
        for factor in [0.01,0.7,1.0,2,10] {
          let next = base.scaled(factor,anchor:anchor,flow:flow,viewport:visibleSize)
          let a = base.frame(flow,viewport:visibleSize)
          let b = next.frame(flow,viewport:visibleSize)
          let px = visibleSize.width*anchor.x, py = visibleSize.height*anchor.y
          precondition(next.valid && next.zoom == min(6,max(0.1,base.zoom*factor)))
          precondition(abs((px-a.minX)/a.width-(px-b.minX)/b.width) < 0.00001)
          precondition(abs((py-a.minY)/a.height-(py-b.minY)/b.height) < 0.00001)
        }
      }
      precondition(base.scaled(.nan,anchor:.zero,flow:flow,viewport:visibleSize) == base)
    }
    print("Anchored zoom, bounds and three fit modes OK")
    let grid = CanvasGrid(frame:ref,pixelWidth:512)
    precondition(grid.cell == 23.3125 && grid.cell*16 == ref.width)
    for zoom in [0.1,0.5,1,1.25,2,4,6] {
      for pan in [-100.0,-0.5,0,0.25,100] {
        let moved = CanvasLocation(fit:0,zoom:zoom,x:pan,y:-pan).frame(square,viewport:viewport)
        let pattern = CanvasGrid(frame:moved,pixelWidth:512)
        precondition((12...48).contains(pattern.cell))
        for (offset,first) in [(moved.minX,pattern.start.x),(moved.minY,pattern.start.y)] {
          let periods = (offset-first)/(2*pattern.cell)
          precondition(first <= 0 && first > -2*pattern.cell && abs(periods-periods.rounded()) < 1e-8)
        }
      }
    }
    print("Canvas grid aligned at 512, seven zoom levels and five pan offsets")
    let copy = try JSONDecoder().decode(CanvasLocation.self,from:JSONEncoder().encode(location))
    precondition(location == copy && copy.valid && !CanvasLocation(fit:3,zoom:1,x:0,y:0).valid)
    print("Imported masks, mask erasing, viewport crop and canvas location OK")
    let hintURL = dir.appendingPathComponent("Control.png")
    try png.write(to:hintURL)
    do {
      var grid = ColorGrid(canvas:ImageSize(768,1408))
      precondition(grid.columns == 12 && grid.rows == 22 && grid.valid)
      let area = CGSize(width:120,height:220)
      precondition(grid.cell(at:CGPoint(x:119,y:219),in:area) == 263)
      precondition(grid.cell(at:CGPoint(x:120,y:220),in:area) == nil)
      grid.stroke(from:0,to:11,color:[255,0,0])
      grid.stroke(from:263,to:252,color:[0,0,255])
      precondition(grid.rgb.prefix(36) == Data(Array(repeating:[UInt8(255),0,0],count:12).joined()))
      let scaled = grid.resized(to:ImageSize(1536,2816))
      precondition(scaled.rgb.count == 24*44*3 && scaled.rgb.suffix(3) == Data([0,0,255]))
      let sample = try ColorGrid.sample([(selectionFile,CGRect(x:0,y:0,width:1,height:1))],canvas:ImageSize(128,128))
      precondition(sample.rgb[0] > 250 && sample.rgb[6] < 5)
      var draft = Workflow.emptyCanvas()
      draft.controls = ["color.ckpt":1]
      draft.imageSize = ImageSize(768,1408)
      draft.palette = grid
      precondition(!draft.usesCanvas && !draft.hasReference && draft.media.isEmpty)
      let control = ControlInput(type:"t2iadapter",mode:"color")
      precondition(control.issue(canvas:false,custom:true,board:true,version:"v1") != nil)
      precondition(control.issue(canvas:false,custom:false,board:false,version:"v1",palette:true) == nil)
      draft.palette?.enabled = false
      precondition(!draft.hasPalette && draft.usesCanvas)
      let revision = Revision(flow:draft)
      let path = dir.appendingPathComponent("Palette.vwproject")
      let store = RevisionStore(folder:dir.appendingPathComponent("PaletteHistory"))
      try ProjectArchive(active:revision.id,entries:[revision]).export(to:path)
      let project = try ProjectArchive.load(from:path,models:dir,store:store)
      var restored = project.entries[0].flow
      precondition(project.format == 9 && restored.palette == draft.palette)
      restored.palette?.enabled = true
      precondition(restored.hasPalette && restored.palette == grid)
      restored.palette?.rgb = Data([1,2,3])
      precondition(!restored.validParameters && !restored.hasPalette)
      var pose = PoseGuide(people:[PoseGuide.figure(draft.imageSize)])
      let rgba = try pose.raster(draft.imageSize)
      let nose = pose.people[0][0]
      let offset = 4*(Int(nose.y*1408)*768 + Int(nose.x*768))
      precondition(rgba[offset] == 255 && rgba[offset+1] == 0 && rgba[offset+2] == 0)
      pose.move(0,joint:4,by:CGSize(width:-2,height:0))
      precondition(pose.people[0][4].x == 0 && pose.people[0][0] == nose)
      pose.move(0,joint:nil,by:CGSize(width:-1,height:2))
      precondition(pose.valid && pose.people[0][10].y == 1 && pose.people[0][0].x == nose.x)
      draft.pose = pose
      let input = ControlInput(type:"controlnet",mode:"pose")
      precondition(!draft.usesCanvas && draft.hasPose)
      precondition(input.issue(canvas:true,custom:false,board:false,version:"v1") != nil)
      precondition(input.issue(canvas:false,custom:false,board:false,version:"v1",pose:true) == nil)
      let withPose = Revision(flow:draft)
      let posePath = dir.appendingPathComponent("Pose.vwproject")
      try ProjectArchive(active:withPose.id,entries:[withPose]).export(to:posePath)
      let decoded = try ProjectArchive.load(from:posePath,models:dir,store:store)
      precondition(decoded.format == 10 && decoded.entries[0].flow.pose == pose)
      draft.pose?.enabled = false
      precondition(!draft.hasPose && draft.usesCanvas)
      draft.pose?.people[0].removeLast()
      precondition(!draft.validParameters)
      print("Pose pixels, motion limits, visibility and format 10 OK")
      print("Palette sampling, painting, scale, visibility and format 9 OK")
    }
    do {
      var draft = Workflow.emptyCanvas()
      draft.controls = ["scribble.ckpt":1]
      let control = ControlInput(type:"t2iadapter",mode:"scribble")
      precondition(control.issue(canvas:true,custom:false,board:false,version:"v1") != nil)
      precondition(control.issue(canvas:false,custom:false,board:false,version:"v1",sketch:true) == nil)
      let diagonal = Workflow.Stroke(points:[CGPoint(x:0.25,y:0.25),CGPoint(x:0.75,y:0.75)],
        width:0.06,red:0,green:0,blue:0,erase:false,mask:true,clip:selectionFile)
      let erase = Workflow.Stroke(points:[CGPoint(x:0.25,y:0.75)],width:0.1,
        red:0,green:0,blue:0,erase:true,mask:true)
      draft.sketch = Workflow.Sketch(image:selectionFile,lines:[diagonal,erase])
      precondition(!draft.hasReference && !draft.usesCanvas && !draft.masked)
      let pixels = try canvasSketch(draft)!.bytes
      precondition(pixels[128*512+128] == 0 && pixels[128*512+384] == 255)
      precondition(pixels[384*512+128] == 255 && pixels[384*512+384] == 0)
      draft.sketch?.image = nil
      let clipped = try canvasSketch(draft)!.bytes
      precondition(clipped[128*512+128] == 0 && clipped[384*512+384] == 255)
      draft.sketch?.image = selectionFile
      draft.sketch?.enabled = false
      let hidden = try canvasSketch(draft)
      precondition(hidden == nil && draft.usesCanvas)
      let entry = Revision(flow:draft)
      let location = dir.appendingPathComponent("Sketch.vwproject")
      let store = RevisionStore(folder:dir.appendingPathComponent("SketchHistory"))
      try ProjectArchive(active:entry.id,entries:[entry]).export(to:location)
      let imported = try ProjectArchive.load(from:location,models:dir,store:store)
      var restored = imported.entries[0].flow
      precondition(imported.format == 8 && restored.activeSketch == nil && restored.media.count == 1)
      restored.sketch?.enabled = true
      let loaded = try canvasSketch(restored)!.bytes
      precondition(loaded == pixels && restored.sketch?.image != selectionFile)
      restored.image = hintURL
      let withSketch = try composite(restored)
      restored.sketch = nil
      let withoutSketch = try composite(restored)
      precondition(withSketch == withoutSketch)
      print("Sketch polarity, erasing, clipping, PNG isolation and format 8 OK")
    }
    do {
      var draft = Workflow.emptyCanvas()
      draft.controls = ["test.ckpt":1]
      draft.setControlImage(hintURL)
      precondition(!draft.usesCanvas && !draft.hasReference)
      draft.controlImageDisabled = true
      precondition(draft.activeControlImage == nil && draft.usesCanvas && draft.media == [hintURL])
      let entry = Revision(flow:draft)
      let location = dir.appendingPathComponent("Custom.vwproject")
      let store = RevisionStore(folder:dir.appendingPathComponent("CustomHistory"))
      try ProjectArchive(active:entry.id,entries:[entry]).export(to:location)
      let imported = try ProjectArchive.load(from:location,models:dir,store:store)
      var restored = imported.entries[0].flow
      precondition(imported.format == 7 && restored.activeControlImage == nil && restored.controlImage != nil)
      restored.controlImageDisabled = nil
      let bytes = try Data(contentsOf:restored.activeControlImage!)
      precondition(bytes == png && !restored.usesCanvas)
      restored.setControlImage(nil)
      precondition(restored.media.isEmpty && restored.usesCanvas)
      print("Custom plane and format 7 OK")
    }
    do {
      var map = Workflow.emptyCanvas()
      map.depthImage = hintURL
      map.controls = ["depth.ckpt":1]
      let control = ControlInput(type:"controlnet",mode:"depth")
      precondition(!map.hasReference && !map.usesCanvas && map.media == [hintURL])
      precondition(control.issue(canvas:false,custom:true,board:true,version:"v1") != nil)
      precondition(control.issue(canvas:false,custom:false,board:false,version:"v1",depth:true) == nil)
      map.depthDisabled = true
      precondition(map.activeDepth == nil && map.usesCanvas && map.media == [hintURL])
      let entry = Revision(flow:map)
      let location = dir.appendingPathComponent("Depth.vwproject")
      let store = RevisionStore(folder:dir.appendingPathComponent("DepthHistory"))
      try ProjectArchive(active:entry.id,entries:[entry]).export(to:location)
      let imported = try ProjectArchive.load(from:location,models:dir,store:store)
      var restored = imported.entries[0].flow
      precondition(imported.format == 6 && restored.depthDisabled == true && restored.activeDepth == nil)
      restored.depthDisabled = nil
      let copy = try Data(contentsOf:restored.activeDepth!)
      precondition(copy == png && restored.activeDepth != hintURL && !restored.hasReference)
      restored.image = hintURL
      let withMap = try composite(restored)
      restored.depthImage = nil
      let withoutMap = try composite(restored)
      precondition(withMap == withoutMap)
      print("Depth plane and format 6 OK")
    }
    do {
      var board = Workflow.emptyCanvas()
      let one = Workflow.Mood(url:hintURL,weight:0.625)
      let two = Workflow.Mood(url:hintURL,weight:1.25)
      board.moodboard = [one,two]
      board.controls = ["test.ckpt":1]
      precondition(!board.hasReference && !board.usesCanvas && board.media == [hintURL])
      board.moveMood(two.id,by:-1)
      precondition(board.boardInputs.map { $0.1 } == [1.25,0.625])
      board.moodboard?[1].enabled = false
      precondition(board.boardInputs.count == 1)
      let entry = Revision(flow:board)
      let location = dir.appendingPathComponent("Board.vwproject")
      let store = RevisionStore(folder:dir.appendingPathComponent("BoardHistory"))
      try ProjectArchive(active:entry.id,entries:[entry]).export(to:location)
      let imported = try ProjectArchive.load(from:location,models:dir,store:store)
      let loaded = imported.entries[0].flow
      precondition(imported.format == 5 && loaded.moodboard?.map { $0.id } == [two.id,one.id])
      precondition(loaded.activeMoods.first?.weight == 1.25 && loaded.media.count == 1)
      precondition(loaded.id != board.id && loaded.models == dir && loaded.media.first != hintURL)
      precondition(loaded.relinked([loaded.media[0]:hintURL]).moodboard == board.moodboard)
      board.moodboard = [one,one]
      precondition(!board.validParameters)
      board.moodboard = [Workflow.Mood(url:hintURL,weight:0)]
      precondition(board.boardInputs.isEmpty && board.usesCanvas)
      print("Moodboard and portable references OK")
    }
    flow.controlImage = hintURL
    let store = RevisionStore(folder:dir.appendingPathComponent("History"))
    do {
      let sound = dir.appendingPathComponent("clip.wav")
      let format = AVAudioFormat(standardFormatWithSampleRate:32000,channels:2)!
      do {
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let writer = try AVAudioFile(forWriting:sound,settings:settings)
        let block = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:16000)!
        block.frameLength = 16000
        for channel in 0...1 {
          block.floatChannelData![channel].update(repeating:0,count:16000)
        }
        block.floatChannelData![0][0] = 0.125
        block.floatChannelData![1][9000] = -0.25
        try writer.write(from:block)
      }
      var refs = Workflow()
      refs.checkpoint.fps = 24
      refs.audio = sound
      refs.video = sound
      let valid = await ReferenceMedia(refs).inspect()
      precondition(valid.issue == nil && valid.audio == 0.5 && valid.video == nil)
      precondition(valid.notes(for:refs).contains("El MP4 terminará en silencio."))
      refs.soundtrack = false
      let voiceOnly = await ReferenceMedia(refs).inspect()
      precondition(voiceOnly.issue == nil && voiceOnly.audio == 0.5 && voiceOnly.notes(for:refs).count == 1)
      refs.mode = .joint
      refs.audioStart = 0.5
      precondition(voiceOnly.problem(for:refs) != nil)
      refs.audioStart = 0.25
      refs.motionStart = 0.375
      let timeline = ReferenceMedia.Report(video:3.4,audio:0.5)
      precondition(timeline.problem(for:refs) == nil)
      precondition(timeline.matchingFrames(for:refs,remaining:3.025) == 73)
      precondition(timeline.matchingFrames(for:refs,remaining:0.25) == 22)
      refs.motionStart = -1
      precondition(!refs.validParameters && timeline.problem(for:refs) != nil)
      refs.motionStart = 0.375
      let saved = try JSONDecoder().decode(Workflow.self,from:JSONEncoder().encode(refs))
      precondition(saved.audioStart == 0.25 && saved.motionStart == 0.375)
      refs.motionStart = nil
      refs.audioStart = nil
      print("Media offsets OK")
      let wrongTrack = await ReferenceMedia(refs).inspect()
      precondition(wrongTrack.issue?.contains("video de movimiento") == true)
      refs.mode = .animate
      refs.audio = hintURL
      let ignored = await ReferenceMedia(refs).inspect()
      precondition(ignored.issue == nil && ignored.audio == nil)
      refs.soundtrack = true
      let invalidMix = await ReferenceMedia(refs).inspect()
      precondition(invalidMix.issue?.contains("audio") == true)
      refs.mode = .voice
      refs.audio = URL(string:"https://example.invalid/test.wav")
      let remote = await ReferenceMedia(refs).inspect()
      precondition(remote.issue != nil)
      if let folder = ProcessInfo.processInfo.environment["REFERENCE_TEST_FOLDER"] {
        let inputs = try FileManager.default.contentsOfDirectory(at:URL(fileURLWithPath:folder),
          includingPropertiesForKeys:nil).filter { $0.pathExtension.lowercased() == "mp4" }
        precondition(!inputs.isEmpty)
        refs.mode = .joint
        refs.audio = sound
        for input in inputs {
          refs.video = input
          let joint = await ReferenceMedia(refs).inspect()
          precondition(joint.issue == nil && joint.video != nil && joint.audio == 0.5)
          print("Reference checks",joint.geometry ?? "",joint.video ?? 0)
        }
      }
      print("Reference checks OK")
      let peaks = try ClipWaveform.read(sound,bins:4)
      precondition(peaks == [0.5,0,1,0])
      let group = UUID()
      let info = ClipFrame(group:group,index:0,count:2,fps:4,audio:sound)
      precondition(info.valid && info.duration == 0.5 && info.frame(at:0.2499) == 0)
      precondition(info.frame(at:0.25) == 1 && info.frame(at:10) == 1 && info.frame(at:-1) == 0)
      let fractional = ClipFrame(group:group,index:17,count:56,fps:23.976)
      precondition(fractional.valid && fractional.frame(at:1) == 23)
      precondition(!ClipFrame(group:group,index:2,count:2,fps:12).valid)
      precondition(!ClipFrame(group:group,index:0,count:2,fps:.nan).valid)
      let blank = Workflow.emptyCanvas()
      let a = Revision(flow:blank,output:second,clip:info)
      var b = Revision(flow:blank,output:second,parent:a.id,clip:info)
      precondition(RecordedClip(a,in:ProjectHistory([a,b],project:blank.id)) == nil)
      b.clip?.index = 1
      precondition(b.standalone.clip == nil && b.standalone.parent == nil && b.standalone.output == second)
      let series = RecordedClip(a,in:ProjectHistory([b,a],project:blank.id))!
      precondition(series.frames[0]?.id == a.id && series.frames[1]?.id == b.id)
      let partial = RecordedClip(b,in:ProjectHistory([b],project:blank.id))!
      precondition(partial.frames[0] == nil && partial.frames[1]?.id == b.id)
      let path = dir.appendingPathComponent("Clip.vwproject")
      try ProjectArchive(active:b.id,entries:[b,a]).export(to:path)
      let store = RevisionStore(folder:dir.appendingPathComponent("Clips"))
      let loaded = try ProjectArchive.load(from:path,models:dir,store:store)
      let track = loaded.entries[0].clip!.audio!
      precondition(loaded.format == 4 && track != sound && track == loaded.entries[1].clip?.audio)
      precondition(loaded.entries[0].flow.audio == nil)
      let reread = try ClipWaveform.read(track,bins:4)
      precondition(peaks == reread)
      let manifest = path.appendingPathComponent("Project.json")
      var broken = try JSONDecoder().decode(ProjectArchive.self,from:Data(contentsOf:manifest))
      broken.entries[0].clip?.index = 0
      try JSONEncoder().encode(broken).write(to:manifest)
      precondition((try? ProjectArchive.load(from:path,models:dir,store:store)) == nil)
      print("Clip timing, gaps, waveform, frame order, shared audio and format 4 OK")
    }
    let root = Revision(flow:flow)
    var secondFlow = flow
    secondFlow.seed += 1
    let project = ProjectHistory([root],project:flow.id)
    precondition(project.snapshot(flow,after:root.id,output:nil,action:"Edición") == nil)
    let left = project.snapshot(secondFlow,after:root.id,output:nil,action:"Pincel")!
    secondFlow.seed += 1
    let right = project.snapshot(secondFlow,after:root.id,output:output,action:"Generación")!
    for item in [root,left,right,Revision(flow:Workflow())] { try store.write(item) }
    let archive = try store.read()
    precondition(archive.failed == 0 && archive.entries.count == 4)
    let tree = ProjectHistory(archive.entries,project:flow.id)
    precondition(tree.entries.count == 3 && tree.rows(2).map(\.id) == [right.id])
    var initial = root
    initial.initial = true
    precondition(GalleryStep.left.destination(from:0,count:0) == nil)
    precondition(GalleryStep.left.destination(from:3,count:5) == 3)
    precondition(GalleryStep.right.destination(from:2,count:5) == 2)
    precondition(GalleryStep.down.destination(from:2,count:5) == 4)
    precondition(GalleryStep.up.destination(from:4,count:5) == 1)
    precondition(GalleryStep.down.destination(from:4,count:5) == 4)
    precondition(GalleryStep.right.destination(from:0,count:5) == 1)
    let gallery = ProjectHistory([right,left,initial],project:flow.id)
    precondition(RevisionFilter.edits.heading([initial]) == "0 Ediciones")
    precondition(RevisionFilter.edits.heading(gallery.gallery(.edits)) == "2 Ediciones")
    precondition(gallery.gallery(.recent).map(\.id) == [right.id,root.id])
    precondition(gallery.gallery(.generated).map(\.id) == [right.id])
    precondition(gallery.timeline(current:root.id,head:left.id).map(\.id) == [root.id,left.id])
    precondition(gallery.timeline(current:right.id,head:left.id).map(\.id) == [root.id,right.id])
    let duplicate = right.duplicate(named:"Copia")
    precondition(duplicate.id != right.id && duplicate.flow.id != right.flow.id)
    precondition(duplicate.flow.name == "Copia" && duplicate.output == output && duplicate.parent == nil)
    precondition(!duplicate.isGeneration && right.isGeneration)
    let missing = Revision(flow:flow,output:dir.appendingPathComponent("missing.png"),parent:root.id)
    let relocatedPNG = dir.appendingPathComponent("relocatedPNG.PNG")
    try png.write(to:relocatedPNG)
    let repaired = try await missing.locatingResult(at:relocatedPNG)
    precondition(repaired.output == relocatedPNG && repaired.id == missing.id && repaired.parent == root.id)
    precondition(repaired.flow == flow && repaired.date == missing.date)
    try Data([1,2,3]).write(to:relocatedPNG)
    for invalid in [missing,right,root] {
      do {
        _ = try await invalid.locatingResult(at:relocatedPNG)
        preconditionFailure("Invalid result accepted")
      } catch {}
    }
    let badMovie = dir.appendingPathComponent("invalid.mp4")
    try png.write(to:badMovie)
    do {
      _ = try await right.locatingResult(at:badMovie)
      preconditionFailure("Image accepted as movie")
    } catch {}
    print("Relinked PNG, preserved branch metadata, rejected corrupt or mismatched media")
    if let path = ProcessInfo.processInfo.environment["WORKSPACE_TEST_EXISTING_MOVIE"], !path.isEmpty {
      let existing = URL(fileURLWithPath:path)
      let linked = try await right.locatingResult(at:existing)
      precondition(linked.output == existing && linked.id == right.id && linked.parent == right.parent)
      print("Existing MP4 passed AVFoundation validation without modifying the source")
    }
    var renamed = right.flow
    renamed.name = "Nuevo nombre"
    let rename = gallery.snapshot(renamed,after:right.id,output:nil,action:"Renombrado")!
    precondition(rename.output == right.output && !rename.isGeneration)
    let renamedHistory = ProjectHistory([rename,right,left,root],project:flow.id)
    precondition(renamedHistory.gallery(.generated).map(\.id) == [right.id])
    precondition(renamedHistory.rows(2).map(\.id) == [right.id])
    initial.parent = left.id
    let cycle = ProjectHistory([initial,left],project:flow.id)
    precondition(cycle.ancestry(of:left.id).count == 2)
    let rows = tree.rows(1)
    precondition(rows.count == 3 && rows[0].id == root.id && rows[0].revision.flow == flow)
    precondition(rows.dropFirst().allSatisfy { $0.fork && $0.depth == 1 && $0.revision.parent == root.id })
    print("History archive, branching, duplicate suppression and project isolation OK")
    let portable = dir.appendingPathComponent("Portable.vwproject")
    try Data([1,2,3]).write(to:output)
    var longClip = right
    longClip.flow.frames = 362
    precondition(longClip.flow.frameChoices.contains(362))
    let bundle = ProjectArchive(active:left.id,entries:[longClip,left,root])
    try bundle.export(to:portable)
    let manifest = portable.appendingPathComponent("Project.json")
    let portableJSON = try String(contentsOf:manifest,encoding:.utf8)
    precondition(!portableJSON.contains(dir.path) && !portableJSON.contains("file:///"))
    let contents = try FileManager.default.contentsOfDirectory(atPath:portable.path)
    precondition(contents.count == flow.media.count + 2 && !contents.contains { $0.hasSuffix(".ckpt") })
    let importedStore = RevisionStore(folder:dir.appendingPathComponent("Imported"))
    let unpacked = try ProjectArchive.load(from:portable,models:dir,store:importedStore)
    let persisted = try importedStore.read()
    precondition(persisted.failed == 0 && persisted.entries.count == 3)
    precondition(unpacked.format == 1)
    precondition(unpacked.active != left.id && unpacked.entries[1].id == unpacked.active)
    precondition(unpacked.entries[0].parent == unpacked.entries[2].id && unpacked.entries[1].parent == unpacked.entries[2].id)
    precondition(unpacked.entries[0].flow.frames == 362)
    let restored = unpacked.entries[1].flow
    precondition(restored.id != flow.id && restored.models == dir && restored.image != flow.image)
    let hintData = try Data(contentsOf:restored.controlImage!)
    precondition(restored.controlImage != hintURL && hintData == png)
    let actual = try canvasMask(restored)!
    precondition(actual.bytes == imported.bytes)
    let relink = restored.relinked([restored.image!:second])
    precondition(relink.image == second && relink.layers == restored.layers && relink.strokes == restored.strokes)
    var unsafe = try JSONDecoder().decode(ProjectArchive.self,from:Data(contentsOf:manifest))
    unsafe.entries[0].flow.image = flow.image
    try JSONEncoder().encode(unsafe).write(to:manifest)
    do {
      _ = try ProjectArchive.load(from:portable,models:dir,store:importedStore)
      preconditionFailure("External file reference accepted")
    } catch {}
    let afterFailure = try importedStore.read()
    precondition(afterFailure.entries.count == 3)
    print("Portable history, asset deduplication, relinking, isolation and rejection of external paths OK")
    let empty = dir.appendingPathComponent("empty.ckpt")
    try Data().write(to:empty)
    let index = ComponentIndex(directory:dir,files:["empty.ckpt","test.ckpt","unknown.ckpt","../outside.ckpt"])
    let digest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    let sampleFile = dir.appendingPathComponent("abc.bin")
    try Data("abc".utf8).write(to:sampleFile)
    var read: Int64 = 0
    let match = try ComponentCheck.check(sampleFile,expected:digest.uppercased()) { read = $0 }
    let bad = try ComponentCheck.check(empty,expected:digest) { _ in }
    let unknown = try ComponentCheck.check(sampleFile,expected:nil) { _ in preconditionFailure() }
    precondition(match == .verified && read == 3 && bad == .mismatch && unknown == .unknown)
    precondition(index.bytes == ["test.ckpt":1])
    precondition(index.missing(["test.ckpt","empty.ckpt","empty.ckpt","unknown.ckpt"]) == ["empty.ckpt","unknown.ckpt"])
    var plan = ImportPlan()
    plan.source = dir.appendingPathComponent("Local Test.safetensors")
    plan.name = "Archivo de prueba"
    plan.pixels = 768
    plan.trigger = "example"
    let inspect = try plan.arguments(directory:dir,inspect:true)
    let convert = try plan.arguments(directory:dir,inspect:false)
    precondition(inspect.contains("--dry-run") && convert == inspect.filter { $0 != "--dry-run" })
    precondition(convert.contains("--no-download-missing") && convert.contains("--offline"))
    precondition(!convert.contains("--replace") && convert.contains("--name=Archivo de prueba"))
    precondition(convert[convert.firstIndex(of:"--scale")!+1] == "12")
    print("Model files, missing components and offline importer arguments OK")
    let sample = Sample.read(0, device: MTLCreateSystemDefaultDevice())
    var timing = StepClock()
    timing.mark("sample",seconds:3,pass:1,index:0)
    timing.mark("sample",seconds:5,pass:1,index:1)
    timing.mark("sample",seconds:8,pass:1,index:2)
    timing.mark("sample",seconds:10,pass:2,index:0)
    timing.mark("sample",seconds:14,pass:2,index:1)
    timing.mark("segment",seconds:15)
    timing.mark("sample",seconds:20,pass:2,index:2)
    timing.mark("sample",seconds:22,pass:2,index:4)
    precondition(timing.intervals == [2,3,4])
    try timing.save(to:dir)
    let metrics = dir.appendingPathComponent("medidas.csv")
    try (Sample.header+"\n0.1,0,"+sample.csv+"\n").write(to:metrics,atomically:true,encoding:.utf8)
    let summary = try RunMetrics.read(dir)
    precondition(summary.intervals == [2,3,4] && summary.peakMetal == sample.metal && summary.count == 1)
    let memoryRows = Sample.header + "\n0,0,10,1,2,3,0,1,4,0.2\n3,1,20,7,8,9,1,1,10,0.5\n4,1,30,6,8,11,1,2,12,1\n5,2,40,2,3,4,2,1,5,0.1\n"
    try memoryRows.write(to:metrics,atomically:true,encoding:.utf8)
    let memory = try RunMetrics.read(dir)
    precondition(memory.windows.map(\.peakMetal) == [7,2,nil] && memory.windows.map(\.peakRSS) == [11,4,nil])
    precondition(memory.windows.map(\.peakNonfree) == [12,5,nil] && memory.windows.map(\.peakCompressed) == [1,0.1,nil])
    precondition(RunMetrics.csv([memory]).contains(",7.0,11.0,12.0,1.0\n"))
    print("Step memory boundaries, peaks and unavailable samples OK")
    let old = "seconds,pressure,phys_footprint_bytes,rss_bytes,mac_nonfree_bytes,swap_MB,gpu_pct,rc,step,percent,status\n0,1,1000000000,2000000000,3000000000,100,70,0,0,0,ok\n1,2,7,1,2,0,90,0,1,30,ok\n"
    try old.write(to:metrics,atomically:true,encoding:.utf8)
    try "[5.000] Total generation time (including model loading): 4.50 s\nSampling step time (2 step(s)): avg 550 ms, median 550 ms\n".write(to:dir.appendingPathComponent("motor.log"),atomically:true,encoding:.utf8)
    let legacy = try RunMetrics.read(dir)
    precondition(legacy.count == 2 && legacy.gpu == 80 && legacy.peakMetal == nil)
    precondition(legacy.peakRSS == 2 && legacy.peakNonfree == 3 && legacy.pressure == 2)
    precondition(legacy.engine == 4.5 && legacy.average == 0.55 && legacy.median == 0.55)
    precondition(summary.windows.map(\.pass) == [1,1,2] && summary.measuredMedian == 3)
    precondition(summary.measuredMean == 3 && !summary.reconstructed)
    let pilot = dir.appendingPathComponent("legacy")
    try FileManager.default.createDirectory(at:pilot,withIntermediateDirectories:false)
    try old.write(to:pilot.appendingPathComponent("medidas.csv"),atomically:true,encoding:.utf8)
    let progress = "[0.0] \u{1b}[1A\u{1b}[KSampling... 1 / 2 [ ] 3 %\r[1.0] Sampling... 2 / 2 [ ] 50 %\n[4.0] Finishing... [ ] 90 %\n[9.0] Finishing... [ ] 100 %"
    let logURL = pilot.appendingPathComponent("motor.log")
    try progress.write(to:logURL,atomically:true,encoding:.utf8)
    let recovered = try RunMetrics.read(pilot)
    precondition(recovered.reconstructed && recovered.intervals == [1,3])
    precondition(recovered.windows.map(\.gpu) == [70,90] && recovered.windows.map(\.pressureCount) == [0,1])
    precondition(recovered.windows[0].peakRSS == 2 && recovered.windows[0].peakMetal == nil)
    precondition(recovered.windows[0].peakNonfree == 3 && recovered.windows[0].peakCompressed == nil)
    precondition(recovered.swapRise == 0 && recovered.measuredMedian == 2)
    let export = RunMetrics.csv([summary,recovered])
    precondition(!export.contains(dir.path) && !export.contains("legacy") && export.contains("2,log,,2,1.0,4.0,3.0,90.0,1,1,"))
    for incomplete in [String(progress.prefix(47)),progress.replacingOccurrences(of:"2 / 2",with:"3 / 3"),
      progress.replacingOccurrences(of:"[1.0]",with:"[5.0]")] {
      try incomplete.write(to:logURL,atomically:true,encoding:.utf8)
      let interrupted = try RunMetrics.read(pilot)
      precondition(interrupted.intervals.isEmpty)
    }
    print("Event timing, separate passes, current and legacy metrics OK")
    var reports = [RunMetrics]()
    for path in CommandLine.arguments.dropFirst() {
      let measured = try RunMetrics.read(URL(fileURLWithPath:path))
      reports.append(measured)
      print(measured.name,measured.count,measured.engine as Any,measured.measuredMean as Any,measured.measuredMedian as Any,measured.windows.count)
    }
    if let path = ProcessInfo.processInfo.environment["INTERVAL_REPORT"] {
      try RunMetrics.csv(reports).write(toFile:path,atomically:true,encoding:.utf8)
    }
    print("GPU %, Metal GB, footprint GB, RSS GB, swap GB, pressure, nonfree GB, compressed GB")
    print(sample.csv)
    precondition(sample.footprint != nil && sample.pressure != nil)
  }
}
