import AppKit
import ApplicationServices

/// Trả lời thông báo ngay từ notch: dùng hành động "Trả lời" mà chính app khai báo cho banner (Tin nhắn, Telegram...),
/// nhập chữ vào ô trả lời của banner (đang nằm ngoài màn hình) rồi bấm Gửi. Không dùng API riêng của từng app.
/// App không khai báo hành động này thì KHÔNG trả lời được ở đây (Windify không tự gõ vào app khác).
extension NotificationReader {
    /// Trả lời banner `key` bằng `text`. Chạy trên hàng đợi nền; `completion` gọi trên cùng hàng đợi đó.
    /// Không bao giờ ghi nội dung trả lời ra log.
    func reply(key: String, text: String, completion: @escaping @Sendable (ReplyOutcome) -> Void) {
        queue.async { completion(self.performReply(key: key, text: text)) }
    }

    private func performReply(key: String, text: String) -> ReplyOutcome {
        guard AXIsProcessTrusted() else { return .failed("Chưa có quyền Trợ năng") }
        guard let banner = locateBanner(key: key) else { Debug.log("trả lời: banner đã hết hạn"); return .expired }
        guard let action = ReplyAction.match(in: actionNames(banner)) else { return .failed("Thông báo này không có nút trả lời") }

        // Hành động có thể kéo focus sang Notification Center: nhớ app đang gõ để trả lại.
        let front = NSWorkspace.shared.frontmostApplication
        defer {
            if let front, NSWorkspace.shared.frontmostApplication?.processIdentifier != front.processIdentifier {
                front.activate()
            }
        }
        guard AXUIElementPerformAction(banner, action as CFString) == .success else { Debug.log("trả lời: hành động bị từ chối"); return .failed("macOS từ chối hành động trả lời") }

        // Ô trả lời hiện ra sau một nhịp: chờ tối đa 2 giây.
        var field: AXUIElement?
        for _ in 0..<40 {
            field = locateBanner(key: key).flatMap { firstElement(in: $0, roles: ["AXTextField", "AXTextArea"]) } ?? firstFieldInNCWindows()
            if field != nil { break }
            usleep(50_000)
        }
        guard let field else { Debug.log("trả lời: không thấy ô nhập"); return .failed("Không thấy ô trả lời của banner") }
        guard AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString) == .success,
              (attr(field, kAXValueAttribute) as? String) == text else { Debug.log("trả lời: không ghi được chữ"); return .failed("Không nhập được chữ vào ô trả lời") }

        // Gửi: nút "Send/Gửi" gần ô nhập; không có thì xác nhận ô nhập (Return).
        let root = locateBanner(key: key) ?? banner
        if let send = firstButton(in: root, matching: Self.sendNames) ?? firstButton(in: ncRoot(), matching: Self.sendNames) {
            guard AXUIElementPerformAction(send, kAXPressAction as CFString) == .success else { return .failed("Không bấm được nút Gửi") }
        } else if AXUIElementPerformAction(field, kAXConfirmAction as CFString) != .success {
            return .failed("Không tìm thấy nút Gửi")
        }
        Debug.log("trả lời: đã gửi")
        live[key] = nil
        return .sent
    }

    // MARK: Đóng banner (xóa khỏi thanh bên)
    /// Đóng banner `key` bằng hành động "Đóng" của macOS: thông báo biến mất hẳn, không nằm lại trong Trung tâm thông báo.
    /// Banner đã hết hạn thì không làm gì (sẽ được xóa lần tới khi người dùng mở Trung tâm thông báo).
    func closeBanner(key: String) {
        guard clearSidebar(), let el = live[key], attr(el, kAXRoleAttribute) as? String != nil,
              let action = CloseAction.match(in: actionNames(el)) else { return }
        if AXUIElementPerformAction(el, action as CFString) == .success {
            live[key] = nil; shown.remove(key)
            Debug.log("thông báo: đã đóng banner (xóa khỏi thanh bên)")
            // Hết banner: cửa sổ NC sắp biến mất khỏi cây AX (và nếu nó còn nằm ở (-3000,-3000) thì kẹt ở đó mãi, panel và banner sau đó vô hình).
            // Chỉ còn lúc này mới dời được: thả giữ-ẩn và trả nó về (0,0) NGAY sau khi đóng (banner đã đang thu vào).
            if live.isEmpty {
                policy.release(); restoreWindowsAfterClose()
                burstUntil = min(burstUntil, Date().addingTimeInterval(1))     // banner đã đóng, cửa sổ đã trả: hết cần hỏi dồn dập (trước đây hỏi tiếp ~14s)
            }
        }
    }

    func restoreWindowsAfterClose() {
        guard let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { return }
        let app = AXUIElementCreateApplication(nc.processIdentifier)
        for w in ncWindows(app) where position(w) != .zero { setPosition(w, .zero) }
        offscreen = false
    }

    /// Đảo đã thu lại: đóng mọi banner còn sống đã hiện ở notch (gồm cả banner có nút trả lời).
    func dismissShownBanners() {
        queue.async { for key in Array(self.live.keys) where self.shown.contains(key) { self.closeBanner(key: key) } }
    }

    static let sendNames = ["send", "gửi", "senden", "envoyer", "enviar", "invia", "发送", "發送", "送信", "보내기"]

    // MARK: Tìm phần tử
    /// Phần tử banner còn sống (còn đọc được thuộc tính). Mất tham chiếu thì quét lại các cửa sổ NC tìm nhóm có cùng khóa.
    private func locateBanner(key: String) -> AXUIElement? {
        if let el = live[key], attr(el, kAXRoleAttribute) as? String != nil { return el }
        live[key] = nil
        guard let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { return nil }
        let app = AXUIElementCreateApplication(nc.processIdentifier)
        for w in ncWindows(app) {
            var groups: [AXUIElement] = []
            bannerGroups(w, depth: 0, out: &groups)
            for g in groups {
                guard let id = attr(g, "AXIdentifier") as? String else { continue }
                let k = BannerMatcher.dedupeKey(id: id, title: find(g, id: "title") ?? "", subtitle: find(g, id: "subtitle") ?? "", body: find(g, id: "body") ?? "")
                if k == key { live[key] = g; return g }
            }
        }
        return nil
    }

    private func ncRoot() -> AXUIElement {
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first?.processIdentifier ?? 0
        return AXUIElementCreateApplication(pid)
    }

    private func firstFieldInNCWindows() -> AXUIElement? {
        firstElement(in: ncRoot(), roles: ["AXTextField", "AXTextArea"])
    }

    func firstElement(in el: AXUIElement, roles: Set<String>, depth: Int = 0) -> AXUIElement? {
        if let r = attr(el, kAXRoleAttribute) as? String, roles.contains(r) { return el }
        if depth > 12 { return nil }
        for k in attr(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let f = firstElement(in: k, roles: roles, depth: depth + 1) { return f } }
        return nil
    }

    func firstButton(in el: AXUIElement, matching names: [String], depth: Int = 0) -> AXUIElement? {
        if (attr(el, kAXRoleAttribute) as? String) == "AXButton" {
            let label = [kAXTitleAttribute, kAXDescriptionAttribute, "AXIdentifier"].compactMap { attr(el, $0) as? String }.joined(separator: " ").lowercased()
            if names.contains(where: { label == $0 || label.hasPrefix($0) || label.contains(" \($0)") }) { return el }
        }
        if depth > 12 { return nil }
        for k in attr(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let b = firstButton(in: k, matching: names, depth: depth + 1) { return b } }
        return nil
    }
}
