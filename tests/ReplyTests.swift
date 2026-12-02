import XCTest
@testable import Windify

@MainActor
final class ReplyTests: XCTestCase {
    private let reply = "Name:Reply\nTarget:0x0\nSelector:(null)"

    // MARK: Nhận ra hành động trả lời
    func testMatchesReplyAndReturnsFullActionString() {
        let actions = ["AXPress", "Name:Show Details\nTarget:0x0\nSelector:(null)", reply, "Name:Clear All\nTarget:0x0\nSelector:(null)"]
        XCTAssertEqual(ReplyAction.match(in: actions), reply)      // phải trả nguyên chuỗi, vì macOS đòi đúng chuỗi này khi thực hiện
    }

    func testMatchesLocalizedAndReplyAll() {
        XCTAssertNotNil(ReplyAction.match(in: ["Name:Trả lời\nTarget:0x0\nSelector:(null)"]))
        XCTAssertNotNil(ReplyAction.match(in: ["Name:Reply All\nTarget:0x0\nSelector:(null)"]))
        XCTAssertNotNil(ReplyAction.match(in: ["Name:回复\nTarget:0x0\nSelector:(null)"]))
    }

    func testDoesNotMatchOtherActions() {
        XCTAssertNil(ReplyAction.match(in: ["AXPress", "Name:Show Details\nTarget:0x0\nSelector:(null)", "Name:Close\nTarget:0x0\nSelector:(null)"]))
        XCTAssertNil(ReplyAction.match(in: ["Name:Replyer\nTarget:0x0\nSelector:(null)"]))     // chỉ khớp cả từ
        XCTAssertNil(ReplyAction.match(in: ["Reply"]))                                           // không phải hành động tùy chỉnh
        XCTAssertNil(ReplyAction.match(in: []))
    }

    func testDisplayName() {
        XCTAssertEqual(ReplyAction.displayName(reply), "Reply")
        XCTAssertEqual(ReplyAction.displayName("AXPress"), "AXPress")
    }

    // MARK: Store
    func testReceiveMarksReplyCapability() {
        let s = NotificationStore()
        s.receive(RawNotification(id: "a", appName: "Telegram", title: "t", subtitle: "", body: "b", replyAction: reply))
        s.receive(RawNotification(id: "b", appName: "Zalo", title: "t", subtitle: "", body: "b"))
        XCTAssertEqual(s.items.first { $0.id == "a" }?.canReply, true)
        XCTAssertEqual(s.items.first { $0.id == "b" }?.canReply, false)
    }

    func testReplyTrimsTextAndRejectsEmpty() async {
        let s = NotificationStore()
        var sent: [(String, String)] = []
        s.replier = { id, text in sent.append((id, text)); return .sent }
        let item = NotifItem(id: "k", appName: "Telegram", title: "t", subtitle: "", body: "", date: .now, canReply: true)
        let empty = await s.reply(to: item, text: "  \n ")
        XCTAssertEqual(empty, .failed("Chưa nhập nội dung")); XCTAssertTrue(sent.isEmpty)
        let ok = await s.reply(to: item, text: "  xin chào \n")
        XCTAssertEqual(ok, .sent)
        XCTAssertEqual(sent.count, 1); XCTAssertEqual(sent[0].0, "k"); XCTAssertEqual(sent[0].1, "xin chào")
    }

    func testReplyPropagatesExpired() async {
        let s = NotificationStore()
        s.replier = { _, _ in .expired }
        let item = NotifItem(id: "k", appName: "A", title: "t", subtitle: "", body: "", date: .now, canReply: true)
        let r = await s.reply(to: item, text: "hi")
        XCTAssertEqual(r, .expired)
    }

    // MARK: Giữ đảo khi soạn
    func testReplyHoldKeepsIslandOpenUntilReleased() async {
        let m = IslandModel(pages: [DemoActivity(id: "p0", title: "0", detail: "")])
        m.timing = { IslandTiming(hoverEnabled: true, openDelay: 0, closeDelay: 0.02, transient: 1) }
        let item = NotifItem(id: "z", appName: "Messages", title: "Lan", subtitle: "", body: "hi", date: .now, canReply: true)
        var holdEvents: [Bool] = []
        m.onReplyHoldChange = { holdEvents.append($0) }
        m.presentExpanded(NotificationActivity(item: item), for: 0.05)
        m.setReplyHold(true)
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(m.phase, .expanded)               // đang soạn: không thu, dù hết hạn và không hover
        XCTAssertEqual(m.expandedActivity?.id, "notif.current")
        m.setReplyHold(false)
        try? await Task.sleep(for: .milliseconds(2300))  // finishExpanded kiểm tra lại mỗi giây
        XCTAssertEqual(m.phase, .closed)
        XCTAssertEqual(holdEvents, [true, false])
    }

    func testReplyRowOnlyWhenBothCapableAndHandlerSet() {
        let item = NotifItem(id: "z", appName: "Messages", title: "Lan", subtitle: "", body: "hi", date: .now, canReply: true)
        let a = NotificationActivity(item: item)
        XCTAssertFalse(a.canReply)                                   // có nút nhưng chưa gắn bộ gửi
        let h0 = a.expandedSize.height
        a.onReply = { _ in .sent }
        XCTAssertTrue(a.canReply)
        XCTAssertGreaterThan(a.expandedSize.height, h0)              // có hàng trả lời thì cao hơn
        let plain = NotificationActivity(item: NotifItem(id: "q", appName: "Zalo", title: "", subtitle: "", body: "", date: .now))
        plain.onReply = { _ in .sent }
        XCTAssertFalse(plain.canReply)                               // app không khai báo "Trả lời": không hiện hàng trả lời
    }
}

final class CloseActionTests: XCTestCase {
    func testMatchesCloseOnly() {
        let close = "Name:Close\nTarget:0x0\nSelector:(null)"
        XCTAssertEqual(CloseAction.match(in: ["AXPress", "Name:Show Details\nTarget:0x0\nSelector:(null)", close]), close)
        XCTAssertNotNil(CloseAction.match(in: ["Name:Đóng\nTarget:0x0\nSelector:(null)"]))
        XCTAssertNotNil(CloseAction.match(in: ["Name:关闭\nTarget:0x0\nSelector:(null)"]))
    }

    func testDoesNotMatchClearAllOrOthers() {
        // "Clear All" xóa cả nhóm (có thể gồm thông báo chưa hiện ở notch): tuyệt đối không dùng.
        XCTAssertNil(CloseAction.match(in: ["AXPress", "Name:Show Details\nTarget:0x0\nSelector:(null)", "Name:Clear All\nTarget:0x0\nSelector:(null)"]))
        XCTAssertNil(CloseAction.match(in: ["Name:Closer\nTarget:0x0\nSelector:(null)"]))
        XCTAssertNil(CloseAction.match(in: ["Close"]))
        XCTAssertNil(CloseAction.match(in: []))
    }
}

final class BannerAvatarTests: XCTestCase {
    private func solid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, size: Int = 40) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size))
        img.lockFocus(); NSColor(red: r, green: g, blue: b, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: size, height: size).fill(); img.unlockFocus()
        return img
    }

    func testMessagingAppDetection() {
        for name in ["Messages", "Tin nhắn", "Telegram", "Zalo", "Discord", "WhatsApp", "Slack", "Signal", "LINE"] {
            XCTAssertTrue(BannerAvatar.isMessagingApp(name), name)
        }
        for name in ["Calendar", "Mail", "ChatGPT", "Shopee", "Pipeline", "Thông báo", ""] {
            XCTAssertFalse(BannerAvatar.isMessagingApp(name), name)      // "Line" chỉ khớp nguyên tên, không khớp "Pipeline"
        }
    }

    func testIconRectIsCenteredAndLeftAligned() {
        let r = BannerAvatar.iconRect(bannerSize: CGSize(width: 344, height: 77))
        XCTAssertEqual(r.width, 36); XCTAssertEqual(r.midY, 38.5, accuracy: 0.6); XCTAssertLessThan(r.maxX, 58)   // trước chỗ chữ (x≈58)
        XCTAssertGreaterThanOrEqual(BannerAvatar.iconRect(bannerSize: CGSize(width: 344, height: 20)).minY, 0)
    }

    func testSameIconIsDetectedAndDifferentAvatarIsKept() {
        let red = solid(0.9, 0.1, 0.1), alsoRed = solid(0.88, 0.12, 0.1), blue = solid(0.1, 0.2, 0.9)
        XCTAssertTrue(BannerAvatar.looksLikeAppIcon(captured: alsoRed, appIcon: red))
        XCTAssertFalse(BannerAvatar.looksLikeAppIcon(captured: blue, appIcon: red))
        XCTAssertFalse(BannerAvatar.looksLikeAppIcon(captured: blue, appIcon: nil))      // chưa biết logo app: giữ ảnh chụp
    }

    func testBlankImageIsRejected() {
        let flat = solid(0.12, 0.12, 0.12).cgImage(forProposedRect: nil, context: nil, hints: nil)!
        XCTAssertTrue(BannerAvatar.isBlank(flat))
        let img = NSImage(size: NSSize(width: 40, height: 40))
        img.lockFocus(); NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 20, height: 40).fill(); NSColor.black.setFill(); NSRect(x: 20, y: 0, width: 20, height: 40).fill(); img.unlockFocus()
        XCTAssertFalse(BannerAvatar.isBlank(img.cgImage(forProposedRect: nil, context: nil, hints: nil)!))
    }

    func testCircularAvatarIsTransparentAtCornersAndOpaqueAtCenter() {
        let c = BannerAvatar.circular(solid(0.9, 0.2, 0.2, size: 100))!
        let cg = c.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        XCTAssertEqual(cg.width, 72); XCTAssertEqual(cg.height, 72)
        func alpha(_ x: Int, _ y: Int) -> UInt8 {
            var px = [UInt8](repeating: 0, count: 4)
            let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(cg, in: CGRect(x: -x, y: -(71 - y), width: 72, height: 72))
            return px[3]
        }
        XCTAssertEqual(alpha(0, 0), 0); XCTAssertEqual(alpha(71, 71), 0)       // góc trong suốt
        XCTAssertEqual(alpha(36, 36), 255)                                      // tâm đặc
    }

    @MainActor func testStoreKeepsAvatarOnlyWhenItDiffersFromAppLogo() {
        let s = NotificationStore()
        let avatar = solid(0.1, 0.8, 0.3)
        s.receive(RawNotification(id: "a", appName: "ZZ Unknown Chat App", title: "Lan", subtitle: "", body: "hi", avatar: avatar))
        XCTAssertNotNil(s.items.first?.avatar)                     // không tra được logo app: giữ avatar
        s.receive(RawNotification(id: "b", appName: "Zalo", title: "Lan", subtitle: "", body: "hi"))
        XCTAssertNil(s.items.first { $0.id == "b" }?.avatar)       // không có avatar: dùng logo
    }
}


final class WidgetFilterTests: XCTestCase {
    func testWidgetIdentifiersAreRecognised() {
        XCTAssertTrue(BannerMatcher.isWidgetIdentifier("widget-local:com.apple.iCal:com.apple.iCal.CalendarWidgetExtension:com.apple.CalendarWidget.CalendarUpNextWidget"))
        XCTAssertTrue(BannerMatcher.isWidgetIdentifier("widgets-overlay-view"))
        XCTAssertTrue(BannerMatcher.isWidgetIdentifier("Widget-Local:x"))
    }

    func testRealNotificationIdentifiersAreNotWidgets() {
        for id in ["83AFDDD2-0DF6-4A2B-AA5C-0AA5C0D783A4", "1883369245380307372", "stories.f:0x6108568a74a4bcf", "mp_v3_task_1204316_execution_501374", "title", "body"] {
            XCTAssertFalse(BannerMatcher.isWidgetIdentifier(id), id)
        }
        XCTAssertFalse(BannerMatcher.isWidgetIdentifier(nil)); XCTAssertFalse(BannerMatcher.isWidgetIdentifier(""))
    }
}

final class PollIntervalTests: XCTestCase {
    func testPollingGetsSparserAfterTheFirstSeconds() {
        let t0 = Date(timeIntervalSince1970: 1000)
        let fast = t0.addingTimeInterval(2), burst = t0.addingTimeInterval(14)
        XCTAssertEqual(NotificationReader.pollInterval(now: t0.addingTimeInterval(0.5), fastUntil: fast, burstUntil: burst), 0)          // vừa có banner: dồn dập
        XCTAssertEqual(NotificationReader.pollInterval(now: t0.addingTimeInterval(5), fastUntil: fast, burstUntil: burst), 0.15)         // đang giữ: thưa
        XCTAssertEqual(NotificationReader.pollInterval(now: t0.addingTimeInterval(30), fastUntil: fast, burstUntil: burst), 0.35)        // rảnh: thưa nhất
    }

    func testAxQueriesPerNotificationDropByMoreThanThreefold() {
        // timer chạy mỗi 30ms; số lần HỎI AX thực tế = số tick vượt cổng. Cũ: 14s/30ms ≈ 466. Mới: 2s/30ms + 12s/150ms ≈ 66 + 80.
        let old = 14.0 / 0.03
        let new = NotificationReader.fastWindow / 0.03 + (14 - NotificationReader.fastWindow) / NotificationReader.holdInterval
        XCTAssertGreaterThan(old / new, 3)
    }
}

final class FastHideTests: XCTestCase {
    func testDoesNotSpeculativelyHideRightAfterAClick() {
        XCTAssertFalse(NotificationReader.shouldSpeculativelyHide(secondsSinceClick: 0.2))     // vừa bấm đồng hồ: là mở panel
        XCTAssertFalse(NotificationReader.shouldSpeculativelyHide(secondsSinceClick: 0.79))
        XCTAssertTrue(NotificationReader.shouldSpeculativelyHide(secondsSinceClick: 0.9))
        XCTAssertTrue(NotificationReader.shouldSpeculativelyHide(secondsSinceClick: 600))      // banner tới khi không đụng chuột
    }
}
