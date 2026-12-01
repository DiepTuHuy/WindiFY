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
