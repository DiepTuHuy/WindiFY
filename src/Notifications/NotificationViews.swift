import SwiftUI

struct AppIconView: View {
    let appName: String
    var size: CGFloat = 40
    /// Avatar người gửi (app nhắn tin): vẽ tròn thay cho logo app, kèm logo app nhỏ ở góc dưới phải (như banner của macOS).
    var avatar: NSImage?
    var body: some View {
        if let avatar {
            ZStack(alignment: .bottomTrailing) {
                // Avatar đã được cắt tròn sẵn (BannerAvatar.circular): vẽ thẳng, không dùng clipShape.
                // Ảnh chụp từ banner chỉ có độ phân giải gốc của màn hình (36pt = 72px): vẽ lớn hơn 36pt là phải phóng to nên MỜ.
                // Khung lớn hơn thì giữ ảnh ở đúng 36pt (1 điểm ảnh ảnh = 1 điểm ảnh màn hình), nhỏ hơn thì thu nhỏ (vẫn nét).
                let drawn = min(size, avatar.size.width)
                Image(nsImage: avatar).resizable().interpolation(.high).frame(width: drawn, height: drawn)
                    .frame(width: size, height: size)
                if size >= 34 {
                    AppIconView(appName: appName, size: size * 0.42).offset(x: size * 0.1, y: size * 0.1)
                }
            }
            .frame(width: size, height: size)
        } else {
            plain
        }
    }

    private var plain: some View {
        Group {
            if let icon = NotificationStore.icon(for: appName) {
                Image(nsImage: icon).resizable().interpolation(.high)
            } else if let letter = Self.letter(appName) {
                // Không tìm được biểu tượng (vd. app chỉ có trên iPhone): chữ cái đầu của tên app trên nền màu cố định theo tên.
                Text(letter).font(.system(size: size * 0.5, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                    .frame(width: size, height: size).background(Self.color(appName).gradient)
            } else {
                Image(systemName: "bell.fill").font(.system(size: size * 0.5)).foregroundStyle(.white.opacity(0.85))
                    .frame(width: size, height: size).background(Color.white.opacity(0.12))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
    }

    /// Chữ cái đầu để vẽ thay biểu tượng; tên chung chung ("Thông báo", rỗng) thì dùng hình chuông.
    static func letter(_ name: String) -> String? {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n != "Thông báo", let c = n.first, c.isLetter || c.isNumber else { return nil }
        return String(c).uppercased()
    }

    /// Màu ổn định theo tên (cùng app luôn cùng màu).
    static func color(_ name: String) -> Color {
        var h: UInt32 = 5381
        for u in name.unicodeScalars { h = h &* 33 &+ u.value }
        return Color(hue: Double(h % 360) / 360, saturation: 0.55, brightness: 0.75)
    }
}

/// Một thông báo vừa đến: tự mở đảo ra vài giây (thay cho banner gốc).
/// Nếu app khai báo hành động "Trả lời" (Tin nhắn, Telegram...) thì có thêm hàng trả lời: ô nhập, thả tim, gửi.
@MainActor
final class NotificationActivity: IslandActivity {
    let id = "notif.current"
    let priority = 80
    let symbol = "bell.fill"
    let item: NotifItem
    var onOpen: (() -> Void)?
    /// Gửi trả lời; nil = không có nút trả lời.
    var onReply: ((String) async -> ReplyOutcome)?
    /// Báo đảo giữ mở (đang soạn / chưa gửi) hay thôi giữ.
    var setHold: ((Bool) -> Void)?
    /// Trả lời xong: đóng đảo.
    var onFinished: (() -> Void)?
    var peekExtraWidth: CGFloat { 40 }
    var canReply: Bool { item.canReply && onReply != nil }
    var expandedSize: CGSize { CGSize(width: 460, height: canReply ? 156 : 100) }

    init(item: NotifItem) { self.item = item }

    func leading() -> AnyView {
        AnyView(AppIconView(appName: item.appName, size: 22, avatar: item.avatar).padding(.leading, 8).frame(maxWidth: .infinity, alignment: .leading))
    }
    func trailing() -> AnyView {
        AnyView(Circle().fill(.red).frame(width: 8, height: 8).padding(.trailing, 14).frame(maxWidth: .infinity, alignment: .trailing))
    }
    func expanded() -> AnyView {
        AnyView(NotificationExpandedView(item: item, onOpen: onOpen, onReply: canReply ? onReply : nil, setHold: setHold, onFinished: onFinished))
    }
}

/// Trạng thái gửi trả lời.
enum ReplyPhase: Equatable {
    case idle
    case sending
    case sent(heart: Bool)
    case failed(String)
}

private struct NotificationExpandedView: View {
    let item: NotifItem
    let onOpen: (() -> Void)?
    let onReply: ((String) async -> ReplyOutcome)?
    let setHold: ((Bool) -> Void)?
    let onFinished: (() -> Void)?

    @State private var text = ""
    @State private var phase = ReplyPhase.idle
    @State private var releaseTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 10) {
            Button { onOpen?() } label: {
                HStack(alignment: .top, spacing: 12) {
                    AppIconView(appName: item.appName, size: 42, avatar: item.avatar)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.appName).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.5)).textCase(.uppercase).lineLimit(1)
                        Text(item.headline).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        if !item.body.isEmpty { Text(item.body).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.8)).lineLimit(2) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if onReply != nil { replyRow }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 12)
        .onChange(of: focused) { _, _ in updateHold() }
        .onChange(of: text) { _, _ in updateHold() }
        .onDisappear { releaseTask?.cancel(); setHold?(false) }
    }

    // MARK: Hàng trả lời
    private var replyRow: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                TextField("Trả lời…", text: $text)
                    .textFieldStyle(.plain).font(.system(size: 13))
                    .focused($focused)
                    .disabled(phase == .sending)
                    .onSubmit { send(text) }
                    .onExitCommand { cancelDraft() }
                    .padding(.horizontal, 14).frame(height: 32)
                    .glassEffect(.clear.interactive(), in: .capsule)
                Button { send("❤️", heart: true) } label: {
                    Image(systemName: heartSent ? "heart.fill" : "heart")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(red: 1, green: 0.32, blue: 0.4))
                        .symbolEffect(.bounce, value: heartSent)
                        .frame(width: 34, height: 32).contentShape(Circle())
                }
                .buttonStyle(.plain).disabled(phase == .sending)
                .glassEffect(.regular.tint(Color(red: 1, green: 0.32, blue: 0.4).opacity(0.25)).interactive(), in: .circle)
                .help("Thả tim (gửi ❤️)")
                Button { send(text) } label: {
                    Image(systemName: phase == .sending ? "ellipsis" : "arrow.up")
                        .font(.system(size: 13, weight: .bold)).frame(width: 34, height: 32).contentShape(Circle())
                }
                .buttonStyle(.plain).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || phase == .sending)
                .glassEffect(.regular.tint(.blue.opacity(text.isEmpty ? 0.1 : 0.45)).interactive(), in: .circle)
            }
            statusLine
        }
    }

    private var heartSent: Bool { if case .sent(heart: true) = phase { return true } else { return false } }

    @ViewBuilder private var statusLine: some View {
        switch phase {
        case .idle, .sending: Color.clear.frame(height: 0)
        case .sent: Label("Đã gửi", systemImage: "checkmark.circle.fill").font(.system(size: 11, weight: .medium)).foregroundStyle(.green)
        case .failed(let msg):
            HStack(spacing: 6) {
                Text(msg).font(.system(size: 11)).foregroundStyle(.orange).lineLimit(1)
                Button("Mở app") { onOpen?() }.buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
            }
        }
    }

    // MARK: Logic
    private func send(_ message: String, heart: Bool = false) {
        let t = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, phase != .sending, let onReply else { return }
        phase = .sending
        setHold?(true)
        Task { @MainActor in
            let outcome = await onReply(t)
            switch outcome {
            case .sent:
                // Xong hẳn: thôi giữ đảo ngay (không gọi updateHold nữa, vì ô nhập có thể vẫn còn "focused" một nhịp).
                releaseTask?.cancel()
                withAnimation(.smooth) { phase = .sent(heart: heart) }
                if !heart { text = "" }
                focused = false
                setHold?(false)
                try? await Task.sleep(for: .seconds(1.1))
                onFinished?()
            case .expired:
                phase = .failed("Thông báo đã hết hạn, không trả lời tại chỗ được")
                updateHold()
            case .failed(let why):
                phase = .failed(why)
                updateHold()
            }
        }
    }

    private func cancelDraft() {
        text = ""; focused = false
        setHold?(false)
        onFinished?()
    }

    /// Giữ đảo mở khi đang gõ hoặc còn bản nháp; bỏ ngang (rời ô nhập mà để nháp) thì giữ thêm 12 giây rồi thả.
    private func updateHold() {
        if case .sent = phase { return }
        releaseTask?.cancel()
        let draft = !text.trimmingCharacters(in: .whitespaces).isEmpty
        if focused || phase == .sending { setHold?(true); return }
        if draft {
            setHold?(true)
            releaseTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(12))
                guard !Task.isCancelled else { return }
                setHold?(false)
            }
        } else if case .failed = phase { setHold?(true) } else { setHold?(false) }
    }
}

/// Trang "Thông báo": lịch sử gần đây, bấm để mở ứng dụng nguồn. Cũng hướng dẫn cấp quyền Accessibility khi chưa có.
@MainActor
final class NotificationsPage: IslandActivity {
    let id = "page.notifications"
    let priority = 0
    let symbol = "bell.fill"
    let store: NotificationStore
    var expandedSize: CGSize { CGSize(width: 540, height: 186) }
    init(store: NotificationStore) { self.store = store }
    func expanded() -> AnyView { AnyView(NotificationsPageView(store: store)) }
}

private struct NotificationsPageView: View {
    let store: NotificationStore
    var body: some View {
        Group {
            if !store.trusted {
                prompt(symbol: "hand.raised.fill", text: "Cần quyền Trợ năng (Accessibility) để đọc thông báo và ẩn banner gốc",
                       button: "Cấp quyền") { store.requestPermission() }
            } else if store.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "bell.slash").font(.system(size: 22))
                    Text("Chưa có thông báo nào").font(.system(size: 13, weight: .medium))
                    Text("Thông báo mới sẽ hiện ở notch và lưu ở đây").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .foregroundStyle(.white.opacity(0.7)).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 6) {
                    ForEach(store.items.prefix(3)) { row($0) }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 12)
        .foregroundStyle(.white)
    }

    private func row(_ it: NotifItem) -> some View {
        Button { NotificationStore.open(appNamed: it.appName) } label: {
            HStack(spacing: 10) {
                AppIconView(appName: it.appName, size: 34, avatar: it.avatar)
                VStack(alignment: .leading, spacing: 1) {
                    HStack {
                        Text(it.headline).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(it.date, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                    }
                    if !it.body.isEmpty { Text(it.body).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.65)).lineLimit(1) }
                }
            }
            .frame(height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { Button("Gỡ khỏi danh sách") { store.remove(it.id) }; Button("Xóa tất cả") { store.clear() } }
    }

    private func prompt(symbol: String, text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(.white.opacity(0.7))
            Text(text).font(.system(size: 12)).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.75))
            Button(action: action) { Text(button).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 14).frame(height: 28).contentShape(Capsule()) }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.blue.opacity(0.35)).interactive(), in: .capsule)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
