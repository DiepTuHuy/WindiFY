import XCTest
@testable import Windify

final class CPUInfoTests: XCTestCase {
    func testComputeSplitsUserSystemAndIdle() throws {
        let a = CPUTicks(user: 100, system: 50, idle: 800, nice: 50)       // tổng 1000
        let b = CPUTicks(user: 160, system: 70, idle: 860, nice: 60)       // +90 user (60+10 nice... = 70), +20 system, +60 idle
        let c = try XCTUnwrap(CPUInfo.compute(prev: a, cur: b, cores: 8))
        // tổng tăng 60+20+60+10 = 150; user = (60 + 10)/150, system = 20/150
        XCTAssertEqual(c.user, 70.0 / 150, accuracy: 1e-9)
        XCTAssertEqual(c.system, 20.0 / 150, accuracy: 1e-9)
        XCTAssertEqual(c.total, 90.0 / 150, accuracy: 1e-9)
        XCTAssertEqual(c.idle, 60.0 / 150, accuracy: 1e-9)
        XCTAssertEqual(c.cores, 8)
    }

    func testComputeRejectsNoProgressAndCounterReset() {
        let a = CPUTicks(user: 100, system: 50, idle: 800, nice: 0)
        XCTAssertNil(CPUInfo.compute(prev: a, cur: a, cores: 4))
        XCTAssertNil(CPUInfo.compute(prev: a, cur: CPUTicks(user: 10, system: 5, idle: 80, nice: 0), cores: 4))
    }

    func testRealReadReturnsTicksAndTotalsStayInRange() throws {
        let first = try XCTUnwrap(CPUInfo.readTicks())
        XCTAssertGreaterThan(first.cores, 0)
        var x = 0.0; for i in 0..<2_000_000 { x += Double(i).squareRoot() }       // chút việc để có nhịp trôi qua
        XCTAssertGreaterThan(x, 0)
        usleep(150_000)
        let second = try XCTUnwrap(CPUInfo.readTicks())
        let info = try XCTUnwrap(CPUInfo.compute(prev: first.ticks, cur: second.ticks, cores: second.cores))
        XCTAssertTrue((0...1).contains(info.total))
    }

    @MainActor func testStoreSamplesCPUAfterTwoReadsAndKeepsHistory() {
        let s = StatStore()
        s.memoryReader = { nil }; s.batteryReader = { nil }
        var t = CPUTicks(user: 0, system: 0, idle: 1000, nice: 0)
        s.cpuReader = { t.user += 30; t.idle += 70; return (t, 8) }        // mỗi lần đọc: 30% người dùng
        s.sample()
        XCTAssertNil(s.cpu)                                              // mới có một mẫu, chưa tính được
        s.sample()
        XCTAssertEqual(s.cpu?.total ?? 0, 0.3, accuracy: 1e-9)
        for _ in 0..<(StatStore.historyLimit + 5) { s.sample() }
        XCTAssertEqual(s.cpuHistory.count, StatStore.historyLimit)
    }
}
