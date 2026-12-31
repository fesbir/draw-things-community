import CoreGraphics
import Foundation

struct PoseGuide: Codable, Equatable {
  // OpenPose COCO order. Coordinates are normalized from the top left.
  var people:[[CGPoint]]
  var enabled = true
  static let links = [(1,2),(1,5),(2,3),(3,4),(5,6),(6,7),(1,8),(8,9),(9,10),
                      (1,11),(11,12),(12,13),(1,0),(0,14),(14,16),(0,15),(15,17)]
  static let colors:[Int] = [0xff0000,0xff5500,0xffaa00,0xffff00,0xaaff00,0x55ff00,
    0x00ff00,0x00ff55,0x00ffaa,0x00ffff,0x00aaff,0x0055ff,0x0000ff,0x5500ff,
    0xaa00ff,0xff00ff,0xff00aa,0xff0055]
  static func figure(_ size:ImageSize,center:Double = 0.5) -> [CGPoint] {
    let points:[(Double,Double)] = [(0,13),(0,24),(-11,24),(-15,39),(-17,54),
      (11,24),(15,39),(17,54),(-8,53),(-9,73),(-10,94),(8,53),(9,73),(10,94),
      (-2.5,11),(2.5,11),(-5,13),(5,13)]
    let width = min(0.024,0.01/size.aspect)
    return points.map { CGPoint(x:center+$0.0*width,y:0.5+($0.1-50)*width*size.aspect) }
  }
  var valid:Bool {
    (1...8).contains(people.count) && people.allSatisfy {
      $0.count == 18 && $0.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) }
    }
  }
  mutating func move(_ person:Int,joint:Int?,by delta:CGSize) {
    let indices = joint.map { [$0] } ?? Array(people[person].indices)
    var dx = delta.width, dy = delta.height
    for i in indices {
      let p = people[person][i]
      dx = min(1-p.x,max(-p.x,dx))
      dy = min(1-p.y,max(-p.y,dy))
    }
    for i in indices {
      people[person][i].x += dx
      people[person][i].y += dy
    }
  }
  func draw(_ cg:CGContext,size:CGSize,selected:Int? = nil) {
    guard valid else { return }
    cg.setFillColor(gray:0,alpha:1)
    cg.fill(CGRect(origin:.zero,size:size))
    let radius = max(0.35,min(size.width,size.height)/125)
    let space = CGColorSpace(name:CGColorSpace.sRGB)!
    func color(_ index:Int,_ alpha:CGFloat) -> CGColor {
      let c = Self.colors[index]
      return CGColor(colorSpace:space,components:[CGFloat(c>>16)/255,CGFloat((c>>8)&255)/255,CGFloat(c&255)/255,alpha])!
    }
    for (id,person) in people.enumerated() {
      let joints = person.map { CGPoint(x:$0.x*size.width,y:$0.y*size.height) }
      for (i,(a,b)) in Self.links.enumerated() {
        let x = joints[b].x-joints[a].x, y = joints[b].y-joints[a].y
        cg.saveGState()
        cg.translateBy(x:joints[a].x,y:joints[a].y)
        cg.rotate(by:atan2(y,x))
        cg.setFillColor(color(i,0.6))
        cg.fillEllipse(in:CGRect(x:0,y:-radius,width:hypot(x,y),height:2*radius))
        cg.restoreGState()
      }
      for (i,p) in joints.enumerated() {
        let r = selected == nil ? radius : max(radius,3)
        let box = CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r)
        cg.setFillColor(color(i,1))
        cg.fillEllipse(in:box)
        if selected == id {
          cg.setStrokeColor(gray:1,alpha:0.85)
          cg.setLineWidth(1)
          cg.strokeEllipse(in:box)
        }
      }
    }
  }
  func raster(_ size:ImageSize) throws -> Data {
    let w = size.width, h = size.height
    guard valid, size.valid, let space = CGColorSpace(name:CGColorSpace.sRGB),
      let cg = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,space:space,
        bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue), let bytes = cg.data else {
      throw CocoaError(.fileReadCorruptFile)
    }
    cg.translateBy(x:0,y:CGFloat(h))
    cg.scaleBy(x:1,y:-1)
    draw(cg,size:CGSize(width:w,height:h))
    return Data(bytes:bytes,count:4*w*h)
  }
}
