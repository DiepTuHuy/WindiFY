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
