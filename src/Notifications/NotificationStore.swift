import AppKit
import Observation

struct NotifItem: Identifiable, Equatable {
    let id: String
    var appName: String
    var title: String
    var subtitle: String
    var body: String
    var date: Date

    /// Dòng tiêu đề gộp tiêu đề + phụ đề.
    var headline: String { subtitle.isEmpty ? title : (title.isEmpty ? subtitle : "\(title) · \(subtitle)") }
}

/// Lịch sử thông báo gần đây (chỉ giữ trong bộ nhớ, không ghi đĩa vì có thể chứa tin nhắn riêng tư) + cầu nối tới đọc banner.
@MainActor @Observable
final class NotificationStore {
    private(set) var items: [NotifItem] = []
    private(set) var trusted = AccessibilityPermission.isTrusted
    static let maxItems = 30

    @ObservationIgnored var onNew: ((NotifItem) -> Void)?
    @ObservationIgnored private let reader = NotificationReader()
    @ObservationIgnored private var started = false
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var signalSources: [DispatchSourceSignal] = []
    @ObservationIgnored var enabled: () -> Bool = { UserDefaults.standard.bool(forKey: Preferences.Key.notificationsEnabled) }

    /// Bật đọc khi đã có quyền Accessibility; nếu chưa thì chờ (kiểm tra mỗi 2 giây) chứ KHÔNG tự hiện hộp thoại xin quyền.
    func start() {
        // Bị kill (SIGTERM/SIGINT) khi đang giữ banner ngoài màn hình thì phải trả Notification Center về chỗ cũ trước khi thoát.
        if signalSources.isEmpty {
            for sig in [SIGTERM, SIGINT] {
                signal(sig, SIG_IGN)
                let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
                src.setEventHandler { [reader] in reader.restoreNow(); FocusMonitor.terminateChildren(); MediaRemoteAdapter.terminateStream(); exit(0) }
                src.resume()
                signalSources.append(src)
            }
        }
        watcher?.cancel()
        watcher = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.refreshState()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        refreshState()
    }

    func stop() {
        watcher?.cancel()
        if started { reader.stop(); started = false }
    }

    private func refreshState() {
        trusted = AccessibilityPermission.isTrusted
        let want = trusted && enabled()
        if want, !started {
            started = true
            AppIconResolver.shared.prepare()
            reader.start { [weak self] raw in Task { @MainActor in self?.receive(raw) } }
            Debug.log("thông báo: bắt đầu đọc banner")
        } else if !want, started {
            reader.stop(); started = false
            Debug.log("thông báo: dừng đọc banner")
        }
    }

    func requestPermission() { AccessibilityPermission.requestPrompt() }
    func restoreNotificationCenter() { reader.restoreNow() }

    func receive(_ raw: RawNotification, now: Date = .now) {
        guard !items.contains(where: { $0.id == raw.id }) else { return }
        let item = NotifItem(id: raw.id, appName: raw.appName, title: raw.title, subtitle: raw.subtitle, body: raw.body, date: now)
        items.insert(item, at: 0)
        if items.count > Self.maxItems { items.removeLast(items.count - Self.maxItems) }
        onNew?(item)
    }

    func clear() { items = [] }
    func remove(_ id: String) { items.removeAll { $0.id == id } }

    // MARK: Ứng dụng nguồn
    static func app(named name: String) -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.localizedName == name }
    }
    static func icon(for name: String) -> NSImage? { AppIconResolver.shared.icon(for: name) }
    @discardableResult static func open(appNamed name: String) -> Bool {
        guard let app = app(named: name) else { return false }
        return app.activate()
    }
}
