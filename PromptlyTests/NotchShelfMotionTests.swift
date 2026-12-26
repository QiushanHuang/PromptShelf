import XCTest
@testable import Promptly

final class NotchShelfMotionTests: XCTestCase {
    private let screen = CGRect(x: -1_352, y: 64, width: 1_352, height: 878)
    private var scaled: NotchShelfGeometry {
        NotchShelfGeometry(
            screenFrame: screen,
            safeTop: 28.5,
            left: CGRect(x: -1_352, y: 913.5, width: 593.5, height: 28.5),
            right: CGRect(x: -593.5, y: 913.5, width: 593.5, height: 28.5)
        )
    }

    func test_scaledCameraKeepsItsGeometryWhileBothWindowEndpointsAlign() {
        XCTAssertEqual(scaled.cameraFrame?.size, CGSize(width: 165, height: 28.5))
        XCTAssertEqual(scaled.closedFrame.size, CGSize(width: 165, height: 30))
        XCTAssertEqual(scaled.expandedFrame.size, CGSize(width: 440, height: 309))
        XCTAssertEqual(scaled.closedFrame.maxY, scaled.expandedFrame.maxY)
        XCTAssertEqual(scaled.closedFrame.midX, scaled.expandedFrame.midX)
    }

    func test_topEdgeAndCenterRemainFixedThroughEveryRevealAndRetraction() {
        for geometry in [scaled, NotchShelfGeometry(screenFrame: screen, safeTop: 0)] {
            for opening in [true, false] {
                let start = opening ? geometry.closedFrame.size : geometry.expandedFrame.size
                let profile = NotchMotionProfile(geometry: geometry, opening: opening, start: start)
                var previous = start
                for frame in 0...120 {
                    let time = CGFloat(frame) / 120
                    let size = profile.size(at: time)
                    let rect = profile.path(at: time, flipped: false).boundingBoxOfPath
                    let flipped = profile.path(at: time, flipped: true).boundingBoxOfPath
                    XCTAssertEqual(rect.maxY, geometry.expandedFrame.height, accuracy: 0.001)
                    XCTAssertEqual(flipped.minY, 0, accuracy: 0.001)
                    XCTAssertEqual(rect.midX, geometry.expandedFrame.width / 2, accuracy: 0.001)
                    XCTAssertEqual(rect.height, size.height, accuracy: 0.001)
                    XCTAssertEqual(rect.width, size.width, accuracy: 0.001)
                    XCTAssertGreaterThanOrEqual((size.height - previous.height) * (opening ? 1 : -1), 0)
                    XCTAssertGreaterThanOrEqual((size.width - previous.width) * (opening ? 1 : -1), 0)
                    previous = size
                }
                XCTAssertEqual(previous, profile.end)
            }
        }
    }

    func test_elasticPresetsRecoilOnceWithinThePaddedRimAndKeepTextStill() {
        for parameters in [NotchMotionParameters.soft, .lively] {
            let profile = NotchMotionProfile(
                geometry: scaled,
                opening: true,
                start: scaled.closedFrame.size,
                parameters: parameters
            )
            let full = scaled.expandedFrame.height
            let crest = profile.size(at: 0.61).height
            let dip = profile.size(at: 0.805).height
            XCTAssertEqual(crest, full, accuracy: 0.001)
            XCTAssertLessThan(dip, full - 3.5)
            XCTAssertGreaterThan(dip, full - 10)
            XCTAssertEqual(profile.size(at: 1).height, full)
            XCTAssertEqual(profile.contentProgress(at: 0.61), 1)
            XCTAssertEqual(profile.contentProgress(at: 0.805), 1)
            let expected = parameters == .soft ? 4.27 : 8.06
            XCTAssertEqual(crest - dip, expected, accuracy: 0.1)
        }
    }

    func test_allElasticityValuesStayInBoundsAndHaveNoOpacityRegression() {
        for elasticity in 0...100 {
            var parameters = NotchMotionParameters.soft
            parameters.elasticity = elasticity
            let profile = NotchMotionProfile(
                geometry: scaled,
                opening: true,
                start: scaled.closedFrame.size,
                parameters: parameters
            )
            var alpha: CGFloat = 0
            var greatestHeight: CGFloat = 0
            for frame in 0...120 {
                let t = CGFloat(frame) / 120
                let size = profile.size(at: t)
                XCTAssertTrue((profile.start.height...profile.end.height).contains(size.height))
                XCTAssertTrue((profile.start.width...profile.end.width).contains(size.width))
                // Low elasticity may still be approaching the rim. Measure
                // retraction relative to the furthest point already reached.
                greatestHeight = max(greatestHeight, size.height)
                XCTAssertLessThan(greatestHeight - size.height, 10)
                let next = profile.contentProgress(at: t)
                XCTAssertGreaterThanOrEqual(next, alpha)
                alpha = next
            }
            XCTAssertEqual(alpha, 1)
        }
    }

    func test_previewSharesActivationDelayAndContourWithTheLiveWindow() {
        let demo = NotchMotionDemo(parameters: .soft, animated: true, delay: 180)
        XCTAssertEqual(demo.duration, 0.8, accuracy: 0.0001)
        let (closing, closePhase) = demo.sample(elapsed: 0.11)
        XCTAssertFalse(closing.opening)
        XCTAssertEqual(closePhase, 0.5, accuracy: 0.001)
        let (hold, waiting) = demo.sample(elapsed: 0.32)
        XCTAssertEqual(hold.size(at: waiting), scaled.closedFrame.size)
        let (opening, phase) = demo.sample(elapsed: 0.60)
        XCTAssertTrue(opening.opening)
        XCTAssertEqual(phase, 0.5, accuracy: 0.001)
        XCTAssertEqual(opening.parameters, .soft)
        let fast = NotchMotionDemo(parameters: .smooth, animated: false, delay: 60)
        XCTAssertEqual(fast.sample(elapsed: 0.01).time, 0)
        XCTAssertEqual(fast.sample(elapsed: 0.06).time, 1)
    }

    func test_shouldersLeadAndTextArrivesAfterTheFirstMotion() {
        let motion = NotchMotionProfile(geometry: scaled, opening: true, start: scaled.closedFrame.size)
        let point = motion.size(at: 0.25)
        let width = (point.width - motion.start.width) / (motion.end.width - motion.start.width)
        let height = (point.height - motion.start.height) / (motion.end.height - motion.start.height)
        XCTAssertGreaterThan(width, height)
        XCTAssertEqual(motion.contentProgress(at: 0.06), 0)
        XCTAssertEqual(motion.contentProgress(at: 0.75), 1)
        let close = NotchMotionProfile(geometry: scaled, opening: false, start: motion.end)
        XCTAssertLessThan(close.duration, motion.duration)
        XCTAssertEqual(close.contentProgress(at: 0.75), 1)
        let interrupted = NotchMotionProfile(geometry: scaled, opening: false, start: point)
        XCTAssertLessThan(interrupted.duration, close.duration)
        XCTAssertGreaterThan(interrupted.duration, 0)
    }
}
