#if canImport(Metal)
import Metal
import NNC
import XCTest

@testable import LocalImageGenerator

final class GuideResizeTests: XCTestCase {
  func testNonUniformPasses() throws {
    guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal unavailable") }
    let graph = DynamicGraph()
    for channels in [1, 3] {
      let src = graph.variable(.GPU(0), .NHWC(1, 96, 128, channels), of: Float.self)
      src.full(0.5)
      for (width, height) in [(64, 32), (192, 128), (128, 96)] {
        let result = LocalImageGenerator.resizeGuide(src, width: width, height: height)
        XCTAssertEqual(result.shape[1], height)
        XCTAssertEqual(result.shape[2], width)
        XCTAssertEqual(result.shape[3], channels)
        XCTAssertEqual(result.rawValue.toCPU()[0, 0, 0, 0], 0.5, accuracy: 0.00001)
      }
    }
  }
}
#endif
