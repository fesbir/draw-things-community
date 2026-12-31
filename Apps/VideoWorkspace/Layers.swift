import AppKit
import ImageIO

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
  let base = flow.image.map { [Workflow.Layer(url:$0,visible:flow.hasBase,opacity:flow[.base].opacity)] } ?? []
  for layer in base + (flow.layers ?? []) where layer.visible && layer.opacity > 0 {
    guard let image = NSImage(contentsOf: layer.url), image.size.width > 0, image.size.height > 0
    else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: layer.url.path]) }
    guard layer.validGeometry else { throw CocoaError(.fileReadCorruptFile) }
    let extent = layer.displaySize(in:size,source:image.size)
    let w = extent.width, h = extent.height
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
    cg.setAlpha(flow[.paint].opacity)
    paint(flow.strokes ?? [], size:size, mask:false, clips:try flow.loadClips(mask:false), in:cg)
  }
  guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
  return data
}

extension Workflow {
  func clipFiles(mask:Bool? = nil) -> Set<URL> {
    let extra = mask == nil ? (sketch?.lines ?? []) : []
    return Set(((strokes ?? []) + extra).compactMap { line in
      mask == nil || mask == line.mask ? line.clip : nil
    })
  }

  func loadClips(mask:Bool) throws -> [URL:CGImage] {
    var result = [URL:CGImage]()
    for url in clipFiles(mask:mask) {
      try ProjectArchive.check(url)
      result[url] = try rasterMask(url)
    }
    return result
  }
}

// Keep erasing local to the paint plane, independent of the underlying photo.
func paint(_ strokes: [Workflow.Stroke], size: CGSize, mask: Bool, raster: CGImage? = nil, clips:[URL:CGImage] = [:], markErase:Bool = false, in cg: CGContext) {
  cg.saveGState()
  defer { cg.restoreGState() }
  cg.beginTransparencyLayer(auxiliaryInfo: nil)
  if mask, let raster {
    cg.saveGState()
    cg.translateBy(x:0,y:size.height)
    cg.scaleBy(x:1,y:-1)
    let rect = CGRect(origin:.zero,size:size)
    cg.clip(to:rect,mask:raster)
    cg.setFillColor(gray:1,alpha:1)
    cg.fill(rect)
    cg.restoreGState()
  }
  cg.setLineCap(.round)
  cg.setLineJoin(.round)
  for stroke in strokes where stroke.mask == mask {
    guard let first = stroke.points.first else { continue }
    cg.saveGState()
    defer { cg.restoreGState() }
    if let url = stroke.clip {
      // A pending or missing mask must never turn a clipped mark into a full stroke.
      guard let image = clips[url] else { continue }
      cg.interpolationQuality = .none
      cg.translateBy(x:0,y:size.height)
      cg.scaleBy(x:1,y:-1)
      cg.clip(to:CGRect(origin:.zero,size:size),mask:image)
      cg.translateBy(x:0,y:size.height)
      cg.scaleBy(x:1,y:-1)
    }
    let width = stroke.width * size.width
    let start = CGPoint(x: first.x * size.width, y: first.y * size.height)
    cg.setBlendMode(stroke.erase && !markErase ? .clear : .normal)
    let color = mask ? CGColor(gray: stroke.erase && markErase ? 0 : 1, alpha: 1) :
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
  if flow.packedMask == true, let url = flow.maskImage {
    let original = try NativeMask(reading:url)
    var raster = try original.resized(to:flow.imageSize)
    let lines = (flow.strokes ?? []).filter(\.mask)
    if !lines.isEmpty {
      let w = raster.width, h = raster.height
      guard let cg = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
        space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue),
        let data = cg.data else { throw CocoaError(.fileWriteUnknown) }
      cg.setFillColor(gray:0.5,alpha:1)
      cg.fill(CGRect(x:0,y:0,width:w,height:h))
      cg.translateBy(x:0,y:CGFloat(h))
      cg.scaleBy(x:1,y:-1)
      paint(lines,size:CGSize(width:w,height:h),mask:true,clips:try flow.loadClips(mask:true),markErase:true,in:cg)
      cg.flush()
      let edits = data.assumingMemoryBound(to:UInt8.self)
      for i in raster.bytes.indices {
        if edits[i] >= 192 { raster.bytes[i] = 2 }
        else if edits[i] < 64 { raster.bytes[i] = 3 }
      }
    }
    guard raster.hasEditableRegion else { throw MaskError.empty }
    return (raster.width,raster.height,raster.bytes)
  }
  return try rasterPlane(flow,sketch:nil)
}

func canvasSketch(_ flow:Workflow) throws -> (width:Int,height:Int,bytes:[UInt8])? {
  guard let guide = flow.activeSketch else { return nil }
  return try rasterPlane(flow,sketch:guide)
}

private func rasterPlane(_ flow:Workflow,sketch:Workflow.Sketch?) throws -> (width:Int,height:Int,bytes:[UInt8]) {
  guard flow.imageSize.valid else { throw CocoaError(.fileReadCorruptFile) }
  let w = flow.width, h = flow.height
  guard let cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
    bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
    let data = cg.data else { throw CocoaError(.fileWriteUnknown) }
  cg.setFillColor(gray: 0, alpha: 1)
  cg.fill(CGRect(x: 0, y: 0, width: w, height: h))
  cg.translateBy(x: 0, y: CGFloat(h))
  cg.scaleBy(x: 1, y: -1)
  if let sketch {
    var clips = [URL:CGImage]()
    for url in Set(sketch.lines.compactMap(\.clip)) {
      try ProjectArchive.check(url)
      clips[url] = try rasterMask(url)
    }
    let image = try sketch.image.map { try rasterMask($0,darkInk:true) }
    paint(sketch.lines,size:CGSize(width:w,height:h),mask:true,raster:image,clips:clips,in:cg)
  } else {
    paint(flow.strokes ?? [],size:CGSize(width:w,height:h),mask:true,
      raster:try flow.maskImage.map { try rasterMask($0) },clips:try flow.loadClips(mask:true),in:cg)
  }
  cg.flush()
  // LocalImageGenerator uses 3 for protected pixels and 2 for the denoising region.
  let pixels = data.assumingMemoryBound(to: UInt8.self)
  if sketch != nil {
    // ImageConverter.scribbleRGB converts black marks to active RGB values.
    let ink:[UInt8] = (0..<(w*h)).map { pixels[$0] >= 128 ? 0 : 255 }
    guard ink.contains(0) else { throw MaskError.emptySketch }
    return (w,h,ink)
  }
  let bytes: [UInt8] = (0..<(w*h)).map { pixels[$0] >= 128 ? 2 : 3 }
  guard bytes.contains(2) else { throw MaskError.empty }
  return (w,h,bytes)
}

enum MaskError: LocalizedError {
  case empty, emptySketch
  var errorDescription: String? { self == .emptySketch ? "El boceto está vacío. Dibuja un trazo o desactívalo en Capas." : "La máscara está vacía. Pinta una zona o quita la máscara." }
}

// Align both sides of the generation boundary to the same canvas-space lattice.
struct CanvasGrid {
  let cell:CGFloat
  let start:CGPoint

  init(frame:CGRect,pixelWidth:Int) {
    var step = 32 * frame.width / CGFloat(max(1,pixelWidth))
    if !step.isFinite || step <= 0 { step = 24 }
    // Keep the pattern readable at extreme zoom levels and bound drawing cost.
    while step < 12 { step *= 2 }
    while step > 48 { step /= 2 }
    cell = step
    func origin(_ position:CGFloat) -> CGFloat {
      guard position.isFinite else { return 0 }
      let offset = position.truncatingRemainder(dividingBy:2*step)
      return offset > 0 ? offset-2*step : offset
    }
    start = CGPoint(x:origin(frame.minX),y:origin(frame.minY))
  }
}

// Positions are expressed in canvas fractions, independent of window size.
struct CanvasLocation: Codable, Equatable {
  let fit: Int
  let zoom: Double
  let x: Double
  let y: Double
  var valid: Bool {
    (0...2).contains(fit) && (0.1...6).contains(zoom) && abs(x) <= 100 && abs(y) <= 100
  }
  func frame(_ flow: Workflow, viewport: CGSize) -> CGRect {
    let centered = Self.frame(flow,viewport:viewport,fit:fit,zoom:zoom,offset:.zero)
    return centered.offsetBy(dx:centered.width*x,dy:centered.height*y)
  }
  /// Keep the pixel under the initial pinch point stationary as the scale changes.
  func scaled(_ factor:Double,anchor:CGPoint,flow:Workflow,viewport:CGSize) -> Self {
    guard factor.isFinite, factor > 0, anchor.x.isFinite, anchor.y.isFinite,
      viewport.width > 0, viewport.height > 0 else { return self }
    let scale = min(6,max(0.1,zoom*factor))
    guard scale != zoom else { return self }
    let before = frame(flow,viewport:viewport)
    let after = Self.frame(flow,viewport:viewport,fit:fit,zoom:scale,offset:.zero)
    let dx = (anchor.x-0.5)*viewport.width*(1/after.width-1/before.width)
    let dy = (anchor.y-0.5)*viewport.height*(1/after.height-1/before.height)
    return Self(fit:fit,zoom:scale,x:min(100,max(-100,x+dx)),y:min(100,max(-100,y+dy)))
  }

  static func badgeOffset(frame:CGRect,viewport:CGSize) -> CGSize? {
    let visible = frame.intersection(CGRect(origin:.zero,size:viewport))
    guard visible.width >= 124, visible.height >= 24 else { return nil }
    return CGSize(width:visible.minX-frame.minX,height:visible.minY-frame.minY)
  }

  func panned(_ translation: CGSize, in frame: CGRect) -> CGSize {
    guard frame.width > 0, frame.height > 0 else { return .zero }
    return CGSize(width:min(100,max(-100,x+translation.width/frame.width)),
                  height:min(100,max(-100,y+translation.height/frame.height)))
  }
  static func frame(_ flow:Workflow, viewport:CGSize, fit:Int, zoom:Double, offset:CGSize) -> CGRect {
    let rx = max(1,viewport.width-30)/CGFloat(flow.width)
    let ry = max(1,viewport.height-26)/CGFloat(flow.height)
    let scale = (fit == 0 ? min(rx,ry) : fit == 1 ? rx : max(rx,ry)) * zoom
    let width = max(1,CGFloat(flow.width)*scale), height = max(1,CGFloat(flow.height)*scale)
    return CGRect(x:(viewport.width-width)/2+offset.width,y:(viewport.height-height)/2+offset.height,
      width:width,height:height)
  }

  static func crop(_ png:Data, frame:CGRect, viewport:CGSize) throws -> Data {
    let visible = frame.intersection(CGRect(origin:.zero,size:viewport))
    guard !visible.isEmpty, let image = NSBitmapImageRep(data:png)?.cgImage else {
      throw CocoaError(.fileReadUnknown)
    }
    let sx = CGFloat(image.width)/frame.width, sy = CGFloat(image.height)/frame.height
    let rect = CGRect(x:(visible.minX-frame.minX)*sx,y:(visible.minY-frame.minY)*sy,
      width:visible.width*sx,height:visible.height*sy).integral
    guard let crop = image.cropping(to:rect),
      let result = NSBitmapImageRep(cgImage:crop).representation(using:.png,properties:[:])
    else { throw CocoaError(.fileWriteUnknown) }
    return result
  }
}

// Convert white regions to opaque mask pixels. Transparent regions stay protected.
func rasterMask(_ url: URL,darkInk:Bool = false) throws -> CGImage {
  guard let image = NSImage(contentsOf:url),
    let source = image.cgImage(forProposedRect:nil,context:nil,hints:nil),
    let gray = CGContext(data:nil,width:source.width,height:source.height,bitsPerComponent:8,
      bytesPerRow:source.width,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue),
    let data = gray.data else { throw CocoaError(.fileReadCorruptFile) }
  let rect = CGRect(x:0,y:0,width:source.width,height:source.height)
  gray.setFillColor(gray:darkInk ? 1 : 0,alpha:1)
  gray.fill(rect)
  gray.draw(source,in:rect)
  gray.flush()
  let pixels = data.assumingMemoryBound(to:UInt8.self)
  for i in 0..<(source.width*source.height) { pixels[i] = (darkInk ? pixels[i] <= 128 : pixels[i] >= 128) ? 255 : 0 }
  guard let result = gray.makeImage() else { throw CocoaError(.fileReadUnknown) }
  return result
}


// A four-connected region measured against the seed pixel, not each successive neighbor.
struct ColorSelection {
  let rgba: Data
  let hasVisiblePixels: Bool
  let mask: Data
  let width: Int
  let height: Int
  let count: Int

  enum Operation:String,CaseIterable {
    case replace = "Nueva", add = "Añadir", subtract = "Restar", intersect = "Intersecar"
  }

  init(png:Data,point:CGPoint,tolerance:Int,contiguous:Bool = true,
       operation:Operation = .replace,base:Data? = nil,invert:Bool = false) throws {
    guard let image = NSBitmapImageRep(data:png)?.cgImage, (1...4096).contains(image.width),
      (1...4096).contains(image.height), (0...1).contains(point.x), (0...1).contains(point.y),
      (0...255).contains(tolerance) else { throw CocoaError(.fileReadCorruptFile) }
    let w = image.width, h = image.height
    guard base == nil || base?.count == w*h else { throw CocoaError(.fileReadCorruptFile) }
    guard let context = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,
      bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue |
        CGBitmapInfo.byteOrder32Big.rawValue), let storage = context.data else { throw CocoaError(.fileReadUnknown) }
    context.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
    context.flush()
    let pixels = storage.assumingMemoryBound(to:UInt8.self)
    let start = min(h-1,Int(point.y*CGFloat(h)))*w + min(w-1,Int(point.x*CGFloat(w)))
    let reference = (0..<4).map { Int(pixels[4*start+$0]) }
    var marks = [UInt8](repeating:0,count:w*h)
    var stack: [Int32] = [Int32(start)]
    marks[start] = 255
    var visible = false
    var selected = 0
    func visit(_ index: Int) {
      guard marks[index] == 0 else { return }
      // Never cross a fully transparent boundary, even at high color tolerance.
      if (pixels[index*4+3] == 0) != (reference[3] == 0) {
        marks[index] = 1
        return
      }
      for channel in 0..<4 where abs(Int(pixels[index*4+channel])-reference[channel]) > tolerance {
        marks[index] = 1
        return
      }
      marks[index] = 255
      if contiguous { stack.append(Int32(index)) }
    }
    if contiguous {
      var visited = 0
      while let element = stack.popLast() {
        if visited % 8192 == 0 { try Task.checkCancellation() }
        visited += 1
        let i = Int(element)
        if i >= w { visit(i-w) }
        if i+w < w*h { visit(i+w) }
        if i % w > 0 { visit(i-1) }
        if i % w < w-1 { visit(i+1) }
      }
    } else {
      for i in marks.indices {
        if i % 8192 == 0 { try Task.checkCancellation() }
        visit(i)
      }
    }
    // Combine the new hit with the mask before this click. A tolerance change
    // must never accumulate pixels from earlier previews of the same click.
    let previous = base ?? Data()
    try previous.withUnsafeBytes { (bytes:UnsafeRawBufferPointer) in
      for i in marks.indices {
        if i % 8192 == 0 { try Task.checkCancellation() }
        var included = marks[i] == 255
        if !bytes.isEmpty {
          switch operation {
          case .replace: break
          case .add: included = included || bytes[i] == 255
          case .subtract: included = !included && bytes[i] == 255
          case .intersect: included = included && bytes[i] == 255
          }
        }
        if included != invert {
          marks[i] = 255
          selected += 1
          if pixels[i*4+3] > 0 { visible = true }
        } else {
          marks[i] = 0
          pixels[i*4] = 0
          pixels[i*4+1] = 0
          pixels[i*4+2] = 0
          pixels[i*4+3] = 0
        }
      }
    }
    hasVisiblePixels = visible
    count = selected
    width = w
    height = h
    mask = Data(marks)
    rgba = Data(bytes:pixels,count:w*h*4)
  }

  func image(asMask: Bool) throws -> CGImage {
    let channels = asMask ? 1 : 4
    let color = asMask ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB()
    let flags = asMask ? CGImageAlphaInfo.none.rawValue :
      CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    guard let source = CGDataProvider(data:(asMask ? mask : rgba) as CFData),
      let image = CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:channels*8,
        bytesPerRow:width*channels,space:color,bitmapInfo:CGBitmapInfo(rawValue:flags),
        provider:source,decode:nil,shouldInterpolate:false,intent:.defaultIntent)
    else { throw CocoaError(.fileWriteUnknown) }
    return image
  }

  func png(asMask: Bool) throws -> Data {
    guard let result = NSBitmapImageRep(cgImage:try image(asMask:asMask)).representation(using:.png,properties:[:])
    else { throw CocoaError(.fileWriteUnknown) }
    return result
  }
}


// TensorData stores signed origins and pixel extents. Keep the source PNG whole,
// including the part outside the generation area, so moving a layer reveals it.
struct TensorPlacement {
  let origin:CGPoint
  let pixels:CGSize
  let scale:Int32

  func rect(canvas:ImageSize,offset:CGPoint,zoom:Int32) throws -> CGRect? {
    guard pixels != .zero else { return nil }
    guard canvas.valid, pixels.width > 0, pixels.height > 0, zoom > 0, scale >= 0 else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let factor = CGFloat(zoom)/120
    let ratio = CGFloat(zoom)/CGFloat(scale == 0 ? 120 : scale)
    let rect = CGRect(x:(origin.x-offset.x)*factor/CGFloat(canvas.width),
      y:(origin.y-offset.y)*factor/CGFloat(canvas.height),
      width:pixels.width*ratio/CGFloat(canvas.width),height:pixels.height*ratio/CGFloat(canvas.height))
    guard rect.width <= 1000, rect.height <= 1000,
      abs(rect.midX-0.5) <= 1000, abs(rect.midY-0.5) <= 1000 else { throw CocoaError(.fileReadCorruptFile) }
    return rect
  }

  // The import worker runs without a window server. Decoding through NSImage
  // can initialize AppKit and abort before the file is read.
  private static func decode(_ url:URL) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
      let image = CGImageSourceCreateImageAtIndex(source,0,nil) else { throw CocoaError(.fileReadCorruptFile) }
    return image
  }

  private static func png(_ context:CGContext) throws -> Data {
    let data = NSMutableData()
    guard let image = context.makeImage(),
      let target = CGImageDestinationCreateWithData(data,"public.png" as CFString,1,nil) else {
      throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(target,image,nil)
    guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
    return data as Data
  }

  static func render(_ w:Workflow) throws -> Data {
    guard w.imageSize.valid, let cg = CGContext(data:nil,width:w.width,height:w.height,bitsPerComponent:8,
      bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.fileWriteUnknown) }
    let area = CGSize(width:w.width,height:w.height)
    cg.interpolationQuality = .high
    let base = w.image.map { [Workflow.Layer(url:$0)] } ?? []
    for layer in base + (w.layers ?? []) {
      guard layer.validGeometry else { throw CocoaError(.fileReadCorruptFile) }
      let image = try decode(layer.url)
      let extent = layer.displaySize(in:area,source:CGSize(width:image.width,height:image.height))
      cg.draw(image,in:CGRect(x:(0.5+(layer.x ?? 0))*area.width-extent.width/2,
        y:(0.5-(layer.y ?? 0))*area.height-extent.height/2,width:extent.width,height:extent.height))
    }
    return try png(cg)
  }

  static func mask(_ planes:[(URL,CGRect)],canvas:ImageSize,depth:Bool = false,sketch:Bool = false) throws -> Data {
    let w = canvas.width, h = canvas.height
    guard canvas.valid, let context = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
      space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else {
      throw CocoaError(.fileWriteUnknown)
    }
    context.interpolationQuality = .none
    context.setShouldAntialias(false)
    context.setFillColor(gray:sketch ? 1 : 0,alpha:1)
    context.fill(CGRect(x:0,y:0,width:w,height:h))
    context.setBlendMode(sketch ? .darken : depth ? .normal : .lighten)
    for (url,rect) in planes {
      let target = CGRect(x:rect.minX*CGFloat(w),y:(1-rect.maxY)*CGFloat(h),
        width:rect.width*CGFloat(w),height:rect.height*CGFloat(h))
      context.draw(try decode(url),in:target)
    }
    return try png(context)
  }
}

// Preserve the low three region bits and five upper alpha bits. Never draw
// these PNG samples through a color-managed context or interpolate their codes.
struct NativeMask {
  let width:Int
  let height:Int
  var bytes:[UInt8]

  init(width:Int,height:Int,bytes:[UInt8]) throws {
    guard (1...8192).contains(width), (1...8192).contains(height), bytes.count == width*height,
      bytes.allSatisfy({ ($0 & 7) <= 4 }) else { throw CocoaError(.fileReadCorruptFile) }
    self.width = width
    self.height = height
    self.bytes = bytes
  }

  init(reading url:URL,binary:Bool = false) throws {
    try ProjectArchive.check(url)
    guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
      let image = CGImageSourceCreateImageAtIndex(source,0,nil),
      (1...8192).contains(image.width), (1...8192).contains(image.height),
      image.bitsPerPixel == 8, image.bitsPerComponent == 8, image.colorSpace?.model == .monochrome,
      let data = image.dataProvider?.data, let ptr = CFDataGetBytePtr(data),
      CFDataGetLength(data) >= image.bytesPerRow*image.height else { throw CocoaError(.fileReadCorruptFile) }
    var values = [UInt8]()
    values.reserveCapacity(image.width*image.height)
    for y in 0..<image.height {
      values.append(contentsOf:UnsafeBufferPointer(start:ptr+y*image.bytesPerRow,count:image.width))
    }
    try self.init(width:image.width,height:image.height,bytes:binary ? values.map { $0 >= 128 ? 2 : 3 } : values)
  }

  private var overwriteZero:Bool {
    var flags = 0
    for v in bytes { flags |= 1 << ((v & 7) == 4 ? 2 : Int(v & 7)) }
    return flags & 4 == 0 || flags == 15
  }

  var hasEditableRegion:Bool { bytes.contains { $0 & 7 != 3 } }

  func image(preview:Bool) throws -> CGImage {
    let zero = preview && overwriteZero
    let samples:[UInt8] = preview ? bytes.map { value in
      let kind = value & 7
      return kind == 3 || (kind == 0 && !zero) ? 0 : 255 - (value & 248)
    } : bytes
    guard let provider = CGDataProvider(data:Data(samples) as CFData),
      let image = CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:8,bytesPerRow:width,
        space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.none.rawValue),
        provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent)
    else { throw CocoaError(.fileWriteUnknown) }
    return image
  }

  func write(to folder:URL) throws -> URL {
    let url = folder.appendingPathComponent(UUID().uuidString + ".png")
    guard let target = CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(target,try image(preview:false),nil)
    guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
    return url
  }

  func resized(to canvas:ImageSize) throws -> NativeMask {
    guard canvas.valid else { throw CocoaError(.fileReadCorruptFile) }
    if width == canvas.width && height == canvas.height { return self }
    var output = try NativeMask.blank(canvas)
    output.place(self,in:CGRect(x:0,y:0,width:1,height:1))
    return output
  }

  static func blank(_ canvas:ImageSize) throws -> NativeMask {
    guard canvas.valid else { throw CocoaError(.fileReadCorruptFile) }
    return try NativeMask(width:canvas.width,height:canvas.height,
      bytes:Array(repeating:3,count:canvas.width*canvas.height))
  }

  mutating func place(_ input:NativeMask,in rect:CGRect) {
    let target = CGRect(x:rect.minX*CGFloat(width),y:rect.minY*CGFloat(height),
      width:rect.width*CGFloat(width),height:rect.height*CGFloat(height))
    guard target.width > 0, target.height > 0 else { return }
    let x0 = max(0,Int(ceil(target.minX-0.5))), x1 = min(width,Int(ceil(target.maxX-0.5)))
    let y0 = max(0,Int(ceil(target.minY-0.5))), y1 = min(height,Int(ceil(target.maxY-0.5)))
    guard x1 > x0, y1 > y0 else { return }
    let columns = (x0..<x1).map { x in
      min(input.width-1,max(0,Int((CGFloat(x)+0.5-target.minX)*CGFloat(input.width)/target.width)))
    }
    for y in y0..<y1 {
      let row = min(input.height-1,max(0,Int((CGFloat(y)+0.5-target.minY)*CGFloat(input.height)/target.height)))
      for x in x0..<x1 {
        let value = input.bytes[row*input.width+columns[x-x0]]
        if value & 7 != 3 || bytes[y*width+x] & 7 == 3 { bytes[y*width+x] = value }
      }
    }
  }
}
