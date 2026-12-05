import CoreGraphics
import Foundation
import XCTest
@testable import SnapTextCore

final class CoreTests: XCTestCase {
    func testCropOnSecondaryDisplayLeftAndAbovePrimary() {
        let screen = CGRect(x: -1280, y: 160, width: 1280, height: 720)
        let selection = CGRect(x: -1200, y: 690, width: 300, height: 100)
        XCTAssertEqual(CaptureGeometry.sourceRect(selection: selection, display: screen),
                       CGRect(x: 80, y: 90, width: 300, height: 100))
    }

    func testCropClipsAndRejectsTinySelections() {
        let screen = CGRect(x: -50, y: 0, width: 50, height: 100)
        XCTAssertEqual(CaptureGeometry.sourceRect(selection: CGRect(x: -20, y: 50, width: 50, height: 50),
                                                  display: screen),
                       CGRect(x: 30, y: 0, width: 20, height: 50))
        XCTAssertNil(CaptureGeometry.sourceRect(selection: CGRect(x: -10, y: 0, width: 2, height: 50),
                                               display: screen))
    }

    func testPanelStaysInsideVisibleScreen() {
        let visible = CGRect(x: -1600, y: 30, width: 1200, height: 750)
        let panel = CaptureGeometry.anchoredPanel(size: CGSize(width: 420, height: 380),
                                                 target: CGRect(x: -500, y: 30, width: 100, height: 120),
                                                 visible: visible)
        XCTAssertTrue(visible.contains(panel))
        XCTAssertLessThanOrEqual(panel.maxX, -500)
    }

    func testConservativeGroupingDoesNotMergeColumns() {
        let lines = [
            LocatedText(text: "right 2", frame: CGRect(x: 0.55, y: 0.16, width: 0.25, height: 0.04)),
            LocatedText(text: "left 1", frame: CGRect(x: 0.08, y: 0.10, width: 0.35, height: 0.04)),
            LocatedText(text: "right 1", frame: CGRect(x: 0.55, y: 0.10, width: 0.25, height: 0.04)),
            LocatedText(text: "left 2", frame: CGRect(x: 0.08, y: 0.16, width: 0.30, height: 0.04))
        ]
        XCTAssertEqual(TextLayout.paragraphs(from: lines).map(\.text),
                       ["left 1\nleft 2", "right 1\nright 2"])
    }
}
