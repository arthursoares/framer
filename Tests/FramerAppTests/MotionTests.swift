import XCTest
import SwiftUI
@testable import Framer

final class MotionTests: XCTestCase {
    func test_resolveReturnsNilWhenReduceMotionIsOn() {
        XCTAssertNil(Motion.resolve(.easeInOut(duration: 0.25), reduceMotion: true))
        XCTAssertNil(Motion.resolve(.default, reduceMotion: true))
    }

    func test_resolvePassesAnimationThroughWhenReduceMotionIsOff() {
        let animation = Animation.easeOut(duration: 0.15)
        XCTAssertEqual(Motion.resolve(animation, reduceMotion: false), animation)
    }

    func test_resolveKeepsNilAnimationNil() {
        XCTAssertNil(Motion.resolve(nil, reduceMotion: false))
        XCTAssertNil(Motion.resolve(nil, reduceMotion: true))
    }
}
