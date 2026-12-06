import UIKit
import XCTest
@testable import MyApp

@MainActor
final class CaptureTouchTests: XCTestCase {
    func testAnAlreadyRecordingShutterCanAcquireAHeldZoomGesture() {
        let shutter = CaptureShutter.ShutterControl()
        shutter.recording = true; shutter.allowsRecordingHold = true
        var began = 0, ended = 0, taps = 0
        var movement: CGFloat = 0
        shutter.holdBegan = { began += 1 }; shutter.holdEnded = { ended += 1 }
        shutter.holdMoved = { movement = $0 }; shutter.tap = { taps += 1 }
        shutter.begin(at: CGPoint(x: 50, y: 700)); shutter.beginHold()
        shutter.move(to: CGPoint(x: 50, y: 560)); shutter.finish(inside: false, cancelled: false)
        XCTAssertEqual(began, 1); XCTAssertEqual(ended, 1); XCTAssertEqual(taps, 0); XCTAssertEqual(movement, 140)
        shutter.begin(at: .zero); shutter.finish(inside: true, cancelled: false)
        XCTAssertEqual(taps, 1, "A quick second tap still stops the latched recording.")
    }

    func testHoldKeepsMovingOutsideShutterAndEndsOnlyOnce() {
        let shutter = CaptureShutter.ShutterControl(frame: CGRect(x: 0, y: 0, width: 112, height: 112))
        var starts = 0, ends = 0, taps = 0
        var distances: [CGFloat] = []
        shutter.tap = { taps += 1 }
        shutter.holdBegan = { starts += 1 }
        shutter.holdEnded = { ends += 1 }
        shutter.holdMoved = { distances.append($0) }
        shutter.begin(at: CGPoint(x: 56, y: 700))
        shutter.beginHold()
        shutter.recording = true
        shutter.admitsTouches = false // The view updates while its finger is held.
        shutter.move(to: CGPoint(x: 85, y: 400))
        shutter.move(to: CGPoint(x: 70, y: 540))
        XCTAssertTrue(shutter.ownsTouch)
        XCTAssertEqual(ends, 0)
        XCTAssertEqual(distances, [0, 300, 160])
        shutter.finish(inside: false, cancelled: false)
        shutter.cancelTouch()
        XCTAssertEqual(starts, 1)
        XCTAssertEqual(ends, 1)
        XCTAssertEqual(taps, 0)
        XCTAssertFalse(shutter.ownsTouch)
    }

    func testPhotoTapAndHoldAreMutuallyExclusiveAndCancellationStopsHold() {
        let shutter = CaptureShutter.ShutterControl()
        shutter.style = .photo
        var taps = 0, starts = 0, cancelled = 0, ended = 0
        shutter.tap = { taps += 1 }
        shutter.holdBegan = { starts += 1 }
        shutter.holdEnded = { ended += 1 }
        shutter.holdCancelled = { cancelled += 1 }
        shutter.begin(at: .zero)
        shutter.finish(inside: true, cancelled: false)
        XCTAssertEqual(taps, 1)
        shutter.begin(at: .zero)
        shutter.beginHold()
        shutter.move(to: CGPoint(x: 85, y: -120))
        shutter.cancelTouch()
        shutter.cancelTouch()
        XCTAssertEqual(starts, 1)
        XCTAssertEqual(cancelled, 1)
        XCTAssertEqual(ended, 0)
        XCTAssertEqual(taps, 1)
    }

    func testRecordingTapStopsWithoutStartingAnotherHold() {
        let shutter = CaptureShutter.ShutterControl()
        shutter.recording = true
        var taps = 0, starts = 0
        shutter.tap = { taps += 1 }
        shutter.holdBegan = { starts += 1 }
        shutter.begin(at: .zero)
        shutter.beginHold()
        shutter.finish(inside: false, cancelled: false)
        XCTAssertEqual(taps, 1)
        XCTAssertEqual(starts, 0)
    }

    func testCancelledPreparationCannotMutateANewerHold() {
        var session = CaptureHoldSession()
        let old = session.begin(preparing: true)
        XCTAssertTrue(session.release())
        let current = session.begin(preparing: true)
        XCTAssertFalse(session.finishPreparing(token: old))
        XCTAssertTrue(session.preparing)
        XCTAssertTrue(session.holding)
        XCTAssertTrue(session.finishPreparing(token: current))
        XCTAssertFalse(session.preparing)
        XCTAssertTrue(session.holding)
    }

    func testLockedPreparationSurvivesLiftButBackgroundCancellationInvalidatesIt() {
        var session = CaptureHoldSession()
        let token = session.begin(preparing: true)
        session.lock()
        XCTAssertFalse(session.release())
        XCTAssertTrue(session.locked)
        XCTAssertTrue(session.preparing)
        session.cancel()
        XCTAssertFalse(session.finishPreparing(token: token))
        XCTAssertFalse(session.locked)
        XCTAssertFalse(session.preparing)
        XCTAssertFalse(session.holding)
    }

}
