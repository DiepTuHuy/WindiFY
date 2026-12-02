import XCTest
@testable import Windify

@MainActor
final class MicTests: XCTestCase {
    /// Mic giả: không đụng mic thật của máy.
    private final class FakeMic {
        var muted = false
        var canControl = true
        var failSet = false
        var backend: MicBackend {
            MicBackend(isMuted: { self.canControl ? self.muted : nil },
                       setMuted: { if self.failSet { return false }; self.muted = $0; return true },
                       canControl: { self.canControl }, listens: false)
        }
    }

    func testToggleMicMutesAndReportsActiveChanges() {
        let fake = FakeMic()
        let m = ModesStore(mic: fake.backend)
        var events: [Bool] = []
        m.onActiveChange = { events.append($0) }
        XCTAssertFalse(m.micMuted); XCTAssertTrue(m.micAvailable)
        m.toggleMic()
        XCTAssertTrue(m.micMuted); XCTAssertTrue(fake.muted); XCTAssertTrue(m.isAnyActive)
        m.toggleMic()
        XCTAssertFalse(m.micMuted); XCTAssertFalse(fake.muted)
        XCTAssertEqual(events, [true, false])
    }

    func testExternalMicChangeIsPickedUp() {
        let fake = FakeMic()
        let m = ModesStore(mic: fake.backend)
        var events: [Bool] = []
        m.onActiveChange = { events.append($0) }
        fake.muted = true            // app khác tắt mic
        m.syncMic(announce: true)
        XCTAssertTrue(m.micMuted)
        fake.muted = false
        m.syncMic(announce: true)
        XCTAssertEqual(events, [true, false])
    }

    func testMicFailureKeepsStateAndShowsMessage() {
        let fake = FakeMic(); fake.failSet = true
        let m = ModesStore(mic: fake.backend)
        m.toggleMic()
        XCTAssertFalse(m.micMuted); XCTAssertNotNil(m.message)
    }

    func testMicStartsMutedKeepsIslandActive() {
        let fake = FakeMic(); fake.muted = true
        let m = ModesStore(mic: fake.backend)
        XCTAssertTrue(m.micMuted); XCTAssertTrue(m.isAnyActive)
    }

    func testNoMicDeviceIsUnavailable() {
        let fake = FakeMic(); fake.canControl = false
        let m = ModesStore(mic: fake.backend)
        XCTAssertFalse(m.micAvailable); XCTAssertFalse(m.micMuted)
    }
}

extension MicBackend {
    /// Mic luôn bật, không đụng thiết bị thật: cho các test ModesStore khác không phụ thuộc trạng thái mic của máy.
    static let inert = MicBackend(isMuted: { false }, setMuted: { _ in true }, canControl: { true }, listens: false)
}

@MainActor
final class KeyboardLockTests: XCTestCase {
    private final class FakeKeys {
        var locked = false
        var canLock = true
        var backend: KeyboardLockBackend {
            KeyboardLockBackend(lock: { if self.canLock { self.locked = true }; return self.canLock }, unlock: { self.locked = false })
        }
    }

    func testLockAndUnlockReportActiveChanges() {
        let k = FakeKeys()
        let m = ModesStore(mic: .inert, keyboard: k.backend)
        var events: [Bool] = []
        m.onActiveChange = { events.append($0) }
        m.toggleKeyboardLock()
        XCTAssertTrue(m.keyboardLocked); XCTAssertTrue(k.locked); XCTAssertTrue(m.isAnyActive)
        XCTAssertNotNil(m.keyboardLockUntil)                       // mặc định có hẹn giờ tự mở
        m.toggleKeyboardLock()
        XCTAssertFalse(m.keyboardLocked); XCTAssertFalse(k.locked); XCTAssertNil(m.keyboardLockUntil)
        XCTAssertEqual(events, [true, false])
    }

    func testLockWithoutPermissionStaysUnlockedAndExplains() {
        let k = FakeKeys(); k.canLock = false
        let m = ModesStore(mic: .inert, keyboard: k.backend)
        m.toggleKeyboardLock()
        XCTAssertFalse(m.keyboardLocked); XCTAssertNotNil(m.message); XCTAssertFalse(m.isAnyActive)
    }

    func testIndefiniteLockHasNoTimerAndRelocksReplaceTimer() {
        let k = FakeKeys()
        let m = ModesStore(mic: .inert, keyboard: k.backend)
        m.setKeyboardLock(true, minutes: 0)
        XCTAssertTrue(m.keyboardLocked); XCTAssertNil(m.keyboardLockUntil)
        m.setKeyboardLock(true, minutes: 2)
        XCTAssertNotNil(m.keyboardLockUntil)
        XCTAssertEqual(m.keyboardLockUntil!.timeIntervalSinceNow, 120, accuracy: 2)
    }

    func testStopUnlocksAndTimerIsSetInMinutes() async {
        let k = FakeKeys()
        let m = ModesStore(mic: .inert, keyboard: k.backend)
        m.setKeyboardLock(true, minutes: 1)
        XCTAssertEqual(m.keyboardLockUntil!.timeIntervalSinceNow, 60, accuracy: 2)
        m.stop()                                                   // thoát app phải mở khóa
        XCTAssertFalse(k.locked)
    }
}

@MainActor
final class HUDStyleTests: XCTestCase {
    override func tearDown() { UserDefaults.standard.removeObject(forKey: Preferences.Key.hudStyle); super.tearDown() }

    func testDefaultIsSides() {
        UserDefaults.standard.removeObject(forKey: Preferences.Key.hudStyle)
        let hud = LevelHUDActivity(controls: SystemControlsStore())
        XCTAssertEqual(hud.peekExtraWidth, 78)
        XCTAssertEqual(hud.peekExtraHeight, 0)
    }

    func testBelowStyleExpandsDownwardInsteadOfSideways() {
        UserDefaults.standard.set("below", forKey: Preferences.Key.hudStyle)
        let hud = LevelHUDActivity(controls: SystemControlsStore())
        XCTAssertEqual(hud.peekExtraWidth, 0)
        XCTAssertEqual(hud.peekExtraHeight, 36)
    }
}
