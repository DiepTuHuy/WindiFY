import SwiftUI
import Observation

enum IslandPhase: Equatable {
    /// Đúng bằng notch, vô hình.
    case closed
    /// Phồng nhẹ hai bên notch vì có activity đang sống.
    case peek
    /// Mở rộng hết cỡ.
    case expanded
}

extension IslandPhase {
    var rank: Int { switch self { case .closed: 0; case .peek: 1; case .expanded: 2 } }
}

/// Thời gian chờ của state machine. Tách ra để test được và để SettingsView chỉnh.
struct IslandTiming: Equatable {
    var hoverEnabled = true
    var openDelay: TimeInterval = 0.12
    var closeDelay: TimeInterval = 0.12
    var transient: TimeInterval = 4.5

    @MainActor static func fromPreferences() -> IslandTiming {
        let d = UserDefaults.standard
        return IslandTiming(hoverEnabled: d.bool(forKey: Preferences.Key.hoverEnabled),
                            openDelay: d.double(forKey: Preferences.Key.hoverOpenDelay),
                            closeDelay: d.double(forKey: Preferences.Key.hoverCloseDelay),
                            transient: d.double(forKey: Preferences.Key.transientSeconds))
    }
}

/// Trạng thái trung tâm của đảo: phase, activity đang mở rộng, kích thước mục tiêu.
/// Thuần logic (không đụng NSWindow) nên test được.
@MainActor @Observable
final class IslandModel {
    // MARK: Trạng thái
    private(set) var phase: IslandPhase = .closed
    private(set) var expandedActivity: (any IslandActivity)?
    private(set) var pointerInside = false
    /// true khi lần đổi phase gần nhất làm đảo to ra (dùng để chọn spring: phình có nảy, thu không nảy).
    private(set) var growing = true
    /// Hiệu ứng cắm / rút sạc đang hiện (viền sáng + viên thuốc dưới đảo), nil = không có.
    private(set) var chargeEffect: ChargeEffect?
    @ObservationIgnored private var chargeTask: Task<Void, Never>?
    var geometry: NotchGeometry?

    let center = ActivityCenter()
    /// Các trang cố định (đồng hồ, clipboard, ...), chọn bằng tab ở hai bên notch khi mở rộng.
    let pages: [any IslandActivity]
    private(set) var selectedPageID: String
    @ObservationIgnored var openSettings: (() -> Void)?
    var home: any IslandActivity { pages.first { $0.id == selectedPageID } ?? pages[0] }
    @ObservationIgnored var timing: () -> IslandTiming = { IslandTiming.fromPreferences() }
    @ObservationIgnored var onPhaseChange: ((IslandPhase) -> Void)?

    @ObservationIgnored private var openTask: Task<Void, Never>?
    @ObservationIgnored private var closeTask: Task<Void, Never>?
    @ObservationIgnored private var transientTasks: [String: Task<Void, Never>] = [:]

    /// `initialPageID`: trang hiện khi mở đảo lần đầu (mặc định = trang đầu tiên; không khớp id nào thì dùng trang đầu).
    init(pages: [any IslandActivity], initialPageID: String? = nil) {
        precondition(!pages.isEmpty)
        self.pages = pages
        self.selectedPageID = pages.first { $0.id == initialPageID }?.id ?? pages[0].id
    }
    convenience init(home: any IslandActivity) { self.init(pages: [home]) }

    /// Chỉ số của trang đang mở rộng (nil nếu đang hiện một activity không phải trang, vd. mã OTP).
    var expandedPageIndex: Int? {
        guard let a = expandedActivity else { return nil }
        return pages.firstIndex { $0.id == a.id }
    }

    /// Chuyển sang trang kề bên (+1 = bên phải). Trả về false nếu đã hết trang.
    @discardableResult
    func selectAdjacentPage(_ delta: Int) -> Bool {
        guard let current = expandedPageIndex else { return false }
        let target = current + delta
        guard pages.indices.contains(target) else { return false }
        select(pageID: pages[target].id)
        return true
    }

    /// Trang hiện tại có cho phép vuốt sang `direction` không (còn trang kế bên VÀ nội dung không đang cần cuộn).
    func canSwipe(toward direction: Int) -> Bool {
        guard phase == .expanded, let i = expandedPageIndex, pages.indices.contains(i + direction) else { return false }
        return pages[i].canSwipe(toward: direction)
    }

    // MARK: Giữ đảo mở trong lúc kéo ra
    /// Khi người dùng kéo một thẻ ra khỏi đảo, thẻ là NGUỒN của phiên kéo; nếu đảo thu lại thì thẻ biến mất và macOS hủy phiên.
    /// Nên giữ đảo mở cho tới khi nhả chuột.
    @ObservationIgnored var isLeftMouseDown: () -> Bool = { false }
    /// Gọi mỗi ~40ms trong lúc giữ đảo mở, để cập nhật vị trí con trỏ (monitor chuột không chạy khi đang kéo).
    @ObservationIgnored var holdTick: (() -> Void)?
    private(set) var holdOpen = false

    // MARK: Giữ đảo mở trong lúc soạn trả lời
    /// Đang gõ / có bản nháp trả lời thông báo: đảo KHÔNG được thu lại (nếu không bản nháp mất giữa chừng).
    private(set) var replyHold = false

    /// Gọi khi bật/tắt giữ: controller trả bàn phím lại cho app đang dùng khi thôi giữ.
    @ObservationIgnored var onReplyHoldChange: ((Bool) -> Void)?

    func setReplyHold(_ on: Bool) {
        guard on != replyHold else { return }
        replyHold = on
        onReplyHoldChange?(on)
        Debug.log("giữ đảo cho bản nháp trả lời: \(on ? "bật" : "tắt")")
    }

    func holdOpenWhileMouseDown() {
        guard !holdOpen else { return }
        holdOpen = true
        Debug.log("giữ đảo mở trong lúc kéo ra")
        Task { @MainActor [weak self] in
            while let self, self.isLeftMouseDown() {
                self.holdTick?()
                try? await Task.sleep(for: .milliseconds(40))
            }
            guard let self else { return }
            self.holdOpen = false
            Debug.log("nhả chuột, thôi giữ đảo")
            if !self.pointerInside { self.settle() }
        }
    }

    // MARK: Kéo file
    /// Trang sẽ tự mở khi người dùng kéo file tới notch (đặt bởi AppDelegate = shelf).
    @ObservationIgnored var dragPageID: String?
    private(set) var fileDragActive = false

    func setFileDrag(_ active: Bool) {
        guard active != fileDragActive else { return }
        fileDragActive = active
        if active, phase == .expanded, let id = dragPageID { select(pageID: id) }
    }

    /// Chuyển sang một trang (bấm tab).
    func select(pageID: String) {
        guard let page = pages.first(where: { $0.id == pageID }) else { return }
        Debug.log("chọn trang \(pageID)")
        selectedPageID = pageID
        expandedActivity = page
    }

    // MARK: Tab trên header
    static let tabWidth: CGFloat = 30
    static let tabSpacing: CGFloat = 5
    static let headerInset: CGFloat = 14
    /// Các tab chia đôi hai bên notch: nửa đầu bên trái, nửa sau + nút cài đặt bên phải.
    var leftTabs: [any IslandActivity] { Array(pages.prefix((pages.count + 1) / 2)) }
    var rightTabs: [any IslandActivity] { Array(pages.dropFirst((pages.count + 1) / 2)) }
    /// Bề ngang vùng nội dung tối thiểu để tab và nút cài đặt nằm hai bên notch, không chui xuống dưới nó.
    var minContentWidth: CGFloat {
        let items = max(leftTabs.count, rightTabs.count + 1)
        let side = Self.headerInset + CGFloat(items) * Self.tabWidth + CGFloat(max(0, items - 1)) * Self.tabSpacing
        return notch.width + 2 * side
    }

    // MARK: Kích thước
    var notch: CGSize { geometry?.notchSize ?? NotchGeometry.fallbackNotch }

    /// Kích thước cửa sổ trong suốt chứa đảo (cố định, để SwiftUI tự animate bên trong).
    var maxSize: CGSize { CGSize(width: 800, height: 480) }

    var topRadius: CGFloat {
        switch phase { case .closed, .peek: 0; case .expanded: 18 }
    }
    var bottomRadius: CGFloat {
        switch phase { case .closed: 9; case .peek: 15; case .expanded: 34 }
    }

    /// Kích thước khung hình đảo (đã gồm phần góc lõm mỗi bên = topRadius).
    var size: CGSize {
        switch phase {
        case .closed:
            return notch
        case .peek:
            let extra = center.current?.peekExtraWidth ?? 0
            return CGSize(width: notch.width + 2 * extra, height: notch.height + (center.current?.peekExtraHeight ?? 0))
        case .expanded:
            let c = (expandedActivity ?? home).expandedSize
            // Header (tab + cài đặt) luôn vẽ khi mở rộng, kể cả với activity không phải trang, nên luôn chừa đủ chỗ.
            let w = min(max(c.width, minContentWidth) + 2 * topRadius, maxSize.width)
            let h = min(c.height + notch.height, maxSize.height)
            return CGSize(width: w, height: h)
        }
    }

    /// Vùng nhận hover, tọa độ màn hình. Rộng hơn đảo một chút cho dễ trúng.
    func hitRect() -> CGRect? {
        guard let g = geometry else { return nil }
        let margin: CGFloat = phase == .expanded ? 14 : 6
        return g.topCenteredFrame(size: size).insetBy(dx: -margin, dy: -margin)
    }

    // MARK: Sự kiện con trỏ
    func setPointerInside(_ inside: Bool) {
        guard inside != pointerInside else { return }
        pointerInside = inside
        Debug.log("con trỏ \(inside ? "vào" : "rời") đảo")
        let t = timing()
        guard t.hoverEnabled else { return }
        openTask?.cancel(); closeTask?.cancel()
        if inside {
            guard phase != .expanded else { return }
            openTask = schedule(after: fileDragActive ? min(t.openDelay, 0.03) : t.openDelay) { [weak self] in self?.expand() }
        } else {
            guard phase == .expanded else { return }
            closeTask = schedule(after: t.closeDelay) { [weak self] in self?.settle() }
        }
    }

    // MARK: Hành động
    /// Mở rộng, hiển thị activity ưu tiên nhất (hoặc `home` nếu không có gì).
    func expand(showing activity: (any IslandActivity)? = nil) {
        openTask?.cancel(); closeTask?.cancel()
        var target = activity ?? center.current ?? home
        if fileDragActive, activity == nil, let id = dragPageID, let page = pages.first(where: { $0.id == id }) {
            selectedPageID = id; target = page    // đang kéo file: luôn mở trang shelf
        }
        expandedActivity = target
        Debug.log("mở trang \(target.id)\(fileDragActive ? " (đang kéo file)" : "")")
        setPhase(.expanded)
    }

    func collapse() {
        openTask?.cancel(); closeTask?.cancel()
        settle()
    }

    /// Đăng activity tạm thời: hiện peek vài giây rồi tự gỡ.
    func present(_ activity: any IslandActivity, for duration: TimeInterval? = nil) {
        center.post(activity)
        if phase == .closed { setPhase(.peek) }
        let seconds = duration ?? timing().transient
        transientTasks[activity.id]?.cancel()
        let id = activity.id
        transientTasks[id] = schedule(after: seconds) { [weak self] in
            guard let self else { return }
            self.center.remove(id: id)
            self.transientTasks[id] = nil
            if self.phase != .expanded { self.settle() }
            else if self.expandedActivity?.id == id { self.expandedActivity = self.center.current ?? self.home }
        }
    }

    /// Chạy viền sáng một lượt quanh đảo (`ChargeGlow` tự vẽ một vệt rồi thôi); `seconds` là thời gian giữ trạng thái trước khi xóa.
    func showCharge(_ effect: ChargeEffect, for seconds: TimeInterval = 1.6) {
        chargeTask?.cancel()
        chargeEffect = effect
        chargeTask = schedule(after: seconds) { [weak self] in self?.chargeEffect = nil }
    }

    /// Thông báo: mở đảo ra hẳn để đọc (thay banner của macOS), tự thu lại sau `duration` giây.
    /// Con trỏ đang nằm trong đảo thì giữ nguyên, hết hover mới tính tiếp. Đang mở trang khác thì trang đó bị thay tạm.
    func presentExpanded(_ activity: any IslandActivity, for duration: TimeInterval) {
        center.post(activity)
        expand(showing: activity)
        let id = activity.id
        transientTasks[id]?.cancel()
        transientTasks[id] = schedule(after: duration) { [weak self] in self?.finishExpanded(id: id) }
    }

    /// Một activity mở rộng (thông báo) đã hết hạn và bị gỡ.
    @ObservationIgnored var onExpandedEnded: ((String) -> Void)?

    private func finishExpanded(id: String) {
        if pointerInside || replyHold {
            transientTasks[id] = schedule(after: 1) { [weak self] in self?.finishExpanded(id: id) }
            return
        }
        center.remove(id: id)
        transientTasks[id] = nil
        onExpandedEnded?(id)
        guard expandedActivity?.id == id || phase != .expanded else { return }
        settle()
    }

    /// Activity sống lâu (vd. nhạc đang phát): hiện peek cho tới khi bị gỡ.
    func setLive(_ activity: any IslandActivity, _ on: Bool) {
        if on {
            center.post(activity)
            if phase == .closed { setPhase(.peek) }
        } else {
            center.remove(id: activity.id)
            if phase != .expanded { settle() }
        }
    }

    /// Đưa về trạng thái nghỉ phù hợp: peek nếu còn activity sống, ngược lại closed.
    func settle() {
        if holdOpen || replyHold { return }
        if pointerInside, timing().hoverEnabled { expand(); return }
        setPhase(center.isEmpty ? .closed : .peek)
        if phase != .expanded { expandedActivity = nil }
    }

    // MARK: Nội bộ
    private func setPhase(_ new: IslandPhase) {
        guard new != phase else { return }
        Debug.log("phase \(phase) -> \(new)")
        growing = new.rank > phase.rank
        phase = new
        onPhaseChange?(new)
    }

    private func schedule(after seconds: TimeInterval, _ work: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task { @MainActor in
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard !Task.isCancelled else { return }
            work()
        }
    }
}
