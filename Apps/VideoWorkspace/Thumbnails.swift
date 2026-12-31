import SwiftUI
import AVFoundation
import ImageIO

private actor ThumbnailRenderer {
  static let shared = ThumbnailRenderer()
  private let cache = NSCache<NSUUID, NSImage>()

  func image(_ version: Revision) async -> NSImage? {
    if let cached = cache.object(forKey:version.id as NSUUID) { return cached }
    guard !Task.isCancelled else { return nil }
    let image: NSImage?
    if let output = version.output {
      let frame: CGImage?
      if output.pathExtension == "mp4" {
        let generator = AVAssetImageGenerator(asset:AVURLAsset(url:output))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width:180,height:180)
        frame = try? await generator.image(at:.zero).image
      } else if let source = CGImageSourceCreateWithURL(output as CFURL,nil) {
        frame = CGImageSourceCreateThumbnailAtIndex(source,0,[
          kCGImageSourceCreateThumbnailFromImageAlways:true,
          kCGImageSourceCreateThumbnailWithTransform:true,
          kCGImageSourceThumbnailMaxPixelSize:180] as CFDictionary)
      } else { frame = nil }
      image = frame.map { NSImage(cgImage:$0,size:.zero) }
    } else if version.flow.hasReference {
      var preview = version.flow
      let ratio = 180.0 / Double(max(preview.width,preview.height))
      preview.width = max(1,Int(Double(preview.width)*ratio))
      preview.height = max(1,Int(Double(preview.height)*ratio))
      image = autoreleasepool { (try? composite(preview)).flatMap(NSImage.init(data:)) }
    } else { image = nil }
    if let image {
      cache.countLimit = 128
      cache.setObject(image,forKey:version.id as NSUUID)
    }
    return image
  }
}

struct RevisionThumbnail: View {
  let entry: Revision
  @ViewState private var thumbnail: NSImage?
  var body: some View {
    ZStack {
      Color.black.opacity(0.05)
      if let thumbnail {
        Image(nsImage:thumbnail).resizable().scaledToFit()
      } else {
        Image(systemName:entry.flow.hasReference || entry.output != nil ? "photo" : "square.dashed")
          .foregroundStyle(.secondary)
      }
    }.clipShape(RoundedRectangle(cornerRadius:5))
      .task(id:entry.id) {
        thumbnail = nil
        let result = await ThumbnailRenderer.shared.image(entry)
        if !Task.isCancelled { thumbnail = result }
      }
  }
}

extension Workspace {
  func revisionRow(_ row: HistoryRow) -> some View {
    let entry = row.revision
    let selected = session.currentRevision == entry.id
    return Button {
      session.open(entry)
    } label: {
      HStack(spacing:5) {
        if row.fork { Image(systemName:"arrow.turn.down.right").font(.caption2) }
        RevisionThumbnail(entry:entry).frame(width:34,height:36)
        VStack(alignment:.leading,spacing:2) {
          Text(entry.title).font(.system(size:11,weight:.medium)).lineLimit(1)
          Text(entry.date.formatted(date:.omitted,time:.standard)).font(.caption2).foregroundStyle(.secondary)
        }
        Spacer(minLength:0)
        if selected { Image(systemName:"checkmark").foregroundStyle(coral).font(.caption) }
      }.padding(4).background(.white,in:RoundedRectangle(cornerRadius:6))
        .overlay(RoundedRectangle(cornerRadius:6).stroke(selected ? coral : .clear))
        .padding(.leading,CGFloat(min(row.depth,4))*6)
    }.buttonStyle(.plain).help(entry.date.formatted() + " · " + entry.flow.checkpoint.name)
      .contextMenu {
        Button("Abrir versión") { session.open(entry) }
        Button("Crear proyecto desde esta versión") {
          var copy = entry.flow
          copy.id = UUID()
          copy.name += " · copia"
          switchProject(copy)
          if flow.id == copy.id { session.save() }
        }
        if let url = entry.output {
          Button("Mostrar resultado en Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
      }
  }
}

struct HistorySlider: View {
  @ObservedObject var session: Session
  @ViewState private var preview: Revision?

  var body: some View {
    let items = Array(session.history.entries.reversed())
    let index = items.firstIndex { $0.id == (preview?.id ?? session.currentRevision) } ?? max(0,items.count-1)
    HStack(spacing:8) {
      Image(systemName:"clock.arrow.circlepath").font(.caption)
      Slider(value:Binding(get:{ Double(index) },set:{ raw in
        let next = Int(raw.rounded())
        if items.indices.contains(next) { preview = items[next] }
      }),in:0...Double(max(1,items.count-1)),onEditingChanged:{ changing in
        if !changing, let target = preview {
          preview = nil
          session.open(target)
        }
      }).accessibilityLabel("Recorrer historial")
        .accessibilityAdjustableAction { direction in
          let target = index + (direction == .increment ? 1 : -1)
          if items.indices.contains(target) { session.open(items[target]) }
        }
      Text("\(index+1)/\(items.count)").font(.caption).monospacedDigit()
    }.overlay(alignment:.bottom) {
      if let preview {
        VStack {
          RevisionThumbnail(entry:preview).frame(width:110,height:95)
          Text(preview.title).font(.caption)
        }.padding(8).background(.regularMaterial,in:RoundedRectangle(cornerRadius:12))
          .shadow(radius:5).offset(y:-32).allowsHitTesting(false)
      }
    }
  }
}
