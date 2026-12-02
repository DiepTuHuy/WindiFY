import AppKit
import ApplicationServices

/// Thông báo thô đọc từ banner của Notification Center.
struct RawNotification: Equatable, Sendable {
    var id: String
    var appName: String
    var title: String
    var subtitle: String
    var body: String
    /// Tên đầy đủ của hành động "Trả lời" mà app khai báo cho banner (nil = banner không cho trả lời tại chỗ).
    var replyAction: String? = nil
    /// Ô biểu tượng của banner (avatar người gửi) chụp từ cửa sổ banner; nil nếu không phải app nhắn tin / chưa có quyền Ghi màn hình.
    var avatar: NSImage? = nil
}

/// Nhận ra hành động "Trả lời" trong danh sách AXAction của banner. Tên hành động có dạng "Name:Reply\nTarget:0x0\nSelector:(null)".
enum ReplyAction {
    static let keywords = ["reply", "trả lời", "antworten", "répondre", "responder", "rispondi", "回复", "回覆", "返信", "답장"]

    /// Phần tên (giữa "Name:" và xuống dòng) của một chuỗi hành động.
    static func displayName(_ action: String) -> String {
        guard action.hasPrefix("Name:") else { return action }
        return String(action.dropFirst(5).prefix { $0 != "\n" })
    }

    /// Trả lại CHÍNH XÁC chuỗi hành động đầy đủ (phải truyền nguyên chuỗi này khi thực hiện hành động).
    static func match(in actions: [String]) -> String? {
        actions.first { a in
            guard a.hasPrefix("Name:") else { return false }
            let name = displayName(a).lowercased().trimmingCharacters(in: .whitespaces)
            // "Reply All" cũng là trả lời; "Reply" trong ngôn ngữ khác đã nằm trong danh sách từ khóa.
            return keywords.contains { name == $0 || name.hasPrefix($0 + " ") }
        }
    }
}

/// Hành động "Đóng" của banner/thông báo (đóng một thông báo duy nhất: khác "Clear All" xóa cả nhóm). Đã thử: đóng banner còn sống
/// bằng hành động này thì thông báo cũng biến mất khỏi danh sách trong Trung tâm thông báo.
enum CloseAction {
    static let keywords = ["close", "đóng", "schließen", "fermer", "cerrar", "chiudi", "关闭", "關閉", "閉じる", "닫기"]

    static func match(in actions: [String]) -> String? {
        actions.first { a in
            guard a.hasPrefix("Name:") else { return false }
            return keywords.contains(ReplyAction.displayName(a).lowercased().trimmingCharacters(in: .whitespaces))
        }
    }
}

/// Kết quả của một lần trả lời qua banner.
enum ReplyOutcome: Equatable, Sendable {
    case sent
    /// Banner không còn (hết hạn / đã bị đóng): không trả lời tại chỗ được nữa.
    case expired
    case failed(String)
}

/// Khi nào phải giữ cửa sổ Notification Center ngoài màn hình. Giữ trong một khoảng sau banner MỚI nhất,
/// hết khoảng đó thì trả về (0,0) để người dùng vẫn mở được Trung tâm thông báo bình thường.
struct BannerHidePolicy: Equatable {
    var hold: TimeInterval = 12
    private(set) var hideUntil = Date.distantPast

    mutating func sawNewBanner(at now: Date) { hideUntil = now.addingTimeInterval(hold) }
    func shouldHide(at now: Date) -> Bool { now < hideUntil }
    /// Người dùng mở Trung tâm thông báo: thả ngay, không giữ nó ngoài màn hình nữa.
    mutating func release() { hideUntil = .distantPast }
}

enum BannerText {
    /// `AXDescription` của nhóm banner có dạng "Tên app, tiêu đề, nội dung...": lấy phần đầu làm tên app.
    static func appName(fromDescription d: String) -> String {
        let first = d.components(separatedBy: ", ").first?.trimmingCharacters(in: .whitespaces) ?? ""
        return first.isEmpty ? "Thông báo" : first
    }
}

enum BannerMatcher {
    /// Một nhóm AX là banner/thông báo khi có định danh + mô tả và chứa tiêu đề hoặc nội dung.
    /// KHÔNG đòi định danh dạng UUID: ChatGPT dùng 32 ký tự hex, Gmail dùng số, Health dùng "BedtimeReminderIdentifier_...".
    static func isBanner(id: String?, description: String?, hasTitle: Bool, hasBody: Bool) -> Bool {
        guard let id, !id.isEmpty, let description, !description.isEmpty else { return false }
        return hasTitle || hasBody
    }

    /// Phần tử thuộc widget của Trung tâm thông báo (định danh dạng "widget-local:com.apple.iCal...", "widgets-overlay-view"): không bao giờ là thông báo.
    static func isWidgetIdentifier(_ id: String?) -> Bool { id?.lowercased().hasPrefix("widget") == true }

    /// Khóa chống trùng: định danh có thể được app dùng lại cho thông báo khác, nên gộp cả chữ.
    static func dedupeKey(id: String, title: String, subtitle: String, body: String) -> String { "\(id)|\(title)|\(subtitle)|\(body)" }
}

enum AccessibilityPermission {
    static var isTrusted: Bool { AXIsProcessTrusted() }
    /// Chỉ gọi khi người dùng bấm nút: hiện hộp thoại và mở System Settings.
    static func requestPrompt() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }
}

/// Luồng riêng có run loop để nhận sự kiện AXObserver nhanh, không phụ thuộc main thread.
final class AXRunLoopThread: Thread, @unchecked Sendable {
    static let shared: AXRunLoopThread = {
        let t = AXRunLoopThread()
        t.name = "windify.ax-runloop"; t.qualityOfService = .userInteractive
        t.start()
        t.ready.wait()
        return t
    }()
    private let ready = DispatchSemaphore(value: 0)
    private(set) var loop: CFRunLoop = CFRunLoopGetMain()
    override func main() {
        loop = CFRunLoopGetCurrent()
        // Run loop không có nguồn nào thì thoát ngay: giữ sống bằng một timer rất thưa.
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + 3600, 3600, 0, 0) { _ in }
        CFRunLoopAddTimer(loop, timer, .defaultMode)
        ready.signal()
        CFRunLoopRun()
    }
}

/// Đọc banner thông báo bằng Accessibility và giữ banner gốc ngoài màn hình (đã kiểm chứng ở spike S4/S5, xem ARCHITECTURE.md mục 10).
/// Chạy trên hàng đợi nền: gọi AX sang tiến trình khác có thể chặn, không được làm đứng main thread.
final class NotificationReader: @unchecked Sendable {
    let queue = DispatchQueue(label: "windify.notifications", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private var observer: AXObserver?
    private var observedPID: pid_t = 0
    private var seen: [String: Date] = [:]
    var policy = BannerHidePolicy()
    var burstUntil = Date.distantPast
    /// Trong `fastUntil` mới hỏi AX dồn dập 30ms/lần (lúc banner vừa hiện, cần dời nó ra ngoài ngay); phần còn lại của khoảng giữ (tới `burstUntil`) chỉ hỏi
    /// mỗi 150ms: cửa sổ đã nằm ngoài màn hình rồi, nên chậm hơn chỉ làm thông báo tiếp theo hiện trên notch trễ tối đa 150ms. Mỗi lần hỏi buộc tiến trình
    /// Notification Center dựng và trả cả cây trợ năng; 466 lần hỏi/14s cho MỖI thông báo làm nó nóng khi tin nhắn đến dồn dập.
    var fastUntil = Date.distantPast
    nonisolated static let fastInterval: TimeInterval = 0
    nonisolated static let holdInterval: TimeInterval = 0.15
    nonisolated static let idleInterval: TimeInterval = 0.35
    nonisolated static let fastWindow: TimeInterval = 2

    /// Khoảng chờ tối thiểu giữa hai lần hỏi AX: dồn dập ngay sau sự kiện, thưa dần khi đang giữ, thưa nhất lúc rảnh. Thuần hàm nên kiểm thử được.
    nonisolated static func pollInterval(now: Date, fastUntil: Date, burstUntil: Date) -> TimeInterval {
        now < fastUntil ? fastInterval : (now < burstUntil ? holdInterval : idleInterval)
    }
    private var timerInterval: TimeInterval = 0.03
    var offscreen = false
    var running = false
    private var onNew: (@Sendable (RawNotification) -> Void)?
    /// Phần tử AX của các banner đã thấy (khóa = dedupeKey), để trả lời sau đó. Chỉ dùng trên `queue`.
    var live: [String: AXUIElement] = [:]
    /// Khóa các thông báo ĐÃ hiện ở notch: để xóa khỏi thanh bên (Trung tâm thông báo). Chỉ dùng trên `queue`.
    var shown: Set<String> = []
    /// Có xóa thông báo khỏi thanh bên sau khi đã hiện ở notch không (cài đặt).
    var clearSidebar: () -> Bool = { UserDefaults.standard.bool(forKey: Preferences.Key.notificationsClearSidebar) }

    private let forceFallback = ProcessInfo.processInfo.environment["WINDIFY_FORCE_FALLBACK"] != nil
    private let offscreenPoint = CGPoint(x: -3000, y: -3000)

    func start(onNew: @escaping @Sendable (RawNotification) -> Void) {
        queue.async {
            guard !self.running else { return }
            self.running = true
            self.onNew = onNew
            self.restoreWindows()      // phòng lần chạy trước bị dừng đột ngột khi đang giữ banner ngoài màn hình (chưa thấy cửa sổ thì thử lại ở các vòng sau)
            self.offscreen = true
            let t = DispatchSource.makeTimerSource(queue: self.queue)
            t.schedule(deadline: .now(), repeating: .milliseconds(30))
            t.setEventHandler { [weak self] in self?.timerFired() }
            t.resume()
            self.timer = t
        }
    }

    func stop() {
        queue.sync {
            running = false
            timer?.cancel(); timer = nil
            restoreWindows()
            detachObserver()
        }
    }

    /// Trả Notification Center về chỗ cũ ngay (dùng cho nút "Khôi phục" và khi thoát).
    func restoreNow() { queue.sync { restoreWindows() } }

    // MARK: Vòng lặp
    /// Timer đổi nhịp theo trạng thái (30ms ngay sau sự kiện, 150ms khi giữ, 350ms lúc rảnh) thay vì chạy 30ms vĩnh viễn rồi bỏ qua gần hết:
    /// lúc rảnh trước đây vẫn thức dậy 33 lần/giây (đo: ~155 lần ngắt/giây cho cả tiến trình).
    private func timerFired() {
        tick()
        let want = max(0.03, Self.pollInterval(now: Date(), fastUntil: fastUntil, burstUntil: burstUntil))
        guard want != timerInterval, let t = timer else { return }
        timerInterval = want
        t.schedule(deadline: .now() + want, repeating: want, leeway: .milliseconds(Int(want * 150)))
    }

    private var cachedNC: (pid: pid_t, app: AXUIElement)?

    /// Phần tử AX của app Notification Center (nhớ lại; chỉ tìm lại khi tiến trình đổi/khởi động lại).
    private func ncApp() -> (pid: pid_t, app: AXUIElement)? {
        if let c = cachedNC, let a = NSRunningApplication(processIdentifier: c.pid), !a.isTerminated { return c }
        guard let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { cachedNC = nil; return nil }
        cachedNC = (nc.processIdentifier, AXUIElementCreateApplication(nc.processIdentifier))
        return cachedNC
    }

    private func tick() {
        guard running else { return }
        let now = Date()
        guard AXIsProcessTrusted(), let nc = ncApp() else { return }
        let appEl = nc.app
        attachObserver(pid: nc.pid, app: appEl)

        let windows = ncWindows(appEl)
        var groups: [AXUIElement] = []
        for w in windows { bannerGroups(w, depth: 0, out: &groups) }
        // Trung tâm thông báo (người dùng bấm đồng hồ) dùng chung cửa sổ với banner và chứa cả chục thông báo cũ.
        // Nhận ra bằng nút "Edit Widgets" / nhóm AXNotificationListItems (banner thật không có). Khi đó: không coi là thông báo mới,
        // và trả cửa sổ về (0,0) ngay để panel hiện được.
        if windows.contains(where: { isNotificationCenterPanel($0) }) {
            for g in groups {
                if let id = attr(g, "AXIdentifier") as? String {
                    seen[BannerMatcher.dedupeKey(id: id, title: find(g, id: "title") ?? "", subtitle: find(g, id: "subtitle") ?? "", body: find(g, id: "body") ?? "")] = now
                }
            }
            // Thanh bên đang mở: xóa những thông báo đã hiện ở notch (banner hết hạn trước khi kịp đóng, hoặc có nút trả lời).
            if clearSidebar() {
                for g in groups {
                    guard let id = attr(g, "AXIdentifier") as? String else { continue }
                    let k = BannerMatcher.dedupeKey(id: id, title: find(g, id: "title") ?? "", subtitle: find(g, id: "subtitle") ?? "", body: find(g, id: "body") ?? "")
                    if shown.contains(k), let a = CloseAction.match(in: actionNames(g)), AXUIElementPerformAction(g, a as CFString) == .success {
                        shown.remove(k); live[k] = nil
                        Debug.log("thông báo: đã xóa khỏi thanh bên (panel đang mở)")
                    }
                }
            }
            policy.release()
            if offscreen { restoreWindows() }
            return
        }
        for g in groups {
            guard let id = attr(g, "AXIdentifier") as? String else { continue }
            let title = find(g, id: "title") ?? "", subtitle = find(g, id: "subtitle") ?? "", body = find(g, id: "body") ?? ""
            let key = BannerMatcher.dedupeKey(id: id, title: title, subtitle: subtitle, body: body)
            guard seen[key] == nil else { continue }
            seen[key] = now
            policy.sawNewBanner(at: now)
            burstUntil = now.addingTimeInterval(14); fastUntil = now.addingTimeInterval(Self.fastWindow)
            let desc = attr(g, kAXDescriptionAttribute) as? String ?? ""
            let reply = ReplyAction.match(in: actionNames(g))
            live[key] = g
            let appName = BannerText.appName(fromDescription: desc)
            var avatar: NSImage?
            if UserDefaults.standard.bool(forKey: Preferences.Key.notificationsAvatars), BannerAvatar.isMessagingApp(appName), CGPreflightScreenCaptureAccess() {
                // Đẩy banner gốc ra ngoài màn hình TRƯỚC khi chụp (chụp mất tới ~0,4s, không để người dùng thấy banner gốc trong lúc đó).
                for w in windows where position(w) != offscreenPoint { setPosition(w, offscreenPoint) }
                offscreen = true
                avatar = captureAvatar(of: g)
                Debug.log("avatar: \(appName) -> \(avatar != nil ? "chụp được ô biểu tượng" : "không chụp được (thiếu quyền Ghi màn hình hoặc ảnh trống)")")
            }
            let raw = RawNotification(id: key, appName: appName, title: title, subtitle: subtitle, body: body, replyAction: reply, avatar: avatar)
            // Chỉ ghi TÊN các hành động (Show Details, Reply, Close...), không ghi nội dung thông báo: để biết app nào cho trả lời tại chỗ.
            Debug.log("thông báo: \(raw.appName) | hành động: \(actionNames(g).map(ReplyAction.displayName)) | \(reply != nil ? "CÓ nút trả lời" : "không có nút trả lời")")
            onNew?(raw)
            shown.insert(key)
            // Banner không cho trả lời: hiện xong ở notch là đóng luôn (sau nửa giây) để không nằm lại trong thanh bên.
            // Banner có nút trả lời phải còn sống để trả lời được: đóng khi đảo thu lại (`dismissShownBanners`).
            if reply == nil, clearSidebar() { queue.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.closeBanner(key: key) } }
        }
        // Dự phòng: có cửa sổ banner nhưng không nhận ra nhóm nào (app/nguồn dùng cấu trúc lạ, vd. thông báo từ iPhone).
        // Vẫn phải ẩn banner gốc nên đưa mọi chữ đọc được vào notch thay vì để mất thông báo, và ghi cấu trúc ra file để sửa bộ lọc.
        if groups.isEmpty || forceFallback, !windows.isEmpty {
            var texts: [String] = []
            for w in windows { collectTexts(w, depth: 0, into: &texts) }
            if !texts.isEmpty {
                let key = "fallback|" + texts.joined(separator: "|")
                if seen[key] == nil {
                    seen[key] = now
                    policy.sawNewBanner(at: now)
                    burstUntil = now.addingTimeInterval(14); fastUntil = now.addingTimeInterval(Self.fastWindow)
                    let raw = RawNotification(id: key, appName: "Thông báo", title: texts[0], subtitle: "",
                                              body: texts.dropFirst().joined(separator: " · "))
                    Debug.log("thông báo (dự phòng, cấu trúc lạ): \(texts.prefix(3))")
                    writeUnmatchedDump(windows)
                    onNew?(raw)
                }
            }
        }
        if seen.count > 300 {
            seen = seen.filter { now.timeIntervalSince($0.value) < 3600 }
            live = live.filter { seen[$0.key] != nil }
            shown = shown.filter { seen[$0] != nil }
        }
        if live.count > 30 { live.removeAll() }       // phần tử AX giữ tham chiếu sang tiến trình khác: không để dồn

        if policy.shouldHide(at: now) {
            for w in windows { if position(w) != offscreenPoint { setPosition(w, offscreenPoint) } }
            offscreen = true
        } else if offscreen {
            restoreWindows()
        }
    }

    /// Chờ banner trượt vào xong (khung đứng yên), rồi chụp ô avatar. Tối đa ~0,4s; chạy trên hàng đợi nền nên không chặn giao diện.
    /// Chụp xong mới báo thông báo mới, nên với app nhắn tin thông báo hiện trễ chừng 0,1–0,4s.
    private func captureAvatar(of banner: AXUIElement) -> NSImage? {
        guard CGPreflightScreenCaptureAccess() else { return nil }
        var last = rect(of: banner)
        for _ in 0..<10 {
            usleep(40_000)
            let now = rect(of: banner)
            if let a = last, let b = now, abs(a.minX - b.minX) < 0.5, abs(a.minY - b.minY) < 0.5 { break }
            last = now
        }
        guard let frame = last else { return nil }
        usleep(120_000)      // khung đứng yên rồi nhưng banner còn đang hiện dần (mờ/nảy): chờ thêm chút để ảnh chụp không bị nhòe
        return BannerAvatar.capture(groupFrame: frame) ?? BannerAvatar.capture(groupFrame: rect(of: banner) ?? frame)
    }

    func rect(of el: AXUIElement) -> CGRect? {
        guard let v = attr(el, "AXFrame") else { return nil }
        var r = CGRect.zero
        return AXValueGetValue(v as! AXValue, .cgRect, &r) ? r : nil
    }

    /// Trả cửa sổ Notification Center về (0,0). Cửa sổ này CHỈ có trong cây AX khi đang có banner/panel; hết banner nó biến mất khỏi AX nhưng
    /// vẫn nằm ở chỗ cũ (đã gặp: kẹt ở (-3000,-3000), panel và banner sau đó vô hình). Nên nếu lúc gọi chưa thấy cửa sổ nào thì GIỮ cờ `offscreen`
    /// để các vòng sau thử lại ngay khi nó xuất hiện (không "tin" rằng đã khôi phục).
    @discardableResult
    private func restoreWindows() -> Bool {
        guard AXIsProcessTrusted(),
              let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { return false }
        let appEl = AXUIElementCreateApplication(nc.processIdentifier)
        let windows = ncWindows(appEl)
        for w in windows where position(w) != .zero { setPosition(w, .zero) }
        offscreen = windows.isEmpty
        if !windows.isEmpty { Debug.log("thông báo: đã trả Notification Center về (0,0)") }
        return !windows.isEmpty
    }

    // MARK: AXObserver (đánh thức vòng lặp ngay khi cửa sổ NC được tạo / bị hệ thống dời)
    private func attachObserver(pid: pid_t, app: AXUIElement) {
        if observedPID != pid { detachObserver() }
        if observer == nil {
            var obs: AXObserver?
            let cb: AXObserverCallback = { _, _, _, refcon in
                guard let refcon else { return }
                Unmanaged<NotificationReader>.fromOpaque(refcon).takeUnretainedValue().poke()
            }
            guard AXObserverCreate(pid, cb, &obs) == .success, let obs else { return }
            observer = obs; observedPID = pid
            let me = Unmanaged.passUnretained(self).toOpaque()
            AXObserverAddNotification(obs, app, kAXWindowCreatedNotification as CFString, me)
            // Sự kiện tới trên luồng RIÊNG (không phải main: main đang bận vẽ animation của đảo thì callback trễ, banner kịp hiện ra rồi mới bị dời = chớp).
            CFRunLoopAddSource(AXRunLoopThread.shared.loop, AXObserverGetRunLoopSource(obs), .defaultMode)
            CFRunLoopWakeUp(AXRunLoopThread.shared.loop)
        }
        if let obs = observer {
            let me = Unmanaged.passUnretained(self).toOpaque()
            for w in ncWindows(app) { AXObserverAddNotification(obs, w, kAXMovedNotification as CFString, me) }
        }
    }

    private func detachObserver() {
        if let obs = observer { CFRunLoopRemoveSource(AXRunLoopThread.shared.loop, AXObserverGetRunLoopSource(obs), .defaultMode) }
        observer = nil; observedPID = 0
    }

    fileprivate func poke() {
        queue.async {
            self.fastHide()          // việc ĐẦU TIÊN: dời cửa sổ ra ngoài trước khi làm gì khác (đọc chữ, kiểm panel...)
            let n = Date(); self.burstUntil = n.addingTimeInterval(3); self.fastUntil = n.addingTimeInterval(Self.fastWindow)
            self.tick()
            self.timerInterval = 0.03; self.timer?.schedule(deadline: .now() + 0.03, repeating: .milliseconds(30))
        }
    }

    /// Đường nhanh khi cửa sổ Notification Center vừa được tạo / bị hệ thống đặt lại vị trí: dời ra ngoài màn hình NGAY, chưa cần biết là banner hay panel.
    /// Banner của macOS trượt vào trong ~0,25s nên dời trong ~30ms thì không thấy gì; trước đây phải đọc cả cây AX rồi mới dời nên banner kịp chớp một khung.
    /// Nếu hóa ra là panel (người dùng bấm đồng hồ / vuốt từ mép phải) thì `tick` thấy panel và trả cửa sổ về ngay.
    /// Bỏ qua khi người dùng vừa bấm chuột (đó là bấm mở panel): khỏi làm panel chậm hiện.
    private func fastHide() {
        guard running, AXIsProcessTrusted(), let nc = ncApp() else { return }
        let sinceClick = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        guard Self.shouldSpeculativelyHide(secondsSinceClick: sinceClick) else { return }
        var moved = false
        let windows = ncWindows(nc.app)
        for w in windows where position(w) != offscreenPoint { setPosition(w, offscreenPoint); moved = true }
        if !windows.isEmpty {
            offscreen = true
            // Giữ ẩn trong khoảng giữ kể cả khi cửa sổ ĐÃ đậu sẵn ngoài màn hình (sau khi đóng banner ta không trả nó về (0,0) nữa): nếu không, lần đọc AX đầu
            // chưa thấy chữ của banner mới sẽ khiến `tick` coi như hết giữ và trả cửa sổ về (0,0) = banner lộ ra. Nếu là panel thì tick sẽ thả.
            policy.sawNewBanner(at: Date())
            if moved { Debug.log("thông báo: dời nhanh cửa sổ NC ra ngoài (đường nhanh)") }
        }
    }

    /// Vừa bấm chuột trong 0,8s: đó là mở panel (bấm đồng hồ menu bar), không dời trước.
    nonisolated static func shouldSpeculativelyHide(secondsSinceClick: TimeInterval) -> Bool { secondsSinceClick > 0.8 }

    // MARK: Helper AX
    func actionNames(_ el: AXUIElement) -> [String] {
        var a: CFArray?
        guard AXUIElementCopyActionNames(el, &a) == .success else { return [] }
        return (a as? [String]) ?? []
    }
    func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
    }
    func position(_ w: AXUIElement) -> CGPoint? {
        guard let v = attr(w, kAXPositionAttribute) else { return nil }
        var p = CGPoint.zero
        AXValueGetValue(v as! AXValue, .cgPoint, &p)
        return p
    }
    func setPosition(_ w: AXUIElement, _ pt: CGPoint) {
        var p = pt
        if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) }
    }
    func ncWindows(_ app: AXUIElement) -> [AXUIElement] {
        (attr(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).filter { (attr($0, kAXTitleAttribute) as? String) == "Notification Center" }
    }
    func find(_ el: AXUIElement, id: String, depth: Int = 0) -> String? {
        if (attr(el, "AXIdentifier") as? String) == id { return attr(el, kAXValueAttribute) as? String }
        if depth > 9 { return nil }
        for k in attr(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let s = find(k, id: id, depth: depth + 1) { return s } }
        return nil
    }
    /// Mọi chuỗi chữ trong cây AX (theo thứ tự), tối đa 8. BỎ QUA widget (Lịch "No Events Today", Đồng hồ "00:38"...): sau khi mở khóa màn hình
    /// cửa sổ Notification Center chứa widget nhưng không có banner, và đường dự phòng đã coi chữ của widget là một "thông báo" (đã gặp).
    private func collectTexts(_ el: AXUIElement, depth: Int, into out: inout [String]) {
        if out.count >= 8 || depth > 10 { return }
        if BannerMatcher.isWidgetIdentifier(attr(el, "AXIdentifier") as? String) { return }
        if (attr(el, kAXRoleAttribute) as? String) == "AXStaticText" {
            let t = (attr(el, kAXValueAttribute) as? String) ?? (attr(el, kAXDescriptionAttribute) as? String) ?? ""
            let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { out.append(trimmed) }
        }
        for k in attr(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] { collectTexts(k, depth: depth + 1, into: &out) }
    }

    private func dumpTree(_ el: AXUIElement, depth: Int, into lines: inout [String]) {
        if lines.count > 300 || depth > 9 { return }
        let role = attr(el, kAXRoleAttribute) as? String ?? "?"
        let id = (attr(el, "AXIdentifier") as? String) ?? ""
        let desc = ((attr(el, kAXDescriptionAttribute) as? String) ?? "").prefix(60)
        let val = ((attr(el, kAXValueAttribute) as? String) ?? "").prefix(60)
        lines.append(String(repeating: "  ", count: depth) + "\(role) id=\(id) desc=\(desc) value=\(val)")
        for k in attr(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] { dumpTree(k, depth: depth + 1, into: &lines) }
    }

    /// Ghi cây AX của banner không nhận ra vào ~/Library/Application Support/Windify/last-unmatched-banner.txt (chứa chữ của thông báo, chỉ nằm trên máy này).
    private func writeUnmatchedDump(_ windows: [AXUIElement]) {
        var lines: [String] = ["# \(Date())"]
        for w in windows { dumpTree(w, depth: 0, into: &lines) }
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("Windify") else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("last-unmatched-banner.txt"), atomically: true, encoding: .utf8)
    }

    private func isNotificationCenterPanel(_ el: AXUIElement, depth: Int = 0) -> Bool {
        let id = attr(el, "AXIdentifier") as? String
        if id == "widget-editor-button" || id == "AXNotificationListItems" { return true }
        if depth > 6 { return false }
        for k in attr(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] where isNotificationCenterPanel(k, depth: depth + 1) { return true }
        return false
    }

    /// Nhóm banner (xem BannerMatcher).
    func bannerGroups(_ el: AXUIElement, depth: Int, out: inout [AXUIElement]) {
        if BannerMatcher.isBanner(id: attr(el, "AXIdentifier") as? String, description: attr(el, kAXDescriptionAttribute) as? String,
                                  hasTitle: find(el, id: "title") != nil, hasBody: find(el, id: "body") != nil) { out.append(el); return }
        if depth > 9 { return }
        for k in attr(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] { bannerGroups(k, depth: depth + 1, out: &out) }
    }
}
