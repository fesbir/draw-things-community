import Foundation
import DrawThingsCLILib
import NIOCore
import NIOHTTP1
import NIOPosix
import WorkspaceTelemetry

private struct APIResponse {
  let status: HTTPResponseStatus
  let data: Data
  init(_ status:HTTPResponseStatus, _ body:[String:Any]) {
    self.status = status
    data = (try? JSONSerialization.data(withJSONObject:body)) ?? Data("{}".utf8)
  }
  static func error(_ status:HTTPResponseStatus,_ detail:String) -> Self {
    Self(status,["error":"HTTPException","detail":detail,"body":"","errors":""])
  }
}

private final class LocalImages {
  let key: String
  let directory: URL
  let defaults: ImageDefaults
  let models: [Checkpoint]
  let lock = NSLock()
  let reporter = ServiceReporter()

  init(key:String, directory:URL, defaults:ImageDefaults) {
    self.key = key
    self.directory = directory
    self.defaults = defaults
    let available = DrawThingsCLI.workspaceModels(in:directory).filter { $0.kind == "image" }
    let files = ComponentIndex(directory:directory,files:Set(available.flatMap { [$0.file] + $0.components }))
    models = available.filter { files.missing([$0.file] + $0.components).isEmpty }.map(\.checkpoint)
  }

  func options() -> APIResponse {
    var values:[String:Any] = ["width":defaults.width,"height":defaults.height,
      "steps":defaults.steps,"models":models.map(\.file),"batch_size":1,"batch_count":1]
    if let model = defaults.model, models.contains(where:{ $0.file == model }) { values["model"] = model }
    if let guide = defaults.guidance { values["guidance_scale"] = guide }
    if let sampler = defaults.sampler, Workflow.samplers.indices.contains(sampler) {
      values["sampler"] = Workflow.samplers[sampler]
    }
    return APIResponse(.ok,values)
  }

  func generate(_ body:Data, imageToImage:Bool, channel:Channel) -> APIResponse {
    guard lock.try() else { return .error(.conflict,"Engine busy") }
    defer { lock.unlock() }
    let request: ImageRequest
    do {
      request = try ImageRequest(data:body,imageToImage:imageToImage,defaults:defaults,
        installed:models,directory:directory)
    } catch let error as ImageRequest.Invalid { return .error(.unprocessableEntity,error.message) }
    catch { return .error(.unprocessableEntity,"Invalid request") }
    let fm = FileManager.default
    let temporary = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    do {
      try fm.createDirectory(at:temporary,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
      defer { try? fm.removeItem(at:temporary) }
      let args = try request.arguments(in:temporary)
      guard channel.isActive, let sink = fopen("/dev/null","w+") else {
        return .error(.serviceUnavailable,"Client disconnected")
      }
      defer { fclose(sink) }
      reporter.begin()
      defer { reporter.end() }
      let context = DrawThingsCLIContext(input:sink,output:sink,error:sink,environment:[:],
        isStandardOutputTTY:false,resolvePath:{ $0 },cancellationRequested:{ !channel.isActive },
        imageGenerationEvent:{ [reporter] event in
          guard case let .progress(_,mark,_,_) = event else { return }
          switch mark {
          case .sampling(let n): reporter.sample(pass:1,index:n)
          case .secondPassSampling(let n): reporter.sample(pass:2,index:n)
          default: break
          }
        })
      guard DrawThingsCLI.run(arguments:args,context:context) == 0 else {
        return .error(.internalServerError,"Image generation failed")
      }
      let image = try Data(contentsOf:temporary.appendingPathComponent("output.png"))
      return APIResponse(.ok,["images":[image.base64EncodedString()]])
    } catch { return .error(.unprocessableEntity,"Missing model components or unreadable media") }
  }
}

private final class ImageHandler: ChannelInboundHandler {
  typealias InboundIn = HTTPServerRequestPart
  typealias OutboundOut = HTTPServerResponsePart
  let engine: LocalImages
  private var body = Data()
  private var imageToImage = false
  private var done = false
  private var timeout: Scheduled<Void>?
  init(_ engine:LocalImages) { self.engine = engine }

  func channelActive(context:ChannelHandlerContext) {
    let channel = context.channel
    timeout = channel.eventLoop.scheduleTask(in:.seconds(30)) { channel.close(promise:nil) }
    context.fireChannelActive()
  }

  func channelInactive(context:ChannelHandlerContext) {
    timeout?.cancel()
    context.fireChannelInactive()
  }

  func channelRead(context:ChannelHandlerContext,data:NIOAny) {
    guard !done else { return }
    let channel = context.channel
    func finish(_ response:APIResponse) {
      done = true
      timeout?.cancel()
      Self.send(response,on:channel)
    }
    switch unwrapInboundIn(data) {
    case .head(let head):
      guard head.headers.first(name:"Authorization") == "Bearer " + engine.key else {
        return finish(.error(.unauthorized,"Session key required"))
      }
      if head.method == .GET && ["/","/sdapi/v1/options"].contains(head.uri) {
        return finish(engine.options())
      }
      guard head.method == .POST && ["/sdapi/v1/txt2img","/sdapi/v1/img2img"].contains(head.uri)
      else { return finish(.error(.notFound,"Unknown route")) }
      imageToImage = head.uri.hasSuffix("/img2img")
    case .body(let buffer):
      guard body.count + buffer.readableBytes <= 32 * 1024 * 1024 else {
        return finish(.error(.payloadTooLarge,"Request exceeds 32 MiB"))
      }
      body.append(contentsOf:buffer.readableBytesView)
    case .end:
      done = true
      timeout?.cancel()
      DispatchQueue.global(qos:.userInitiated).async { [engine,body,imageToImage] in
        let response = engine.generate(body,imageToImage:imageToImage,channel:channel)
        channel.eventLoop.execute { Self.send(response,on:channel) }
      }
    }
  }

  private static func send(_ response:APIResponse,on channel:Channel) {
    guard channel.isActive else { return }
    var head = HTTPResponseHead(version:.http1_1,status:response.status)
    head.headers.add(name:"Content-Type",value:"application/json")
    head.headers.add(name:"Cache-Control",value:"no-store")
    head.headers.add(name:"Connection",value:"close")
    head.headers.add(name:"Content-Length",value:String(response.data.count))
    var buffer = channel.allocator.buffer(capacity:response.data.count)
    buffer.writeBytes(response.data)
    channel.write(HTTPServerResponsePart.head(head),promise:nil)
    channel.write(HTTPServerResponsePart.body(.byteBuffer(buffer)),promise:nil)
    channel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { _ in channel.close(promise:nil) }
  }

  func errorCaught(context:ChannelHandlerContext,error:Error) { context.close(promise:nil) }
}

enum HTTPService {
  static func start(_ arguments:[String]) -> Never {
    guard arguments.count == 3, let port = Int(arguments[2]), (0...65535).contains(port),
      let key = readLine(), UUID(uuidString:key) != nil, let line = readLine(),
      let defaults = try? JSONDecoder().decode(ImageDefaults.self,from:Data(line.utf8))
    else { exit(64) }
    let directory = URL(fileURLWithPath:arguments[1])
    DispatchQueue.global(qos:.userInitiated).async {
      let group = MultiThreadedEventLoopGroup(numberOfThreads:1)
      do {
        let engine = LocalImages(key:key,directory:directory,defaults:defaults)
        let listener = try ServerBootstrap(group:group).childChannelInitializer { channel in
          channel.pipeline.configureHTTPServerPipeline().flatMap {
            channel.pipeline.addHandler(ImageHandler(engine))
          }
        }.bind(host:"127.0.0.1",port:port).wait()
        guard let bound = listener.localAddress?.port else { exit(1) }
        FileHandle.standardOutput.write(Data("WORKSPACE_READY \(bound)\n".utf8))
        _ = readLine()
        try listener.close().wait()
        try group.syncShutdownGracefully()
        exit(0)
      } catch { exit(1) }
    }
    dispatchMain()
  }
}
