import SwiftUI

/// Cửa sổ Cài đặt kiểu "Cài đặt hệ thống" của Apple: thanh bên có ô tìm kiếm + biểu tượng màu bo góc, bên phải là thẻ tiêu đề rồi các nhóm cài đặt.
enum SettingsPane: String, CaseIterable, Identifiable {
    case general, appearance
    case clipboard, music, clock, timer, calendar, stats
    case controls, notifications, lock

    var id: String { rawValue }

    /// Các nhóm trong thanh bên (mỗi nhóm cách nhau một khoảng, như Apple).
    static let groups: [[SettingsPane]] = [
        [.general, .appearance],
        [.clipboard, .music, .clock, .timer, .calendar, .stats],
        [.controls, .notifications, .lock],
    ]

    var title: String {
        switch self {
        case .general: "Chung"
        case .appearance: "Giao diện"
        case .clipboard: "Clipboard"
        case .music: "Nhạc"
        case .clock: "Đồng hồ thế giới"
        case .timer: "Hẹn giờ & Pomodoro"
        case .calendar: "Lịch"
        case .stats: "Thống kê"
        case .controls: "Âm lượng & độ sáng"
        case .notifications: "Thông báo"
        case .lock: "Màn hình khóa"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "circle.lefthalf.filled"
        case .clipboard: "doc.on.clipboard.fill"
        case .music: "music.note"
        case .clock: "globe"
        case .timer: "timer"
        case .calendar: "calendar"
        case .stats: "gauge.with.dots.needle.50percent"
        case .controls: "speaker.wave.2.fill"
        case .notifications: "bell.badge.fill"
        case .lock: "lock.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: Color(white: 0.55)
        case .appearance: .blue
        case .clipboard: .orange
        case .music: Color(red: 1, green: 0.27, blue: 0.4)
        case .clock: Color(red: 0.2, green: 0.55, blue: 1)
        case .timer: Color(red: 1, green: 0.58, blue: 0.1)
        case .calendar: Color(red: 1, green: 0.3, blue: 0.27)
        case .stats: Color(red: 0.2, green: 0.78, blue: 0.4)
        case .controls: .indigo
        case .notifications: .red
        case .lock: Color(white: 0.25)
        }
    }

    var summary: String {
        switch self {
        case .general: "Khởi động cùng macOS, cách đảo mở ra khi rê chuột và thời gian hiện thông báo nhanh."
        case .appearance: "Chọn kiểu nền cho đảo khi mở rộng: đen đặc, kính của macOS hoặc kính bẻ cong ánh sáng."
        case .clipboard: "Lưu lịch sử những gì bạn copy, nhận diện liên kết, màu và mã OTP."
        case .music: "Hiện bài đang phát từ mọi ứng dụng cạnh notch, kèm lời bài hát đồng bộ."
        case .clock: "Chọn các thành phố hiện cạnh giờ địa phương trên trang đồng hồ."
        case .timer: "Hẹn giờ đếm ngược và Pomodoro: thời lượng tập trung, nghỉ và âm báo."
        case .calendar: "Nhắc sự kiện sắp tới ngay trên notch."
        case .stats: "RAM hệ thống, pin kèm thời gian ước tính và báo khi cắm hoặc rút sạc."
        case .controls: "Thanh âm lượng, độ sáng hiện trên notch thay cho HUD của macOS."
        case .notifications: "Đưa mọi thông báo của macOS vào notch và ẩn banner gốc."
        case .lock: "Thẻ nhạc và chế độ nghệ thuật trên màn hình khóa."
        }
    }

    /// Từ khóa phụ cho ô tìm kiếm (ngoài tiêu đề).
    var keywords: String {
        switch self {
        case .general: "khởi động đăng nhập hover rê chuột mở thu chờ thông báo nhanh launch login"
        case .appearance: "liquid glass kính bẻ cong đen quyền ghi màn hình screen recording"
        case .clipboard: "lịch sử copy otp ghim bộ nhớ tạm"
        case .music: "lời bài hát lyrics lrclib spotify apple music ảnh bìa"
        case .clock: "múi giờ thành phố world clock"
        case .timer: "pomodoro tập trung nghỉ âm báo hết giờ"
        case .calendar: "sự kiện nhắc lịch họp"
        case .stats: "ram bộ nhớ pin battery sạc cắm rút"
        case .controls: "volume brightness hud phím âm lượng độ sáng"
        case .notifications: "banner trợ năng accessibility notification center"
        case .lock: "lockscreen thẻ nhạc vị trí xem thử"
        }
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || title.localizedStandardContains(query) || keywords.localizedStandardContains(query)
    }
}

struct SettingsView: View {
    /// WINDIFY_SETTINGS_PANE: mở sẵn một mục (để chụp ảnh kiểm thử).
    @State private var selection: SettingsPane = ProcessInfo.processInfo.environment["WINDIFY_SETTINGS_PANE"].flatMap(SettingsPane.init(rawValue:)) ?? .general
    @State private var query = ""

    private var visibleGroups: [[SettingsPane]] {
        SettingsPane.groups.map { $0.filter { $0.matches(query) } }.filter { !$0.isEmpty }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 250)
                .background(.regularMaterial)
            Divider()
            PaneDetail(pane: selection)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .frame(minWidth: 720, minHeight: 480)
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            SearchField(text: $query)
                .padding(.horizontal, 12)
                .padding(.top, 44)          // chừa chỗ cho ba nút đỏ-vàng-xanh
                .padding(.bottom, 6)
            List(selection: $selection) {
                if query.isEmpty { AppHeaderRow().selectionDisabled() }
                ForEach(Array(visibleGroups.enumerated()), id: \.offset) { _, group in
                    Section {
                        ForEach(group) { pane in
                            Label { Text(pane.title).lineLimit(1) } icon: { PaneIcon(pane: pane, size: 24) }
                                .tag(pane)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
        .onChange(of: query) { _, _ in
            // Đang xem một mục bị lọc mất thì nhảy sang mục đầu tiên còn lại.
            if let first = visibleGroups.first?.first, !visibleGroups.joined().contains(selection) { selection = first }
        }
    }
}

/// Ô tìm kiếm bo tròn như trong Cài đặt hệ thống.
private struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Tìm kiếm", text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Capsule().fill(.quaternary))
    }
}

/// Biểu tượng bo góc nền màu, chữ trắng, như các mục trong Cài đặt hệ thống.
struct PaneIcon: View {
    let pane: SettingsPane
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .fill(pane.color.gradient)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: pane.symbol)
                    .font(.system(size: size * 0.52, weight: .medium))
                    .foregroundStyle(.white)
            }
    }
}

/// Hàng đầu thanh bên, giống hàng tài khoản Apple.
private struct AppHeaderRow: View {
    var body: some View {
        HStack(spacing: 10) {
            if let logo = NSImage(named: "LogoTile") {
                // Logo của app (src/Resources/LogoTile.png: ô vuông bo 256px, đã cắt sẵn).
                Image(nsImage: logo).resizable().interpolation(.high).frame(width: 44, height: 44)
            } else {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.16), .black], startPoint: .top, endPoint: .bottom))
                    .frame(width: 44, height: 44)
                    .overlay { Capsule().fill(.white.opacity(0.92)).frame(width: 26, height: 9).offset(y: -6) }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Windify").font(.system(size: 14, weight: .semibold))
                Text("Đảo động cho notch").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }
}

/// Thẻ tiêu đề đầu mỗi mục: biểu tượng lớn, tên, mô tả.
struct PaneHeader: View {
    let pane: SettingsPane

    var body: some View {
        VStack(spacing: 8) {
            PaneIcon(pane: pane, size: 64)
            Text(pane.title).font(.system(size: 22, weight: .bold))
            Text(pane.summary)
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 440)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
    }
}

private struct PaneDetail: View {
    let pane: SettingsPane

    var body: some View {
        Form {
            Section { PaneHeader(pane: pane) }
            switch pane {
            case .general: GeneralPane()
            case .appearance: AppearancePane()
            case .clipboard: ClipboardPane()
            case .music: MusicPane()
            case .clock: ClockPane()
            case .timer: TimerPane()
            case .calendar: CalendarPane()
            case .stats: StatsPane()
            case .controls: ControlsPane()
            case .notifications: NotificationsPane()
            case .lock: LockPane()
            }
        }
        .formStyle(.grouped)
        .contentMargins(.top, 28, for: .scrollContent)
        .id(pane)          // đổi mục thì dựng lại, cuộn về đầu
    }
}
