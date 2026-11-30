import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @AppStorage(Preferences.Key.hoverEnabled) private var hoverEnabled = true
    @AppStorage(Preferences.Key.hoverOpenDelay) private var openDelay = 0.12
    @AppStorage(Preferences.Key.hoverCloseDelay) private var closeDelay = 0.12
    @AppStorage(Preferences.Key.transientSeconds) private var transientSeconds = 4.5
    @AppStorage(Preferences.Key.clipboardEnabled) private var clipboardEnabled = true
    @AppStorage(Preferences.Key.clipboardMaxItems) private var clipboardMax = 100
    @AppStorage(Preferences.Key.otpPeekEnabled) private var otpPeek = true
    @AppStorage(Preferences.Key.musicPeekEnabled) private var musicPeek = true
    @AppStorage(Preferences.Key.lyricsEnabled) private var lyricsEnabled = true
    @AppStorage(Preferences.Key.worldClockZones) private var zonesSetting = ""
    @AppStorage(Preferences.Key.pomodoroFocusMinutes) private var focusMin = 25
    @AppStorage(Preferences.Key.pomodoroShortMinutes) private var shortMin = 5
    @AppStorage(Preferences.Key.pomodoroLongMinutes) private var longMin = 15
    @AppStorage(Preferences.Key.pomodoroCycles) private var cycles = 4
    @AppStorage(Preferences.Key.pomodoroAutoStart) private var autoStart = true
    @AppStorage(Preferences.Key.timerSoundEnabled) private var timerSound = true
    @AppStorage(Preferences.Key.calendarPeekEnabled) private var calendarPeek = true
    @AppStorage(Preferences.Key.calendarPeekMinutes) private var calendarPeekMinutes = 10
    @AppStorage(Preferences.Key.lockEnabled) private var lockEnabled = true
    @AppStorage(Preferences.Key.lockMusicEnabled) private var lockMusic = true
    @AppStorage(Preferences.Key.lockMusicY) private var lockMusicY = 0.70
    @AppStorage(Preferences.Key.notificationsEnabled) private var notificationsEnabled = true
    @AppStorage(Preferences.Key.hudEnabled) private var hudEnabled = true
    @AppStorage(Preferences.Key.hudInterceptKeys) private var hudIntercept = true
    @AppStorage(Preferences.Key.islandGlass) private var islandGlass = false
    @AppStorage(Preferences.Key.islandLens) private var islandLens = false
    @State private var screenAccess = ScreenBackdrop.hasPermission
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Chung") {
                Toggle("Khởi động cùng macOS", isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }))
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            }
            Section("Giao diện") {
                Picker("Liquid Glass cho đảo khi mở rộng", selection: Binding(
                    get: { islandLens ? "lens" : (islandGlass ? "system" : "off") },
                    set: { v in islandLens = (v == "lens"); islandGlass = (v == "system") })) {
                    Text("Tắt (đen đặc)").tag("off")
                    Text("Kính của macOS").tag("system")
                    Text("Kính bẻ cong (tự dựng)").tag("lens")
                }
                if islandLens {
                    LabeledContent("Quyền Ghi màn hình") {
                        if screenAccess { Label("Đã cấp", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                        else { Button("Cấp quyền…") { ScreenBackdrop.requestPermission() } }
                    }
                    .onAppear { screenAccess = ScreenBackdrop.hasPermission }
                }
                Text("Phía trên vẫn đen để liền với notch, chuyển dần xuống nửa dưới là kính. \"Kính của macOS\" dùng vật liệu hệ thống (mờ, viền sáng). \"Kính bẻ cong\" tự chụp hình nằm sau đảo rồi bẻ cong ánh sáng ở mép trên bất kỳ hình nào; cần quyền Ghi màn hình, chỉ chụp lúc đảo đang mở và chỉ vùng của đảo. Chưa có quyền thì đảo giữ nền đen. Sau khi cấp quyền có thể phải chạy lại Windify.")
                    .font(.caption).foregroundStyle(.secondary)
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
            Section("Clipboard") {
                Toggle("Lưu lịch sử clipboard", isOn: $clipboardEnabled)
                Stepper("Giữ tối đa \(clipboardMax) mục (không tính mục ghim)", value: $clipboardMax, in: 10...500, step: 10)
                    .disabled(!clipboardEnabled)
                Toggle("Hiện mã OTP trên notch khi vừa copy", isOn: $otpPeek).disabled(!clipboardEnabled)
                Text("Mục do trình quản lý mật khẩu đánh dấu \"bí mật\" sẽ không được lưu.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Nhạc") {
                Toggle("Hiện ảnh bìa và thanh nhạc cạnh notch khi đang phát", isOn: $musicPeek)
                Toggle("Tải lời bài hát (LRCLIB)", isOn: $lyricsEnabled)
                Text("Đọc nhạc từ mọi ứng dụng (Spotify, Apple Music, trình duyệt...). Lời tải từ lrclib.net, chỉ gửi tên bài và nghệ sĩ.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Đồng hồ thế giới") {
                let zones = WorldClock.decode(zonesSetting)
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
                Text("Trang đồng hồ hiện tối đa 3 thành phố đầu tiên.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Hẹn giờ & Pomodoro") {
                Stepper("Tập trung \(focusMin) phút", value: $focusMin, in: 1...120)
                Stepper("Nghỉ ngắn \(shortMin) phút", value: $shortMin, in: 1...60)
                Stepper("Nghỉ dài \(longMin) phút", value: $longMin, in: 1...90)
                Stepper("Nghỉ dài sau \(cycles) phiên tập trung", value: $cycles, in: 2...8)
                Toggle("Tự bắt đầu phiên kế tiếp", isOn: $autoStart)
                Toggle("Phát âm báo khi hết giờ", isOn: $timerSound)
            }
            Section("Lịch") {
                Toggle("Hiện peek khi sắp có sự kiện", isOn: $calendarPeek)
                Stepper("Báo trước \(calendarPeekMinutes) phút", value: $calendarPeekMinutes, in: 1...60).disabled(!calendarPeek)
                Text("Cấp quyền đọc Lịch bằng nút trong trang Lịch của đảo. Sự kiện đã từ chối và đã hủy không hiện.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Màn hình khóa") {
                Toggle("Hiện Windify trên màn hình khóa", isOn: $lockEnabled)
                Toggle("Thẻ nhạc + chế độ nghệ thuật trên màn hình khóa", isOn: $lockMusic).disabled(!lockEnabled)
                LabeledContent("Vị trí thẻ nhạc: \(Int(lockMusicY * 100))% từ mép trên") { Slider(value: $lockMusicY, in: 0.1...0.9) }.disabled(!lockEnabled)
                Text("Dùng menu ▸ \"Xem thử màn hình khóa\" để xem và chỉnh vị trí mà không cần khóa máy. Lớp phủ dùng API riêng của macOS (SkyLight).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Thông báo hệ thống") {
                Toggle("Hiện thông báo trên notch và ẩn banner gốc", isOn: $notificationsEnabled)
                LabeledContent("Quyền Trợ năng (Accessibility)") {
                    if AccessibilityPermission.isTrusted { Label("Đã cấp", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                    else { Button("Cấp quyền…") { AccessibilityPermission.requestPrompt() } }
                }
                Text("Windify đọc banner qua Trợ năng rồi đẩy banner gốc ra ngoài màn hình. Banner được giữ ẩn khoảng 12 giây sau thông báo mới nhất, sau đó Trung tâm thông báo trở lại bình thường. Nếu banner không hiện lại, dùng menu ▸ \"Khôi phục Notification Center\".")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Âm lượng & độ sáng") {
                Toggle("Hiện thanh mức trên notch", isOn: $hudEnabled)
                Toggle("Chặn phím âm lượng/độ sáng để ẩn HUD của macOS", isOn: $hudIntercept).disabled(!hudEnabled)
                Text("Cần quyền Trợ năng. Giữ Shift+Option khi bấm để chỉnh từng nấc nhỏ. Tắt mục này nếu phím bấm hoạt động lạ, macOS sẽ tự xử lý phím như bình thường.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Thông báo nhanh") {
                LabeledContent("Hiện trong: \(transientSeconds, format: .number.precision(.fractionLength(1)))s") {
                    Slider(value: $transientSeconds, in: 2...10)
                }
            }
            Section {
                Text("Windify chỉ hiện trên màn hình built-in có notch.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 1200)
    }

    private static let allZones: [String] = TimeZone.knownTimeZoneIdentifiers
        .filter { $0.contains("/") && !$0.hasPrefix("Etc/") }
        .sorted { WorldClock.city($0) < WorldClock.city($1) }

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
