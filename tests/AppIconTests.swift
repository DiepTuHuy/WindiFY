import XCTest
@testable import Windify

final class AppIconTests: XCTestCase {
    func testNormalizeFoldsCaseAndDiacritics() {
        XCTAssertEqual(AppIndex.normalize("  Tin Nhắn "), AppIndex.normalize("tin nhan"))
        XCTAssertEqual(AppIndex.normalize("ChatGPT"), AppIndex.normalize("chatgpt"))
    }

    func testIndexFindsAppsByFolderNameAndBundleName() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("windify-appidx-\(UUID().uuidString)")
        let utilities = root.appendingPathComponent("Utilities")
        try FileManager.default.createDirectory(at: utilities, withIntermediateDirectories: true)
        func makeApp(_ dir: URL, folder: String, bundleName: String) throws {
            let contents = dir.appendingPathComponent("\(folder).app/Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let plist: [String: Any] = ["CFBundleName": bundleName, "CFBundleIdentifier": "test.\(folder)"]
            try (plist as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"))
        }
        try makeApp(root, folder: "Calendar", bundleName: "Calendar")
        try makeApp(utilities, folder: "Zalo Mac", bundleName: "Zalo")
        defer { try? FileManager.default.removeItem(at: root) }

        let idx = AppIndex.build(directories: [root])
        XCTAssertEqual(idx.lookup("calendar")?.lastPathComponent, "Calendar.app")
        XCTAssertEqual(idx.lookup("Zalo")?.lastPathComponent, "Zalo Mac.app")      // khớp theo CFBundleName
        XCTAssertEqual(idx.lookup("Zalo Mac")?.lastPathComponent, "Zalo Mac.app")  // và theo tên thư mục, sâu 2 cấp
        XCTAssertNil(idx.lookup("Không có app này"))
    }

    @MainActor func testLetterAvatarAndStableColor() {
        XCTAssertEqual(AppIconView.letter("messenger"), "M")
        XCTAssertNil(AppIconView.letter("Thông báo"))
        XCTAssertNil(AppIconView.letter(""))
        XCTAssertEqual(AppIconView.color("Zalo"), AppIconView.color("Zalo"))
    }

    func testResolverFindsRealSystemApp() {
        AppIconResolver.shared.prepare()
        // Chờ chỉ mục dựng xong (nền), rồi Lịch (có trên mọi máy macOS) phải có biểu tượng.
        var icon: NSImage?
        for _ in 0..<40 { icon = AppIconResolver.shared.icon(for: "Calendar"); if icon != nil { break }; Thread.sleep(forTimeInterval: 0.1) }
        XCTAssertNotNil(icon)
    }
}

@MainActor
final class LogoAssetTests: XCTestCase {
    func testMenuBarIconIsATemplatePillWithLogoProportions() throws {
        let icon = try XCTUnwrap(MenuBarController.menuBarIcon())
        XCTAssertTrue(icon.isTemplate)                              // đơn sắc: macOS tự đổi màu theo giao diện sáng/tối
        if NSImage(named: "MenuBarIcon") != nil {                   // có file logo trong bundle (không phải SF Symbol dự phòng)
            XCTAssertEqual(icon.size.width / icon.size.height, 18.0 / 11.0, accuracy: 0.01)
        }
    }

    func testBundleDeclaresTheAppIcon() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String, "AppIcon")
        XCTAssertNotNil(Bundle.main.url(forResource: "AppIcon", withExtension: "icns"))
        XCTAssertNotNil(NSImage(named: "LogoTile"))
    }
}
