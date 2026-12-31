import AppKit

// Render only when exporting or preparing inference. The original files stay untouched.
func composite(_ flow: Workflow) throws -> Data {
  guard let base = flow.image, let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
    pixelsWide: flow.width, pixelsHigh: flow.height, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
    let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileReadUnknown) }
  NSGraphicsContext.saveGraphicsState()
  defer { NSGraphicsContext.restoreGraphicsState() }
  NSGraphicsContext.current = context
  context.imageInterpolation = .high
  let size = bitmap.size
  for layer in [Workflow.Layer(url: base)] + (flow.layers ?? []) where layer.visible {
    guard let image = NSImage(contentsOf: layer.url), image.size.width > 0, image.size.height > 0
    else { throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: layer.url.path]) }
    let scale = min(size.width / image.size.width, size.height / image.size.height)
    let w = scale * image.size.width, h = scale * image.size.height
    image.draw(in: NSRect(x: (size.width-w)/2, y: (size.height-h)/2, width: w, height: h),
      from: .zero, operation: .sourceOver, fraction: layer.opacity)
  }
  guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
  return data
}
