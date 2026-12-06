import XCTest
@testable import MyApp

@MainActor
final class DiscoveryReturnTests: XCTestCase {
    func testDismissalVisualsNeverRestoreRevokedEntries() {
        let model = DiscoveryModel()
        let presentation = DiscoveryPilePresentation()
        let launch = presentation.begin(pile: .outgoing, entries: model.pending(outgoing: true))
        XCTAssertTrue(presentation.markPresented(launch))
        model.revoke("demo-2")
        let remaining = model.pending(outgoing: true)
        XCTAssertFalse(presentation.visualEntries(pile: .outgoing, live: remaining).contains { $0.id == "demo-2" })
        presentation.didDismiss()
        XCTAssertEqual(presentation.visualEntries(pile: .outgoing, live: remaining), remaining)
        XCTAssertEqual(model.entry("demo-2")?.disposition, .revoked)
        XCTAssertEqual(model.pending(outgoing: false).count, 3)
    }

    func testLeavingDuringLaunchCannotPresentAStaleDrawer() {
        let model = DiscoveryModel()
        let presentation = DiscoveryPilePresentation()
        let abandoned = presentation.begin(pile: .outgoing, entries: model.pending(outgoing: true))
        presentation.cancelPendingLaunch()
        let incoming = presentation.begin(pile: .incoming, entries: model.pending(outgoing: false))
        XCTAssertFalse(presentation.markPresented(abandoned))
        XCTAssertTrue(presentation.markPresented(incoming))
        // A SwiftUI onDisappear while a native sheet covers the source does
        // not mean that UIKit dismissed the sheet.
        presentation.cancelPendingLaunch()
        XCTAssertTrue(presentation.isLifted(pile: .incoming))
        presentation.didDismiss()
        XCTAssertFalse(presentation.lifted)
    }
}
