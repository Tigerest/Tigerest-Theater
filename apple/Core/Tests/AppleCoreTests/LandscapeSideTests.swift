import XCTest
@testable import AppleCore

final class LandscapeSideTests: XCTestCase {
    /// Holds the phone one way for a second; what the last sample says.
    private func hold(_ side: inout LandscapeSide, x: Double, y: Double, from start: Double) -> LandscapeSide.Side? {
        var result: LandscapeSide.Side?
        for step in 0...10 { result = side.sample(x: x, y: y, time: start + Double(step) / 10) }
        return result
    }
    func testEachSideIsRecognised() {
        var side = LandscapeSide()
        XCTAssertEqual(hold(&side, x: -0.95, y: 0.1, from: 0), .right)
        XCTAssertEqual(hold(&side, x: 0.95, y: -0.1, from: 2), .left)
        XCTAssertEqual(hold(&side, x: -0.7, y: 0.1, from: 4), .right, "leaning back")
    }
    func testUprightAndFlatKeepThePicture() {
        var side = LandscapeSide()
        XCTAssertNil(hold(&side, x: 0.05, y: -0.98, from: 0), "held upright")
        XCTAssertNil(hold(&side, x: -0.2, y: -0.1, from: 2), "flat on a table")
        XCTAssertNil(hold(&side, x: 0.6, y: -0.75, from: 4), "more upright than sideways")
    }
    func testAShortTiltDoesNotTurnThePicture() {
        var side = LandscapeSide()
        XCTAssertEqual(hold(&side, x: -0.95, y: 0, from: 0), .right)
        XCTAssertNil(side.sample(x: 0.9, y: 0, time: 1.1))
        XCTAssertNil(side.sample(x: 0.9, y: 0, time: 1.3))
        XCTAssertNil(side.sample(x: -0.9, y: 0, time: 1.35))
        XCTAssertEqual(side.sample(x: -0.9, y: 0, time: 1.7), .right)
    }
}
