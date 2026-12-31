import AppKit

// Render only when exporting or preparing inference. The original files stay untouched.
func composite(_ flow: Workflow) throws -> Data {
  guard flow.hasReference, let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
    pixelsWide: flow.width, pixelsHigh: flow.height, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
    let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileReadUnknown) }
  NSGraphicsContext.saveGraphicsState()
  defer { NSGraphicsContext.restoreGraphicsState() }
  NSGraphicsContext.current = context
  context.imageInterpolation = .high
  let size = bitmap.size
  let base = flow.image.map { [Workflow.Layer(url: $0)] } ?? []
  for layer in base + (flow.layers ?? []) where layer.visible {
    guard let image = NSImage(contentsOf: layer.url), image.size.width > 0, image.size.height > 0
    else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: layer.url.path]) }
    let scale = min(size.width / image.size.width, size.height / image.size.height)
    let w = scale * image.size.width, h = scale * image.size.height
    let cg = context.cgContext
    cg.saveGState()
    cg.translateBy(x:(0.5 + (layer.x ?? 0))*size.width,y:(0.5 - (layer.y ?? 0))*size.height)
    cg.rotate(by:-(layer.angle ?? 0) * .pi / 180)
    cg.scaleBy(x:layer.scale ?? 1,y:layer.scale ?? 1)
    image.draw(in: NSRect(x: -w/2, y: -h/2, width: w, height: h),
      from: .zero, operation: .sourceOver, fraction: layer.opacity)
    cg.restoreGState()
  }
  if flow.hasPaint {
    let cg = context.cgContext
    cg.translateBy(x: 0, y: size.height)
    cg.scaleBy(x: 1, y: -1)
    paint(flow.strokes ?? [], size: size, mask: false, in: cg)
  }
  guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
  return data
}

// Keep erasing local to the paint plane, independent of the underlying photo.
func paint(_ strokes: [Workflow.Stroke], size: CGSize, mask: Bool, in cg: CGContext) {
  cg.saveGState()
  defer { cg.restoreGState() }
  cg.beginTransparencyLayer(auxiliaryInfo: nil)
  cg.setLineCap(.round)
  cg.setLineJoin(.round)
  for stroke in strokes where stroke.mask == mask {
    guard let first = stroke.points.first else { continue }
    let width = stroke.width * size.width
    let start = CGPoint(x: first.x * size.width, y: first.y * size.height)
    cg.setBlendMode(stroke.erase ? .clear : .normal)
    let color = mask ? CGColor(gray: 1, alpha: 1) :
      CGColor(red: stroke.red, green: stroke.green, blue: stroke.blue, alpha: 1)
    cg.setStrokeColor(color)
    cg.setFillColor(color)
    cg.setLineWidth(width)
    cg.fillEllipse(in: CGRect(x:start.x-width/2, y:start.y-width/2, width:width, height:width))
    cg.beginPath()
    cg.move(to:start)
    for point in stroke.points.dropFirst() {
      cg.addLine(to: CGPoint(x: point.x * size.width, y: point.y * size.height))
    }
    cg.strokePath()
  }
  cg.endTransparencyLayer()
}

func canvasMask(_ flow: Workflow) throws -> (width: Int, height: Int, bytes: [UInt8])? {
  guard flow.masked else { return nil }
  let w = flow.width, h = flow.height
  guard let cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
    bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
    let data = cg.data else { throw CocoaError(.fileWriteUnknown) }
  cg.setFillColor(gray: 0, alpha: 1)
  cg.fill(CGRect(x: 0, y: 0, width: w, height: h))
  cg.translateBy(x: 0, y: CGFloat(h))
  cg.scaleBy(x: 1, y: -1)
  paint(flow.strokes ?? [], size: CGSize(width:w,height:h), mask:true, in:cg)
  cg.flush()
  // LocalImageGenerator uses 3 for protected pixels and 2 for the denoising region.
  let pixels = data.assumingMemoryBound(to: UInt8.self)
  let bytes: [UInt8] = (0..<(w*h)).map { pixels[$0] >= 128 ? 2 : 3 }
  guard bytes.contains(2) else { throw MaskError.empty }
  return (w,h,bytes)
}

enum MaskError: LocalizedError {
  case empty
  var errorDescription: String? { "La máscara está vacía. Pinta una zona o quita la máscara." }
}
