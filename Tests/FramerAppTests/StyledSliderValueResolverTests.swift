import XCTest
import FramerCore
@testable import Framer

final class StyledSliderValueResolverTests: XCTestCase {
    func test_constrain_roundsTypedInputToNearestStepWithinRange() {
        XCTAssertEqual(
            StyledSliderValueResolver.constrain(83, range: 60...100, step: 5),
            85
        )
    }

    func test_constrain_clampsTypedInputBelowRangeMinimum() {
        XCTAssertEqual(
            StyledSliderValueResolver.constrain(58, range: 60...100, step: 5),
            60
        )
    }

    func test_constrain_clampsTypedInputAboveRangeMaximumAfterStepping() {
        XCTAssertEqual(
            StyledSliderValueResolver.constrain(99, range: 0...90, step: 15),
            90
        )
    }

    // MARK: - Free-form typed numbers

    func test_typedNumbersThatOverflowIntAreLimitedInsteadOfCrashing() {
        let range = TypedNumberLimits.thickness
        XCTAssertEqual(TypedNumberLimits.int(Double(1e20), in: range), range.upperBound)
        XCTAssertEqual(TypedNumberLimits.int(Double(-1e20), in: range), 0)
        XCTAssertEqual(TypedNumberLimits.int(Double.infinity, in: range), range.upperBound)
        XCTAssertEqual(TypedNumberLimits.int(Double.nan, in: range), 0)
        XCTAssertEqual(TypedNumberLimits.int(Int.max, in: TypedNumberLimits.dimension), 30_000)
        XCTAssertEqual(TypedNumberLimits.int(0, in: TypedNumberLimits.dimension), 1)
    }

    func test_typedThicknessMayExceedTheSliderRange() {
        XCTAssertEqual(TypedNumberLimits.int(750.0, in: TypedNumberLimits.thickness), 750)
    }

    func test_hugeTypedJPEGQualityIsLimited() {
        var config = ProcessingConfig.default
        InspectorOutputControlState.setJPEGQuality(1e30, on: &config)
        XCTAssertEqual(config.outputFormat, .jpeg(quality: 100))
    }
}
