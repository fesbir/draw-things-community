import SwiftUI
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

private actor ThumbnailRenderer {
  static let shared = ThumbnailRenderer()
  private let cache = NSCache<NSString, NSImage>()

  func image(_ version: Revision) async -> NSImage? {
    let key = (version.id.uuidString + (version.output?.absoluteString ?? "")) as NSString
    if let cached = cache.object(forKey:key) { return cached }
    guard !Task.isCancelled else { return nil }
    let image: NSImage?
    if let output = version.output {
      let frame: CGImage?
      if output.pathExtension.lowercased() == "mp4" {
        let generator = AVAssetImageGenerator(asset:AVURLAsset(url:output))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width:288,height:288)
        frame = try? await generator.image(at:.zero).image
      } else if let source = CGImageSourceCreateWithURL(output as CFURL,nil) {
        frame = CGImageSourceCreateThumbnailAtIndex(source,0,[
          kCGImageSourceCreateThumbnailFromImageAlways:true,
          kCGImageSourceCreateThumbnailWithTransform:true,
          kCGImageSourceThumbnailMaxPixelSize:288] as CFDictionary)
      } else { frame = nil }
      image = frame.map { NSImage(cgImage:$0,size:.zero) }
    } else if version.flow.hasReference {
      var preview = version.flow
      let ratio = 288.0 / Double(max(preview.width,preview.height))
      preview.width = max(1,Int(Double(preview.width)*ratio))
      preview.height = max(1,Int(Double(preview.height)*ratio))
      image = autoreleasepool { (try? composite(preview)).flatMap(NSImage.init(data:)) }
    } else { image = nil }
    if let image {
      cache.countLimit = 128
      cache.totalCostLimit = 32 << 20
      cache.setObject(image,forKey:key,cost:288 * 288 * 4)
    }
    return image
  }
}

struct RevisionThumbnail: View {
  let entry: Revision
  var large = false
  @ViewState private var thumbnail: NSImage?
  var body: some View {
    ZStack {
      Color.black.opacity(large ? 0.04 : 0.05)
      if let thumbnail {
        Image(nsImage:thumbnail).resizable().scaledToFit()
      } else if large {
        Path { path in
          path.addRoundedRect(in:CGRect(x:1,y:1,width:30,height:30),cornerSize:CGSize(width:2,height:2))
          path.move(to:CGPoint(x:1,y:24))
          path.addLine(to:CGPoint(x:8,y:17))
          path.addLine(to:CGPoint(x:13,y:22))
          path.addLine(to:CGPoint(x:22,y:14))
          path.addLine(to:CGPoint(x:31,y:23))
        }.stroke(style:StrokeStyle(lineWidth:2.6,lineJoin:.round))
          .overlay(alignment:.topLeading) { Circle().frame(width:4,height:4).offset(x:9,y:8) }
          .frame(width:32,height:32).foregroundStyle(Color(red:0.56,green:0.59,blue:0.65))
          .accessibilityHidden(true)
      } else if !entry.flow.hasReference && entry.output == nil {
        Path { path in
          path.addRect(CGRect(x:1,y:1,width:13,height:13))
          path.move(to:CGPoint(x:1,y:7.5))
          path.addLine(to:CGPoint(x:14,y:7.5))
          path.move(to:CGPoint(x:7.5,y:1))
          path.addLine(to:CGPoint(x:7.5,y:14))
          for origin in [CGPoint(x:1,y:7.5),CGPoint(x:7.5,y:1)] {
            for gap in [0.0,3.25] {
              path.move(to:CGPoint(x:origin.x+gap,y:origin.y))
              path.addLine(to:CGPoint(x:origin.x+6.5,y:origin.y+6.5-gap))
            }
            path.move(to:CGPoint(x:origin.x,y:origin.y+3.25))
            path.addLine(to:CGPoint(x:origin.x+3.25,y:origin.y+6.5))
          }
        }.stroke(lineWidth:1).frame(width:15,height:15).accessibilityHidden(true)
      } else {
        Image(systemName:"photo")
          .font(.system(size:large ? 30 : 15)).symbolVariant(.none).foregroundStyle(.gray)
      }
    }.clipShape(RoundedRectangle(cornerRadius:5))
      .task(id:entry.id.uuidString + (entry.output?.absoluteString ?? "")) {
        thumbnail = nil
        let result = await ThumbnailRenderer.shared.image(entry)
        if !Task.isCancelled { thumbnail = result }
      }
  }
}

extension Workspace {
  func revisionRow(_ row: HistoryRow) -> some View {
    let entry = row.revision
    let selected = session.displayedRevision == entry.id
    return HStack(spacing:0) {
      Button { session.open(entry) } label: {
        HStack(spacing:6) {
          if row.fork { Image(systemName:"arrow.turn.down.right").font(.caption2) }
          RevisionThumbnail(entry:entry).frame(width:36,height:36)
          Text(entry.title).font(.system(size:12.5)).lineLimit(1)
          Spacer(minLength:0)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).help(entry.date.formatted() + " · " + entry.flow.checkpoint.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
      ClipButton(session:session,entry:entry)
      Menu { revisionActions(entry) } label: {
        Image(systemName:"ellipsis").frame(width:22,height:25)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Opciones de versión").padding(.trailing,4)
    }.padding(.horizontal,4).frame(height:43).background(.white,in:RoundedRectangle(cornerRadius:6))
      .overlay(RoundedRectangle(cornerRadius:6).stroke(.black.opacity(selected ? 0.36 : 0.06),lineWidth:0.7))
      .padding(.leading,CGFloat(min(row.depth,4))*6)
      .contextMenu { revisionActions(entry) }
  }

  func locateResult(_ entry:Revision) {
    guard let old = entry.output,
      let url = choose("Localizar " + old.lastPathComponent,
        old.pathExtension.lowercased() == "mp4" ? [.mpeg4Movie] : [.png]) else { return }
    Task { await session.locateResult(entry,at:url) }
  }

  @ViewBuilder func revisionActions(_ entry:Revision) -> some View {
    Button("Abrir versión") {
      session.open(entry)
      if session.displayedRevision == entry.id { historyGallery = false }
    }
    Button("Crear proyecto desde esta versión") {
      if session.duplicate(entry,named:entry.flow.name + " · copia") { historyGallery = false; resetZoom(0) }
    }
    Button("Exportar esta versión…") {
      exportProject(entry.flow,history:false,revision:entry)
    }.disabled(session.transferring)
    if let url = entry.output {
      if FileManager.default.isReadableFile(atPath:url.path) {
        Button("Mostrar resultado en Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
      } else {
        Button("Localizar resultado…") { locateResult(entry) }
          .disabled(session.running || session.transferring)
      }
    }
  }
}

struct HistorySlider: View {
  @ObservedObject var session: Session
  var body: some View {
    let items = session.branch
    let index = items.firstIndex { $0.id == session.displayedRevision } ?? max(0,items.count-1)
    let tips = session.history.branchTips
    HStack(spacing:0) {
      Timeline(index:index,count:items.count,title:"Recorrer historial",move:{ target in
        if items.indices.contains(target) { session.open(items[target]) }
      },thumbnail:{ items.indices.contains($0) ? items[$0] : nil })
      if tips.count > 1 {
        Menu {
          ForEach(Array(tips.enumerated()),id:\.element.id) { offset,tip in
            Button {
              session.open(tip)
            } label: {
              let name = "\(offset+1) · " + tip.title + " · " + tip.date.formatted()
              if tip.id == session.timelineHead { Label(name,systemImage:"checkmark") }
              else { Text(name) }
            }
          }
        } label: {
          Image(systemName:"arrow.triangle.branch").frame(width:24,height:25)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().padding(.trailing,10)
          .accessibilityLabel("Ramas del historial").help("Abrir el final de una rama")
      }
    }
  }
}
