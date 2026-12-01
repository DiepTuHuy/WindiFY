import XCTest
@testable import Windify

final class SwipeGestureTests: XCTestCase {
    private func run(_ steps: [(CGFloat, CGFloat)], canSwitch: @escaping (Int) -> Bool = { _ in true }) -> [SwipeGesture.Outcome] {
        var g = SwipeGesture()
        return steps.map { g.feed(dx: $0.0, dy: $0.1, canSwitch: canSwitch) }
    }

    func testFingerLeftSwitchesToNextPageOnce() {
        let out = run([(-6, 0), (-8, 0), (-10, 0), (-12, 0), (-20, 0), (-30, 0)])
        XCTAssertEqual(out.filter { $0 == .switchPage(1) }.count, 1)       // chỉ phát một lần
        XCTAssertEqual(out.last, .consume)                                  // phần còn lại của cú vuốt bị nuốt
    }

    func testFingerRightSwitchesToPreviousPage() {
        XCTAssertTrue(run([(8, 0), (12, 0), (30, 0)]).contains(.switchPage(-1)))
    }

    func testVerticalScrollPassesThrough() {
        let out = run([(1, 14), (2, 20), (30, 10)])
        XCTAssertTrue(out.allSatisfy { $0 == .passThrough })
    }

    func testDiagonalMostlyVerticalDoesNotSwitch() {
        let out = run([(-8, 8), (-8, 10), (-8, 12), (-30, 14)])
        XCTAssertFalse(out.contains(.switchPage(1)))
    }

    func testRefusedWhenPageNeedsToScrollFirst() {
        // Trang có danh sách chưa cuộn tới mép: cú vuốt thuộc về danh sách, không được nuốt.
        let out = run([(-6, 0), (-8, 0), (-40, 0), (-60, 0)], canSwitch: { _ in false })
        XCTAssertTrue(out.allSatisfy { $0 == .passThrough })
    }

    func testDirectionPassedToCanSwitch() {
        var asked: [Int] = []
        _ = run([(-12, 0)], canSwitch: { asked.append($0); return true })
        _ = run([(12, 0)], canSwitch: { asked.append($0); return true })
        XCTAssertEqual(asked, [1, -1])
    }

    func testResetStartsNewGesture() {
        var g = SwipeGesture()
        XCTAssertEqual(g.feed(dx: -50, dy: 0, canSwitch: { _ in true }), .switchPage(1))
        XCTAssertTrue(g.swallowsMomentum)
        g.reset()
        XCTAssertFalse(g.swallowsMomentum)
        XCTAssertEqual(g.feed(dx: -50, dy: 0, canSwitch: { _ in true }), .switchPage(1))
    }
}

@MainActor
final class ShelfTests: XCTestCase {
    private func tmp() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("windify-shelf-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private func makeFile(_ name: String, in dir: URL) -> URL {
        let u = dir.appendingPathComponent(name)
        try? "x".write(to: u, atomically: true, encoding: .utf8)
        return u
    }

    func testAddKeepsReferenceNotCopy() {
        let dir = tmp(), data = tmp()
        let f = makeFile("a.txt", in: dir)
        let s = ShelfStore(directory: data)
        XCTAssertEqual(s.add([f]), 1)
        XCTAssertEqual(s.entries.first?.url.standardizedFileURL.path, f.standardizedFileURL.path)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: data.path).filter { $0 != "shelf.json" }, [])  // không sao chép file
    }

    func testDedupeAndMissingFilesIgnored() {
        let dir = tmp()
        let s = ShelfStore(directory: tmp())
        let f = makeFile("a.txt", in: dir)
        XCTAssertEqual(s.add([f, f]), 1)
        XCTAssertEqual(s.add([f]), 0)
        XCTAssertEqual(s.add([dir.appendingPathComponent("khong-ton-tai.txt")]), 0)
        XCTAssertEqual(s.add([URL(string: "https://apple.com")!]), 0)       // không phải file
        XCTAssertEqual(s.entries.count, 1)
    }

    func testNewestFirstAndRemove() {
        let dir = tmp(), s = ShelfStore(directory: tmp())
        s.add([makeFile("1.txt", in: dir)]); s.add([makeFile("2.txt", in: dir)])
        XCTAssertEqual(s.entries.map(\.name), ["2.txt", "1.txt"])
        s.remove(s.entries[0].id)
        XCTAssertEqual(s.entries.map(\.name), ["1.txt"])
        s.clear()
        XCTAssertTrue(s.entries.isEmpty)
    }

    func testBookmarkFollowsMovedFile() throws {
        let dir = tmp(), s = ShelfStore(directory: tmp())
        let f = makeFile("move-me.txt", in: dir)
        s.add([f])
        let moved = dir.appendingPathComponent("renamed.txt")
        try FileManager.default.moveItem(at: f, to: moved)
        s.refresh()
        XCTAssertEqual(s.entries.first?.exists, true)                       // bookmark tự theo file đã đổi tên
        XCTAssertEqual(s.entries.first?.name, "renamed.txt")
    }

    func testDeletedFileIsMarkedMissingAndCanBePruned() throws {
        let dir = tmp(), s = ShelfStore(directory: tmp())
        let f = makeFile("gone.txt", in: dir); let keep = makeFile("keep.txt", in: dir)
        s.add([f, keep])
        try FileManager.default.removeItem(at: f)
        s.refresh()
        XCTAssertEqual(s.entries.first { $0.name == "gone.txt" }?.exists, false)
        s.removeMissing()
        XCTAssertEqual(s.entries.map(\.name), ["keep.txt"])
    }

    func testPersistenceRoundTrip() {
        let dir = tmp(), data = tmp()
        let s = ShelfStore(directory: data)
        s.add([makeFile("p.txt", in: dir)]); s.flush()
        let again = ShelfStore(directory: data)
        XCTAssertEqual(again.entries.map(\.name), ["p.txt"])
    }

    func testDragProviderCarriesOriginalFileURL() {
        let f = makeFile("drag.txt", in: tmp())
        let provider = NSItemProvider(object: f as NSURL)
        XCTAssertTrue(provider.hasItemConformingToTypeIdentifier("public.file-url"))
    }
}

@MainActor
final class NavigationTests: XCTestCase {
    func testScrollEdgesRule() {
        let e = ScrollEdges()                                   // mặc định: tràn, đang ở đầu
        XCTAssertTrue(e.canSwipe(toward: -1, overflowing: true))   // ở đầu: vuốt về trang trước được
        XCTAssertFalse(e.canSwipe(toward: 1, overflowing: true))   // chưa tới cuối: phải cuộn tiếp
        XCTAssertTrue(e.canSwipe(toward: 1, overflowing: false))   // không tràn: luôn cho phép
        XCTAssertTrue(ScrollEdges.overflows(count: 6, itemWidth: 138, spacing: 10, padding: 16, viewport: 600))
        XCTAssertFalse(ScrollEdges.overflows(count: 3, itemWidth: 138, spacing: 10, padding: 16, viewport: 600))
        XCTAssertFalse(ScrollEdges.overflows(count: 0, itemWidth: 138, spacing: 10, padding: 16, viewport: 600))
    }

    private func make() -> IslandModel {
        let m = IslandModel(pages: [DemoActivity(id: "p0", title: "0", detail: ""), DemoActivity(id: "p1", title: "1", detail: ""), DemoActivity(id: "p2", title: "2", detail: "")])
        m.timing = { IslandTiming(hoverEnabled: true, openDelay: 0, closeDelay: 0, transient: 1) }
        m.geometry = NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), notchSize: CGSize(width: 185, height: 32))
        return m
    }

    func testSelectAdjacentClampsAtEnds() {
        let m = make(); m.expand()
        XCTAssertFalse(m.selectAdjacentPage(-1))                 // đang ở trang đầu
        XCTAssertTrue(m.selectAdjacentPage(1)); XCTAssertEqual(m.expandedPageIndex, 1)
        XCTAssertTrue(m.selectAdjacentPage(1)); XCTAssertEqual(m.expandedPageIndex, 2)
        XCTAssertFalse(m.selectAdjacentPage(1))                  // hết trang
        XCTAssertEqual(m.expandedPageIndex, 2)
    }

    func testCanSwipeOnlyWhenExpandedAndInRange() {
        let m = make()
        XCTAssertFalse(m.canSwipe(toward: 1))                    // chưa mở rộng
        m.expand()
        XCTAssertTrue(m.canSwipe(toward: 1)); XCTAssertFalse(m.canSwipe(toward: -1))
        m.selectAdjacentPage(1); m.selectAdjacentPage(1)
        XCTAssertFalse(m.canSwipe(toward: 1)); XCTAssertTrue(m.canSwipe(toward: -1))
    }

    func testFileDragOpensShelfPage() {
        let m = make(); m.dragPageID = "p2"
        m.setFileDrag(true)
        m.expand()
        XCTAssertEqual(m.expandedActivity?.id, "p2")             // kéo file tới notch: tự mở shelf
        XCTAssertEqual(m.selectedPageID, "p2")
    }

    func testFileDragWhileAlreadyExpandedJumpsToShelf() {
        let m = make(); m.dragPageID = "p2"; m.expand()
        XCTAssertEqual(m.expandedActivity?.id, "p0")
        m.setFileDrag(true)
        XCTAssertEqual(m.expandedActivity?.id, "p2")
    }

    func testLiveActivityIsNotAPageSoNoSwipe() {
        let m = make()
        m.expand(showing: DemoActivity(id: "otp", title: "x", detail: ""))
        XCTAssertNil(m.expandedPageIndex)
        XCTAssertFalse(m.canSwipe(toward: 1))
    }
}

@MainActor
final class PageOrderTests: XCTestCase {
    func testInitialPageCanDifferFromFirstTab() {
        let pages: [any IslandActivity] = [DemoActivity(id: "a", title: "", detail: ""), DemoActivity(id: "b", title: "", detail: ""), DemoActivity(id: "c", title: "", detail: "")]
        XCTAssertEqual(IslandModel(pages: pages).selectedPageID, "a")
        XCTAssertEqual(IslandModel(pages: pages, initialPageID: "b").selectedPageID, "b")
        XCTAssertEqual(IslandModel(pages: pages, initialPageID: "zzz").selectedPageID, "a")   // id lạ: dùng trang đầu
    }

    func testTabSplitKeepsSettingsOnRightEnd() {
        let pages = (0..<9).map { DemoActivity(id: "p\($0)", title: "", detail: "") as any IslandActivity }
        let m = IslandModel(pages: pages)
        XCTAssertEqual(m.leftTabs.map(\.id), ["p0", "p1", "p2", "p3", "p4"])
        XCTAssertEqual(m.rightTabs.map(\.id), ["p5", "p6", "p7", "p8"])   // tab cuối đứng ngay trước nút Cài đặt
    }
}
