import XCTest
@testable import Windify

@MainActor
final class LockScreenModelTests: XCTestCase {
    func testArtworkModeNotifiesOnlyOnChange() {
        let m = LockScreenModel()
        var events: [Bool] = []
        m.onArtworkModeChange = { events.append($0) }
        m.setArtworkMode(false)
        m.setArtworkMode(true); m.setArtworkMode(true)
        m.setArtworkMode(false)
        XCTAssertEqual(events, [true, false])
    }
}

final class ArtworkKeepTests: XCTestCase {
    func testArtworkModeSurvivesScreenSleepOnlyWhilePlaying() {
        XCTAssertTrue(LockScreenController.shouldKeepArtworkAcrossSleep(isPlaying: true))
        XCTAssertFalse(LockScreenController.shouldKeepArtworkAcrossSleep(isPlaying: false))
    }

    func testClosePanelStaysUntilTheSpringHasSettled() {
        // lò xo response 0,62s damping 0,84 lắng trong ~1s; cửa sổ chỉ được gỡ sau đó
        XCTAssertGreaterThanOrEqual(LockArtworkView.closeDuration, 1.0)
    }

    func testThereIsNoAutoExitTimerAnymore() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("src/LockScreen/LockScreenController.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(src.contains("Task.sleep(for: .seconds(180))"), "chế độ ảnh bìa không được tự tắt sau 3 phút nữa")
    }
}
