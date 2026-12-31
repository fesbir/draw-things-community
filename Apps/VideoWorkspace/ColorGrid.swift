import Foundation
import CoreGraphics
import ImageIO

// One RGB sample per 64 × 64 output pixels, ordered from the top left.
struct ColorGrid:Codable,Equatable {
  let columns:Int
  let rows:Int
  var rgb:Data
  var enabled = true

  init(canvas:ImageSize) {
    columns = min(64,max(2,canvas.width/64))
    rows = min(64,max(2,canvas.height/64))
    rgb = Data(repeating:255,count:columns*rows*3)
  }

  var valid:Bool {
    (2...64).contains(columns) && (2...64).contains(rows) && rgb.count == columns*rows*3
  }

  func resized(to canvas:ImageSize) -> Self {
    var next = Self(canvas:canvas)
    next.enabled = enabled
    guard valid else { next.enabled = false; return next }
    if columns == next.columns && rows == next.rows { return self }
    for y in 0..<next.rows {
      let sourceY = (2*y+1)*rows/(2*next.rows)
      for x in 0..<next.columns {
        let sourceX = (2*x+1)*columns/(2*next.columns)
        let source = (sourceY*columns+sourceX)*3
        let dest = (y*next.columns+x)*3
        for c in 0..<3 { next.rgb[dest+c] = rgb[source+c] }
      }
    }
    return next
  }

  func cell(at point:CGPoint,in size:CGSize) -> Int? {
    guard valid, size.width > 0, size.height > 0, point.x >= 0, point.x < size.width,
      point.y >= 0, point.y < size.height else { return nil }
    let x = min(columns-1,Int(point.x/size.width*CGFloat(columns)))
    let y = min(rows-1,Int(point.y/size.height*CGFloat(rows)))
    return y*columns+x
  }

  mutating func stroke(from a:Int,to b:Int,color:[UInt8]) {
    guard valid, color.count == 3, (0..<columns*rows).contains(a), (0..<columns*rows).contains(b) else { return }
    let dx = b%columns-a%columns, dy = b/columns-a/columns
    let steps = max(1,abs(dx),abs(dy))
    for i in 0...steps {
      let x = a%columns + Int((Double(dx*i)/Double(steps)).rounded())
      let y = a/columns + Int((Double(dy*i)/Double(steps)).rounded())
      let index = (y*columns+x)*3
      for c in 0..<3 { rgb[index+c] = color[c] }
    }
  }

  static func sample(_ planes:[(URL,CGRect)],canvas:ImageSize) throws -> Self {
    let images = try planes.map { url,rect -> (CGImage,CGRect) in
      guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
        let image = CGImageSourceCreateImageAtIndex(source,0,nil) else { throw CocoaError(.fileReadCorruptFile) }
      return (image,rect)
    }
    return try sample(images,canvas:canvas)
  }

  static func sample(_ planes:[(CGImage,CGRect)],canvas:ImageSize) throws -> Self {
    guard canvas.valid, !planes.isEmpty,
      let space = CGColorSpace(name:CGColorSpace.sRGB),
      let context = CGContext(data:nil,width:canvas.width,height:canvas.height,bitsPerComponent:8,
        bytesPerRow:canvas.width*4,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue |
          CGBitmapInfo.byteOrder32Big.rawValue), let raw = context.data else { throw CocoaError(.fileReadCorruptFile) }
    let w = CGFloat(canvas.width), h = CGFloat(canvas.height)
    context.setFillColor(red:1,green:1,blue:1,alpha:1)
    context.fill(CGRect(x:0,y:0,width:w,height:h))
    for (image,rect) in planes {
      let destination = CGRect(x:rect.minX*w,y:(1-rect.maxY)*h,width:rect.width*w,height:rect.height*h)
      context.interpolationQuality = CGFloat(image.width) <= destination.width/64 &&
        CGFloat(image.height) <= destination.height/64 ? .none : .high
      context.draw(image,in:destination)
    }
    context.flush()
    let pixels = raw.assumingMemoryBound(to:UInt8.self)
    var grid = Self(canvas:canvas)
    for row in 0..<grid.rows {
      for col in 0..<grid.columns {
        var r = 0, g = 0, b = 0
        for y in row*64..<(row+1)*64 {
          var pos = (y*canvas.width + col*64)*4
          for _ in 0..<64 {
            r += Int(pixels[pos]); g += Int(pixels[pos+1]); b += Int(pixels[pos+2])
            pos += 4
          }
        }
        let index = (row*grid.columns+col)*3
        grid.rgb[index] = UInt8((r+2048)/4096)
        grid.rgb[index+1] = UInt8((g+2048)/4096)
        grid.rgb[index+2] = UInt8((b+2048)/4096)
      }
    }
    return grid
  }
}
