import XCTest
@testable import Windify

@MainActor
final class StatTests: XCTestCase {
    private func desc(_ extra: [String: Any]) -> [String: Any] {
        var d: [String: Any] = ["Type": "InternalBattery", "Current Capacity": 54, "Max Capacity": 100]
        d.merge(extra) { $1 }
        return d
    }

    func testParseOnBatteryWithEstimate() {
        let b = BatteryInfo.parse(description: desc(["Power Source State": "Battery Power", "Is Charging": false, "Time to Empty": 195]))!
        XCTAssertEqual(b.percent, 54)
        XCTAssertFalse(b.onAC); XCTAssertFalse(b.isCharging)
        XCTAssertEqual(b.minutesToEmpty, 195)
        XCTAssertNil(b.minutesToFull)
    }

    func testParseUnknownEstimateIsNil() {
        let b = BatteryInfo.parse(description: desc(["Power Source State": "Battery Power", "Time to Empty": -1]))!
        XCTAssertNil(b.minutesToEmpty)
    }

    func testParseCharging() {
        let b = BatteryInfo.parse(description: desc(["Power Source State": "AC Power", "Is Charging": true, "Time to Full Charge": 72]))!
        XCTAssertTrue(b.onAC); XCTAssertTrue(b.isCharging)
        XCTAssertEqual(b.minutesToFull, 72)
        XCTAssertNil(b.minutesToEmpty)
    }

    func testParseFullOnACWithoutChargingFlag() {
        let b = BatteryInfo.parse(description: desc(["Current Capacity": 100, "Power Source State": "AC Power", "Is Charging": false]))!
        XCTAssertTrue(b.isFull)
    }

    func testSmartBatteryNegativeAmperageAndHealth() {
        let neg = UInt64(bitPattern: Int64(-1500))
        let smart: [String: Any] = ["CycleCount": 212, "AppleRawMaxCapacity": 4300, "DesignCapacity": 4600,
                                    "Amperage": NSNumber(value: neg), "Voltage": 12000, "AdapterDetails": ["Watts": 70]]
        let b = BatteryInfo.parse(description: desc(["Power Source State": "Battery Power"]), smart: smart)!
        XCTAssertEqual(b.cycleCount, 212)
        XCTAssertEqual(b.healthPercent, 93)
        XCTAssertEqual(b.watts!, -18.0, accuracy: 0.01)
        XCTAssertEqual(b.adapterWatts, 70)
    }

    func testPowerEventDetection() {
        func info(ac: Bool, charging: Bool = false, full: Bool = false) -> BatteryInfo {
            BatteryInfo(percent: 80, onAC: ac, isCharging: charging, isFull: full, minutesToEmpty: nil, minutesToFull: nil)
        }
        XCTAssertNil(PowerEvent.detect(old: nil, new: info(ac: true)))                         // lần đọc đầu không phải sự kiện
        XCTAssertEqual(PowerEvent.detect(old: info(ac: false), new: info(ac: true, charging: true)), .plugged)
        XCTAssertEqual(PowerEvent.detect(old: info(ac: true, charging: true), new: info(ac: false)), .unplugged)
        XCTAssertEqual(PowerEvent.detect(old: info(ac: true, charging: true), new: info(ac: true, full: true)), .full)
        XCTAssertNil(PowerEvent.detect(old: info(ac: true, full: true), new: info(ac: true, full: true)))
        XCTAssertNil(PowerEvent.detect(old: info(ac: false), new: info(ac: false)))
    }

    func testFormatting() {
        XCTAssertEqual(StatFormat.duration(minutes: 135), "2 giờ 15 phút")
        XCTAssertEqual(StatFormat.duration(minutes: 45), "45 phút")
        XCTAssertEqual(StatFormat.duration(minutes: 60), "1 giờ")
        XCTAssertEqual(StatFormat.memory(UInt64(10.2 * 1_073_741_824)), "10,2 GB")
        XCTAssertEqual(StatFormat.memory(850 * 1_048_576), "850 MB")
    }

    func testRealMemoryReadIsSane() throws {
        let m = try XCTUnwrap(MemoryInfo.read())
        XCTAssertGreaterThan(m.total, 1_000_000_000)
        XCTAssertLessThanOrEqual(m.used, m.total)
        XCTAssertGreaterThan(m.app + m.wired, 0)
        XCTAssertGreaterThan(m.selfFootprint, 0)
    }

    func testStoreEmitsEventsOnlyOnChangeAndSamplesOnDemand() {
        let s = StatStore()
        var queue: [BatteryInfo?] = [
            BatteryInfo(percent: 50, onAC: false, isCharging: false, isFull: false, minutesToEmpty: 100, minutesToFull: nil),
            BatteryInfo(percent: 50, onAC: false, isCharging: false, isFull: false, minutesToEmpty: 99, minutesToFull: nil),
            BatteryInfo(percent: 51, onAC: true, isCharging: true, isFull: false, minutesToEmpty: nil, minutesToFull: 60),
        ]
        s.batteryReader = { queue.isEmpty ? nil : queue.removeFirst() }
        var events: [PowerEvent] = []
        s.onPowerEvent = { ev, _ in events.append(ev) }
        s.refreshBattery()        // lần đầu
        s.refreshBattery()        // chỉ đổi ước tính
        s.refreshBattery()        // cắm sạc
        XCTAssertEqual(events, [.plugged])

        let m = MemoryInfo(total: 16 << 30, app: 4 << 30, wired: 2 << 30, compressed: 1 << 30, cached: 3 << 30, pressure: .normal, selfFootprint: 30 << 20)
        s.memoryReader = { m }
        s.batteryReader = { nil }
        s.beginSampling(); s.beginSampling()
        XCTAssertEqual(s.history.count, 1)             // lấy mẫu ngay khi mở, không lấy 2 lần cho 2 người xem
        XCTAssertEqual(s.history[0], 7.0 / 16.0, accuracy: 0.001)
        s.endSampling(); s.endSampling()
        for _ in 0..<(StatStore.historyLimit + 10) { s.sample() }
        XCTAssertEqual(s.history.count, StatStore.historyLimit)
    }
}
