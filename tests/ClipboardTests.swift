import XCTest
import AppKit
@testable import Windify

@MainActor
final class ClipboardTests: XCTestCase {

    // MARK: Phân loại
    func testClassifyLinks() {
        XCTAssertEqual(ClipboardClassifier.classify("https://www.apple.com/mac").kind, .link)
        XCTAssertEqual(ClipboardClassifier.classify("https://www.apple.com/mac").detail, "apple.com")
        XCTAssertEqual(ClipboardClassifier.classify("www.github.com").kind, .link)
        XCTAssertEqual(ClipboardClassifier.classify("  http://localhost:3000/x  ").kind, .text)   // không có dấu chấm trong host
        XCTAssertEqual(ClipboardClassifier.classify("xem https://apple.com đi").kind, .text)      // có khoảng trắng
    }

    func testClassifyColors() {
        XCTAssertEqual(ClipboardClassifier.classify("#FF8800"), .init(kind: .color, detail: "#FF8800"))
        XCTAssertEqual(ClipboardClassifier.classify("#f80"), .init(kind: .color, detail: "#FF8800"))
        XCTAssertEqual(ClipboardClassifier.classify("rgb(255, 136, 0)"), .init(kind: .color, detail: "#FF8800"))
        XCTAssertEqual(ClipboardClassifier.classify("#12345").kind, .text)       // độ dài không hợp lệ
        XCTAssertEqual(ClipboardClassifier.classify("rgb(300, 1, 1)").kind, .text)
    }

    func testClassifyOTP() {
        XCTAssertEqual(ClipboardClassifier.classify("482913"), .init(kind: .otp, detail: "482913"))
        XCTAssertEqual(ClipboardClassifier.classify("482-913").detail, "482913")
        XCTAssertEqual(ClipboardClassifier.classify("Your verification code is 123456. Do not share.").detail, "123456")
        XCTAssertEqual(ClipboardClassifier.classify("Mã xác thực của bạn là 8821").detail, "8821")
        XCTAssertEqual(ClipboardClassifier.classify("123").kind, .text)                  // quá ngắn
        XCTAssertEqual(ClipboardClassifier.classify("1234567890123").kind, .text)        // quá dài
        XCTAssertEqual(ClipboardClassifier.classify("Hẹn 12345 người đến").kind, .text)  // không có từ khóa
    }

    func testClassifyEmailAndText() {
        XCTAssertEqual(ClipboardClassifier.classify("a.b@example.co").kind, .email)
        XCTAssertEqual(ClipboardClassifier.classify("hello world").kind, .text)
        XCTAssertEqual(ClipboardClassifier.classify("   ").kind, .text)
    }

    // MARK: Kho lưu
    private func makeStore(max: Int = 100) -> (ClipboardStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("windify-test-\(UUID().uuidString)")
        return (ClipboardStore(directory: dir, maxItems: max), dir)
    }

    func testRecordOrdersNewestFirstAndDedupes() {
        let (s, _) = makeStore()
        let t0 = Date(timeIntervalSince1970: 1000)
        s.record(.text("a"), now: t0)
        s.record(.text("b"), now: t0 + 1)
        XCTAssertEqual(s.items.map(\.text), ["b", "a"])
        let again = s.record(.text("a"), now: t0 + 2)
        XCTAssertEqual(again?.isNew, false)
        XCTAssertEqual(s.items.map(\.text), ["a", "b"])       // copy lại a: lên đầu, không nhân đôi
        XCTAssertEqual(s.items.count, 2)
    }

    func testPinKeepsItemOnTopAndSurvivesTrim() {
        let (s, _) = makeStore(max: 2)
        let t0 = Date(timeIntervalSince1970: 1000)
        s.record(.text("old"), now: t0)
        s.togglePin(s.items[0].id)
        for i in 1...4 { s.record(.text("n\(i)"), now: t0 + Double(i)) }
        XCTAssertEqual(s.items.first?.text, "old")            // ghim luôn ở đầu
        XCTAssertEqual(s.items.filter { !$0.pinned }.count, 2) // giới hạn chỉ áp dụng cho mục không ghim
        XCTAssertEqual(s.items.map(\.text), ["old", "n4", "n3"])
    }

    func testDeleteAndClearUnpinned() {
        let (s, _) = makeStore()
        s.record(.text("keep")); s.togglePin(s.items[0].id)
        s.record(.text("x")); s.record(.text("y"))
        s.delete(s.items.first { $0.text == "x" }!.id)
        XCTAssertEqual(Set(s.items.compactMap(\.text)), ["keep", "y"])
        s.clearUnpinned()
        XCTAssertEqual(s.items.map(\.text), ["keep"])
    }

    func testPersistenceRoundTrip() {
        let (s, dir) = makeStore()
        s.record(.text("https://apple.com"), source: "Safari")
        s.record(.text("482913"))
        s.togglePin(s.items.first { $0.kind == .link }!.id)
        s.flush()
        let reloaded = ClipboardStore(directory: dir)
        XCTAssertEqual(reloaded.items.map(\.kind), [.link, .otp])
        XCTAssertEqual(reloaded.items.first?.sourceApp, "Safari")
        XCTAssertTrue(reloaded.items.first!.pinned)
    }

    func testImageStoredOnceAndRemovedWithItem() throws {
        let (s, _) = makeStore()
        let png = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
            .representation(using: .png, properties: [:]))
        let r1 = s.record(.image(png)); let r2 = s.record(.image(png))
        XCTAssertEqual(r1?.isNew, true); XCTAssertEqual(r2?.isNew, false)
        XCTAssertEqual(s.items.count, 1)
        let url = try XCTUnwrap(s.imageURL(for: s.items[0]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        s.delete(s.items[0].id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testOnCaptureFiresForNewAndDuplicate() {
        let (s, _) = makeStore()
        var events: [Bool] = []
        s.onCapture = { events.append($0.isNew) }
        s.record(.text("a")); s.record(.text("a"))
        XCTAssertEqual(events, [true, false])
    }

    func testEmptyAndWhitespaceIgnored() {
        let (s, _) = makeStore()
        XCTAssertNil(s.record(.text("  \n ")))
        XCTAssertNil(s.record(.files([])))
        XCTAssertTrue(s.items.isEmpty)
    }

    // MARK: Pasteboard
    func testReaderTextFilesAndConcealed() {
        let pb = NSPasteboard(name: .init("windify-test-\(UUID().uuidString)"))
        pb.clearContents(); pb.setString("xin chào", forType: .string)
        XCTAssertEqual(PasteboardReader.read(from: pb), .text("xin chào"))

        pb.clearContents()
        pb.declareTypes([.string, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")], owner: nil)
        pb.setString("mat-khau-bi-mat", forType: .string)
        XCTAssertTrue(PasteboardReader.isConcealed(pb))
        XCTAssertNil(PasteboardReader.read(from: pb))          // trình quản lý mật khẩu: không lưu

        pb.clearContents()
        pb.writeObjects([URL(fileURLWithPath: "/tmp/a.txt") as NSURL])
        XCTAssertEqual(PasteboardReader.read(from: pb), .files(["/tmp/a.txt"]))
    }
}
