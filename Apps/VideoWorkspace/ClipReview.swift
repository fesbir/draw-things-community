import SwiftUI
import AVFoundation
import ImageIO

struct ClipButton:View {
  @ObservedObject var session:Session
  let entry:Revision
  var badge = false
  var opened:() -> Void = {}
  @ViewState private var clip:RecordedClip?

  var body:some View {
    if let frame = entry.clip {
      Button {
        clip = RecordedClip(entry,in:session.history)
        if clip == nil { session.status = "No se pudo reconstruir el clip." }
      } label: {
        HStack(spacing:3) {
          Image(systemName:"film")
          Text("\(frame.index+1)").monospacedDigit()
        }.font(.system(size:10,weight:.medium)).padding(.horizontal,5).frame(height:20)
          .foregroundStyle(badge ? Color.white : Color.primary)
          .background(Color.black.opacity(badge ? 0.62 : 0.045),in:Capsule())
      }.buttonStyle(.plain).disabled(session.running)
        .accessibilityLabel("Ver clip desde el cuadro \(frame.index+1) de \(frame.count)")
        .help("Ver clip · \(frame.count) cuadros · \(frame.fps.formatted()) fps")
        .sheet(item:$clip) { value in
          ClipReview(clip:value) { revision in
            guard !session.running else { return false }
            session.open(revision)
            guard session.displayedRevision == revision.id else { return false }
            clip = nil
            opened()
            return true
          }
        }
    }
  }
}

private actor ClipDecoder {
  private let cache = NSCache<NSUUID,NSImage>()
  func image(_ frame:Revision?) -> NSImage? {
    guard let frame else { return nil }
    if let existing = cache.object(forKey:frame.id as NSUUID) { return existing }
    let source:CGImageSource?
    if let output = frame.output {
      source = CGImageSourceCreateWithURL(output as CFURL,nil)
    } else if frame.flow.hasReference, let data = try? TensorPlacement.render(frame.flow) {
      source = CGImageSourceCreateWithData(data as CFData,nil)
    } else { return nil }
    guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source,0,[
      kCGImageSourceCreateThumbnailFromImageAlways:true,
      kCGImageSourceCreateThumbnailWithTransform:true,
      kCGImageSourceShouldCacheImmediately:true,
      kCGImageSourceThumbnailMaxPixelSize:1024] as CFDictionary) else { return nil }
    let result = NSImage(cgImage:image,size:.zero)
    cache.totalCostLimit = 32 << 20
    cache.setObject(result,forKey:frame.id as NSUUID,cost:image.bytesPerRow*image.height)
    return result
  }
}

@MainActor private final class ClipTransport:ObservableObject {
  let clip:RecordedClip
  @Published var index:Int
  @Published var image:NSImage?
  @Published var playing = false
  @Published var muted = false
  @Published var loading = true
  @Published var waveform:[Float] = []
  @Published var error = ""
  private var player:AVAudioPlayer?
  private var task:Task<Void,Never>?
  private let decoder = ClipDecoder()

  init(_ clip:RecordedClip) {
    self.clip = clip
    index = clip.info.index
  }

  func prepare() async {
    seek(index)
    guard let url = clip.info.audio else { return }
    let levels = await Task.detached(priority:.utility) { try? ClipWaveform.read(url) }.value
    guard !Task.isCancelled else { return }
    if let levels { waveform = levels }
    else { error = "No se pudo leer la pista de audio." }
  }

  func stop() {
    player?.pause()
    task?.cancel()
    task = nil
    playing = false
  }

  func seek(_ position:Int) {
    stop()
    index = min(clip.info.count-1,max(0,position))
    loading = true
    let revision = clip.frames[index]
    task = Task { [weak self,decoder] in
      let next = await decoder.image(revision)
      guard !Task.isCancelled else { return }
      self?.image = next
      self?.loading = false
    }
  }

  func toggleMute() {
    muted.toggle()
    player?.volume = muted ? 0 : 1
  }

  func play() {
    stop()
    if index == clip.info.count-1 { index = 0 }
    let start = Double(index)/clip.info.fps
    if let url = clip.info.audio {
      do {
        if player == nil { player = try AVAudioPlayer(contentsOf:url) }
        player?.currentTime = start
        player?.volume = muted ? 0 : 1
        if player?.play() != true { error = "No se pudo reproducir el audio." }
      } catch { self.error = "Pista de audio no disponible." }
    }
    let origin = ProcessInfo.processInfo.systemUptime - start
    playing = true
    task = Task { [weak self] in
      while !Task.isCancelled, let self {
        let seconds = ProcessInfo.processInfo.systemUptime - origin
        let position = clip.info.frame(at:seconds)
        let next = await decoder.image(clip.frames[position])
        guard !Task.isCancelled else { return }
        index = position
        image = next
        loading = false
        if seconds >= clip.info.duration { stop(); return }
        let deadline = origin + Double(position+1)/clip.info.fps
        let delay = max(0.001,deadline-ProcessInfo.processInfo.systemUptime)
        try? await Task.sleep(nanoseconds:UInt64(delay*1e9))
      }
    }
  }
}

struct ClipReview:View {
  @StateObject private var transport:ClipTransport
  @Environment(\.dismiss) private var dismiss
  let open:(Revision) -> Bool
  private let coral = Color(red:0.99,green:0.37,blue:0.30)
  init(clip:RecordedClip,open:@escaping (Revision) -> Bool) {
    _transport = StateObject(wrappedValue:ClipTransport(clip))
    self.open = open
  }
  var body:some View {
    let clip = transport.clip
    let frame = clip.frames[transport.index]
    VStack(spacing:0) {
      HStack {
        Image(systemName:"film")
        Text("Clip · \(clip.info.count) cuadros").font(.system(size:14,weight:.medium))
        Text("\(clip.info.fps.formatted()) fps").foregroundStyle(.secondary)
        Spacer()
        Button { dismiss() } label: { Image(systemName:"xmark").frame(width:24,height:24) }
          .buttonStyle(.plain).accessibilityLabel("Cerrar clip").keyboardShortcut(.cancelAction)
      }.padding(.horizontal,15).frame(height:40)
      Divider()
      ZStack {
        Color.black.opacity(0.05)
        if let image = transport.image {
          Image(nsImage:image).resizable().scaledToFit()
        } else if transport.loading { ProgressView().controlSize(.small) }
        else { Label("Cuadro no disponible",systemImage:"photo.badge.exclamationmark") }
      }.clipShape(RoundedRectangle(cornerRadius:10)).padding(.horizontal,15).padding(.top,12)
      VStack(spacing:6) {
        HStack {
          Text("Cuadro \(transport.index+1) de \(clip.info.count)")
          Spacer()
          Text(String(format:"%.3f / %.3f s",Double(transport.index)/clip.info.fps,clip.info.duration))
        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        if !transport.waveform.isEmpty {
          Canvas { context,size in
            let peaks = transport.waveform
            let step = size.width/CGFloat(peaks.count)
            for (i,value) in peaks.enumerated() {
              let h = max(1,CGFloat(value)*size.height)
              let bar = CGRect(x:CGFloat(i)*step,y:(size.height-h)/2,width:max(1,step-1),height:h)
              let played = i*clip.info.count < transport.index*peaks.count
              context.fill(Path(bar),with:.color(played ? coral : .gray.opacity(0.55)))
            }
            let marker = CGFloat(transport.index)/CGFloat(clip.info.count)*size.width
            context.fill(Path(CGRect(x:marker,y:0,width:1.5,height:size.height)),with:.color(coral))
          }.frame(height:22).accessibilityLabel("Forma de onda de la pista de audio")
        }
        Slider(value:Binding(get:{ Double(transport.index) },set:{ transport.seek(Int($0)) }),
          in:0...Double(max(1,clip.info.count-1)),step:1)
          .tint(coral).disabled(clip.info.count < 2).accessibilityLabel("Recorrer clip")
        if clip.frames.count != clip.info.count {
          Text("Faltan cuadros · \(clip.frames.count) de \(clip.info.count) disponibles").font(.caption).foregroundStyle(.secondary)
        }
        if !transport.error.isEmpty { Text(transport.error).font(.caption).foregroundStyle(.secondary) }
        HStack(spacing:12) {
          Button { transport.seek(transport.index-1) } label: { Image(systemName:"backward.frame") }
            .disabled(transport.index == 0).accessibilityLabel("Cuadro anterior").keyboardShortcut(.leftArrow,modifiers:[])
          Button { if transport.playing { transport.stop() } else { transport.play() } } label: {
            Image(systemName:transport.playing ? "pause.fill" : "play.fill").frame(width:18)
          }.accessibilityLabel(transport.playing ? "Pausar" : "Reproducir").keyboardShortcut(.space,modifiers:[])
          Button { transport.seek(transport.index+1) } label: { Image(systemName:"forward.frame") }
            .disabled(transport.index+1 == clip.info.count).accessibilityLabel("Cuadro siguiente").keyboardShortcut(.rightArrow,modifiers:[])
          if let audio = clip.info.audio {
            Button { transport.toggleMute() } label: { Image(systemName:transport.muted ? "speaker.slash" : "speaker.wave.2") }
              .accessibilityLabel(transport.muted ? "Activar audio del clip" : "Silenciar clip")
            Button { NSWorkspace.shared.activateFileViewerSelecting([audio]) } label: { Image(systemName:"waveform") }
              .accessibilityLabel("Mostrar pista en Finder").help("Mostrar pista en Finder")
          }
          Spacer()
          Button("Abrir versión") {
            transport.stop()
            if let frame, !open(frame) { transport.error = "No se pudo abrir la versión." }
          }.buttonStyle(.bordered).disabled(frame == nil)
        }.buttonStyle(.plain).font(.system(size:14)).frame(height:30)
      }.padding(15)
    }.frame(width:516,height:472)
      .background(Color(red:0.955,green:0.96,blue:0.97))
      .task { await transport.prepare() }
      .onDisappear { transport.stop() }
  }
}
