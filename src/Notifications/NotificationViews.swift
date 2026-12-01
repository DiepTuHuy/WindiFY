import SwiftUI

struct AppIconView: View {
    let appName: String
    var size: CGFloat = 40
    var body: some View {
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
@MainActor
final class NotificationActivity: IslandActivity {
    let id = "notif.current"
    let priority = 80
    let symbol = "bell.fill"
    let item: NotifItem
    var onOpen: (() -> Void)?
    var peekExtraWidth: CGFloat { 40 }
    var expandedSize: CGSize { CGSize(width: 460, height: 100) }

    init(item: NotifItem) { self.item = item }

    func leading() -> AnyView {
        AnyView(AppIconView(appName: item.appName, size: 22).padding(.leading, 8).frame(maxWidth: .infinity, alignment: .leading))
    }
    func trailing() -> AnyView {
        AnyView(Circle().fill(.red).frame(width: 8, height: 8).padding(.trailing, 14).frame(maxWidth: .infinity, alignment: .trailing))
    }
    func expanded() -> AnyView {
        let it = item
        let open = onOpen
        return AnyView(
            Button { open?() } label: {
                HStack(alignment: .top, spacing: 12) {
                    AppIconView(appName: it.appName, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.appName).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.5)).textCase(.uppercase).lineLimit(1)
                        Text(it.headline).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        if !it.body.isEmpty { Text(it.body).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.8)).lineLimit(2) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        )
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
                AppIconView(appName: it.appName, size: 34)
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
            Button(action: action) { Text(button).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 14).frame(height: 28) }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.blue.opacity(0.35)).interactive(), in: .capsule)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
