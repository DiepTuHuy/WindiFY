import SwiftUI
import ServiceManagement

private extension Text {
    /// Dòng chú thích nhỏ dưới một nhóm.
    func note() -> some View { font(.caption).foregroundStyle(.secondary) }
}

struct GeneralPane: View {
    @AppStorage(Preferences.Key.hoverEnabled) private var hoverEnabled = true
    @AppStorage(Preferences.Key.hoverOpenDelay) private var openDelay = 0.12
    @AppStorage(Preferences.Key.hoverCloseDelay) private var closeDelay = 0.12
    @AppStorage(Preferences.Key.transientSeconds) private var transientSeconds = 4.5
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Section {
            Toggle("Khởi động cùng macOS", isOn: Binding(get: { launchAtLogin }, set: { setLaunchAtLogin($0) }))
            if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
        }
        Section("Hover") {
            Toggle("Mở đảo khi rê chuột vào notch", isOn: $hoverEnabled)
            LabeledContent("Chờ trước khi mở: \(openDelay, format: .number.precision(.fractionLength(2)))s") {
                Slider(value: $openDelay, in: 0...0.6)
            }.disabled(!hoverEnabled)
            LabeledContent("Chờ trước khi thu: \(closeDelay, format: .number.precision(.fractionLength(2)))s") {
                Slider(value: $closeDelay, in: 0...1.0)
            }.disabled(!hoverEnabled)
        }
        Section("Thông báo nhanh") {
            LabeledContent("Hiện trong: \(transientSeconds, format: .number.precision(.fractionLength(1)))s") {
                Slider(value: $transientSeconds, in: 2...10)
            }
        }
        Section { Text("Windify chỉ hiện trên màn hình built-in có notch.").note() }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            loginError = nil
        } catch {
            launchAtLogin = false
            loginError = "Không đổi được: \(error.localizedDescription)"
        }
    }
}

struct AppearancePane: View {
    @AppStorage(Preferences.Key.islandGlass) private var islandGlass = false
    @AppStorage(Preferences.Key.islandLens) private var islandLens = false
    @State private var screenAccess = ScreenBackdrop.hasPermission

    var body: some View {
        Section("Liquid Glass") {
            Picker("Nền của đảo khi mở rộng", selection: Binding(
                get: { islandLens ? "lens" : (islandGlass ? "system" : "off") },
                set: { v in islandLens = (v == "lens"); islandGlass = (v == "system") })) {
                Text("Tắt (đen đặc)").tag("off")
                Text("Kính của macOS").tag("system")
                Text("Kính bẻ cong (tự dựng)").tag("lens")
            }
            if islandLens, !CAGlassView.isAvailable {      // đường dự phòng (chụp màn hình): chỉ khi macOS không có lớp kính của bộ ghép hình
                LabeledContent("Quyền Ghi màn hình") {
                    if screenAccess { Label("Đã cấp", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                    else { Button("Cấp quyền…") { ScreenBackdrop.requestPermission() } }
                }
                .onAppear { screenAccess = ScreenBackdrop.hasPermission }
            }
        }
        Section {
            Text("Phía trên vẫn đen để liền với notch, chuyển dần xuống nửa dưới là kính. \"Kính của macOS\" dùng vật liệu hệ thống (mờ, viền sáng). \"Kính bẻ cong\" bẻ cong ánh sáng ở mép và tán sắc nhẹ trên bất kỳ hình nào nằm sau đảo. Nó dùng chính bộ ghép hình của macOS nên KHÔNG cần quyền Ghi màn hình (không có chấm tím trên menu bar) và gần như không tốn RAM. Nếu phiên bản macOS này thiếu các lớp kính đó, Windify tự rơi về cách cũ: chụp màn hình vùng sau đảo (cần quyền Ghi màn hình, thêm ~60MB RAM khi đảo mở).").note()
        }
    }
}

struct ClipboardPane: View {
    @AppStorage(Preferences.Key.clipboardEnabled) private var clipboardEnabled = true
    @AppStorage(Preferences.Key.clipboardMaxItems) private var clipboardMax = 100
    @AppStorage(Preferences.Key.otpPeekEnabled) private var otpPeek = true

    var body: some View {
        Section {
            Toggle("Lưu lịch sử clipboard", isOn: $clipboardEnabled)
            Stepper("Giữ tối đa \(clipboardMax) mục (không tính mục ghim)", value: $clipboardMax, in: 10...500, step: 10)
                .disabled(!clipboardEnabled)
            Toggle("Hiện mã OTP trên notch khi vừa copy", isOn: $otpPeek).disabled(!clipboardEnabled)
        }
        Section { Text("Mục do trình quản lý mật khẩu đánh dấu \"bí mật\" sẽ không được lưu.").note() }
    }
}

struct MusicPane: View {
    @AppStorage(Preferences.Key.musicPeekEnabled) private var musicPeek = true
    @AppStorage(Preferences.Key.lyricsEnabled) private var lyricsEnabled = true

    var body: some View {
        Section {
            Toggle("Hiện ảnh bìa và thanh nhạc cạnh notch khi đang phát", isOn: $musicPeek)
            Toggle("Tải lời bài hát (LRCLIB)", isOn: $lyricsEnabled)
        }
        Section { Text("Đọc nhạc từ mọi ứng dụng (Spotify, Apple Music, trình duyệt...). Lời tải từ lrclib.net, chỉ gửi tên bài và nghệ sĩ.").note() }
    }
}

struct ClockPane: View {
    @AppStorage(Preferences.Key.worldClockZones) private var zonesSetting = ""

    private static let allZones: [String] = TimeZone.knownTimeZoneIdentifiers
        .filter { $0.contains("/") && !$0.hasPrefix("Etc/") }
        .sorted { WorldClock.city($0) < WorldClock.city($1) }

    var body: some View {
        let zones = WorldClock.decode(zonesSetting)
        Section("Thành phố") {
            ForEach(zones, id: \.self) { z in
                HStack {
                    Text(WorldClock.city(z)); Text(z).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button { zonesSetting = WorldClock.encode(zones.filter { $0 != z }) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                }
            }
            Picker("Thêm thành phố", selection: Binding(get: { "" }, set: { id in
                guard !id.isEmpty, !zones.contains(id) else { return }
                zonesSetting = WorldClock.encode(zones + [id])
            })) {
                Text("Chọn…").tag("")
                ForEach(Self.allZones, id: \.self) { Text("\(WorldClock.city($0))  (\($0))").tag($0) }
            }
        }
        Section { Text("Trang đồng hồ chia 3 cột cho 3 thành phố đầu tiên (mặc định San Francisco, New York, Shanghai; không hiện giờ Việt Nam vì menu bar đã có).").note() }
    }
}

struct TimerPane: View {
    @AppStorage(Preferences.Key.pomodoroFocusMinutes) private var focusMin = 25
    @AppStorage(Preferences.Key.pomodoroShortMinutes) private var shortMin = 5
    @AppStorage(Preferences.Key.pomodoroLongMinutes) private var longMin = 15
    @AppStorage(Preferences.Key.pomodoroCycles) private var cycles = 4
    @AppStorage(Preferences.Key.pomodoroAutoStart) private var autoStart = true
    @AppStorage(Preferences.Key.timerSoundEnabled) private var timerSound = true

    var body: some View {
        Section("Thời lượng") {
            Stepper("Tập trung \(focusMin) phút", value: $focusMin, in: 1...120)
            Stepper("Nghỉ ngắn \(shortMin) phút", value: $shortMin, in: 1...60)
            Stepper("Nghỉ dài \(longMin) phút", value: $longMin, in: 1...90)
            Stepper("Nghỉ dài sau \(cycles) phiên tập trung", value: $cycles, in: 2...8)
        }
        Section {
            Toggle("Tự bắt đầu phiên kế tiếp", isOn: $autoStart)
            Toggle("Phát âm báo khi hết giờ", isOn: $timerSound)
        }
    }
}

struct CalendarPane: View {
    @AppStorage(Preferences.Key.calendarPeekEnabled) private var calendarPeek = true
    @AppStorage(Preferences.Key.calendarPeekMinutes) private var calendarPeekMinutes = 10

    var body: some View {
        Section {
            Toggle("Hiện peek khi sắp có sự kiện", isOn: $calendarPeek)
            Stepper("Báo trước \(calendarPeekMinutes) phút", value: $calendarPeekMinutes, in: 1...60).disabled(!calendarPeek)
        }
        Section { Text("Cấp quyền đọc Lịch bằng nút trong trang Lịch của đảo. Sự kiện đã từ chối và đã hủy không hiện.").note() }
    }
}

struct StatsPane: View {
    @AppStorage(Preferences.Key.powerToastEnabled) private var powerToast = true

    var body: some View {
        Section {
            Toggle("Báo trên notch khi cắm sạc, rút sạc hoặc đầy pin", isOn: $powerToast)
        }
        Section { Text("Tab \"Thống kê\" hiện CPU, RAM hệ thống và pin kèm thời gian ước tính. Chỉ lấy mẫu khi tab đang mở nên không tốn tài nguyên lúc nghỉ.").note() }
    }
}

struct ControlsPane: View {
    @AppStorage(Preferences.Key.hudEnabled) private var hudEnabled = true
    @AppStorage(Preferences.Key.hudInterceptKeys) private var hudIntercept = true
    @AppStorage(Preferences.Key.hudStyle) private var hudStyle = "sides"

    var body: some View {
        Section {
            Toggle("Hiện thanh mức trên notch", isOn: $hudEnabled)
            Picker("Kiểu hiển thị", selection: $hudStyle) {
                Text("Hai bên notch").tag("sides")
                Text("Dãn xuống dưới notch").tag("below")
            }
            .disabled(!hudEnabled)
            Toggle("Chặn phím âm lượng/độ sáng để ẩn HUD của macOS", isOn: $hudIntercept).disabled(!hudEnabled)
        }
        Section { Text("Cần quyền Trợ năng. Giữ Shift+Option khi bấm để chỉnh từng nấc nhỏ. Tắt mục này nếu phím bấm hoạt động lạ, macOS sẽ tự xử lý phím như bình thường.").note() }
    }
}

struct NotificationsPane: View {
    @AppStorage(Preferences.Key.notificationsEnabled) private var notificationsEnabled = true
    @AppStorage(Preferences.Key.notificationsClearSidebar) private var clearSidebar = true
    @AppStorage(Preferences.Key.notificationsAvatars) private var avatars = true

    var body: some View {
        Section {
            Toggle("Hiện thông báo trên notch và ẩn banner gốc", isOn: $notificationsEnabled)
            Toggle("Đã hiện trên notch thì xóa khỏi Trung tâm thông báo (thanh bên)", isOn: $clearSidebar).disabled(!notificationsEnabled)
            Toggle("Hiện ảnh người gửi (avatar) thay logo app với app nhắn tin", isOn: $avatars).disabled(!notificationsEnabled)
            LabeledContent("Quyền Ghi màn hình (để lấy avatar)") {
                if CGPreflightScreenCaptureAccess() { Label("Đã cấp", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                else { Text("Chưa cấp: vẫn hiện logo app").foregroundStyle(.secondary) }
            }
            LabeledContent("Quyền Trợ năng (Accessibility)") {
                if AccessibilityPermission.isTrusted { Label("Đã cấp", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                else { Button("Cấp quyền…") { AccessibilityPermission.requestPrompt() } }
            }
        }
        Section { Text("Windify đọc banner qua Trợ năng rồi đẩy banner gốc ra ngoài màn hình. Banner được giữ ẩn khoảng 12 giây sau thông báo mới nhất, sau đó Trung tâm thông báo trở lại bình thường. Nếu banner không hiện lại, dùng menu ▸ \"Khôi phục Notification Center\".").note() }
        Section { Text("Avatar lấy bằng cách chụp ô biểu tượng của banner gốc (đang nằm ngoài màn hình) nên cần quyền Ghi màn hình, và chỉ dùng khi ô đó khác logo app (Tin nhắn, Telegram, Zalo, Discord, WhatsApp, Slack... nếu banner có ảnh người gửi). Không có quyền hoặc banner chỉ có logo thì vẫn hiện logo như cũ. Ảnh chỉ nằm trong bộ nhớ.").note() }
        Section { Text("Xóa khỏi thanh bên nghĩa là thông báo biến mất hẳn sau khi hiện ở notch (đóng banner bằng hành động \"Đóng\" của chính macOS). Thông báo có nút trả lời được giữ cho tới khi bạn trả lời xong hoặc đảo thu lại; nếu banner đã hết hạn thì nó bị xóa lần tới khi bạn mở Trung tâm thông báo.").note() }
    }
}

struct LockPane: View {
    @AppStorage(Preferences.Key.lockEnabled) private var lockEnabled = true
    @AppStorage(Preferences.Key.lockMusicEnabled) private var lockMusic = true
    @AppStorage(Preferences.Key.lockMusicY) private var lockMusicY = 0.70
    @AppStorage(Preferences.Key.lockCardBlur) private var cardBlur = CAGlassCardView.defaultBlur

    var body: some View {
        Section("Thẻ nhạc: độ mờ kính") {
            LockCardPreviewArea()
            LabeledContent("Độ mờ: \(cardBlur < 0.05 ? "trong suốt" : String(format: "%.1f", cardBlur))") { Slider(value: $cardBlur, in: 0...12) }
                .disabled(!CAGlassCard.isAvailable)
            if !CAGlassCard.isAvailable { Text("Kính bẻ cong chưa dùng được trên phiên bản macOS này nên thẻ dùng kính Apple (không chỉnh được độ mờ).").note() }
            HStack { Spacer(); Button("Đặt lại") { cardBlur = CAGlassCardView.defaultBlur }.disabled(cardBlur == CAGlassCardView.defaultBlur) }
        }
        Section {
            Toggle("Hiện Windify trên màn hình khóa", isOn: $lockEnabled)
            Toggle("Thẻ nhạc + chế độ nghệ thuật trên màn hình khóa", isOn: $lockMusic).disabled(!lockEnabled)
            LabeledContent("Vị trí thẻ nhạc: \(Int(lockMusicY * 100))% từ mép trên") { Slider(value: $lockMusicY, in: 0.1...0.9) }.disabled(!lockEnabled)
        }
        Section { Text("Dùng menu ▸ \"Xem thử màn hình khóa\" để xem và chỉnh vị trí mà không cần khóa máy. Lớp phủ dùng API riêng của macOS (SkyLight).").note() }
    }
}


/// Khung xem thử: nền sặc sỡ có chữ và đường kẻ (để thấy rõ độ mờ) + thẻ nhạc giả. Kính lấy mẫu chính nền này vì nó nằm trong cùng cửa sổ, ngay phía sau thẻ.
private struct LockCardPreviewArea: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.98, green: 0.62, blue: 0.3), Color(red: 0.9, green: 0.3, blue: 0.5), Color(red: 0.25, green: 0.35, blue: 0.9)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 0) {
                ForEach(0..<28, id: \.self) { i in Rectangle().fill(i % 2 == 0 ? Color.white.opacity(0.28) : Color.clear).frame(width: 9) }
            }
            VStack(spacing: 22) {
                ForEach(0..<3, id: \.self) { _ in
                    Text("Hình nền mẫu 0123456789").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                }
            }
            LockCardPreview()
        }
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
