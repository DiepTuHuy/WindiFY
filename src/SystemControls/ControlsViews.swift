import SwiftUI

/// Thanh trượt mức (âm lượng / độ sáng): kéo để chỉnh.
struct LevelSlider: View {
    let value: Float
    let tint: Color
    let enabled: Bool
    let onChange: (Float) -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let f = CGFloat(min(max(value, 0), 1))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(tint).frame(width: max(8, w * f))
            }
            .frame(height: dragging ? 10 : 7)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    guard enabled else { return }
                    dragging = true
                    onChange(Float(min(max(g.location.x / w, 0), 1)))
                }
                .onEnded { _ in dragging = false })
            .animation(.smooth(duration: 0.15), value: dragging)
        }
        .frame(height: 22)
        .opacity(enabled ? 1 : 0.4)
    }
}

/// Hai thanh âm lượng + độ sáng.
struct LevelSlidersView: View {
    let controls: SystemControlsStore
    var body: some View {
        VStack(spacing: 14) {
            row(symbol: SystemControlsStore.volumeSymbol(level: controls.volume, muted: controls.muted),
                value: controls.muted ? 0 : controls.volume, tint: .white, enabled: controls.canControlVolume) { controls.setVolume($0) }
            row(symbol: SystemControlsStore.brightnessSymbol(level: controls.brightness),
                value: controls.brightness, tint: Color(red: 1, green: 0.85, blue: 0.35), enabled: controls.canControlBrightness) { controls.setBrightness($0) }
        }
    }

    private func row(symbol: String, value: Float, tint: Color, enabled: Bool, set: @escaping (Float) -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).frame(width: 22)
                .foregroundStyle(.white.opacity(0.9)).contentTransition(.symbolEffect(.replace))
            LevelSlider(value: value, tint: tint, enabled: enabled, onChange: set)
            Text("\(Int((value * 100).rounded()))").font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55)).frame(width: 26, alignment: .trailing)
        }
    }
}

// MARK: - HUD trên notch

/// Thanh mức hiện hai bên notch khi bấm phím âm lượng / độ sáng (thay HUD của macOS).
@MainActor
final class LevelHUDActivity: IslandActivity {
    let id = "hud.level"
    let priority = 90
    let symbol = "speaker.wave.2.fill"
    let controls: SystemControlsStore
    /// Đọc từ cài đặt mỗi lần đảo bố cục, nên đổi kiểu có hiệu lực ngay ở lần bấm phím kế tiếp.
    static var isBelowStyle: Bool { UserDefaults.standard.string(forKey: Preferences.Key.hudStyle) == "below" }
    var peekExtraWidth: CGFloat { Self.isBelowStyle ? 0 : 78 }
    var peekExtraHeight: CGFloat { Self.isBelowStyle ? 36 : 0 }
    var expandedSize: CGSize { CGSize(width: 500, height: 100) }

    init(controls: SystemControlsStore) { self.controls = controls }

    func leading() -> AnyView { Self.isBelowStyle ? AnyView(EmptyView()) : AnyView(HUDLeading(controls: controls)) }
    func trailing() -> AnyView { Self.isBelowStyle ? AnyView(EmptyView()) : AnyView(HUDTrailing(controls: controls)) }
    func below() -> AnyView { AnyView(HUDBelowRow(controls: controls)) }
    func expanded() -> AnyView { AnyView(LevelSlidersView(controls: controls).padding(.horizontal, 30).padding(.top, 16).padding(.bottom, 10)) }
}

private struct HUDLeading: View {
    let controls: SystemControlsStore
    var body: some View {
        let isVolume = controls.hudKind == .volume
        Image(systemName: isVolume ? SystemControlsStore.volumeSymbol(level: controls.volume, muted: controls.muted)
                                   : SystemControlsStore.brightnessSymbol(level: controls.brightness))
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(isVolume ? Color.white : Color(red: 1, green: 0.85, blue: 0.35))
            .contentTransition(.symbolEffect(.replace))
            .padding(.leading, 12).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Kiểu "dãn xuống": đảo giữ bề ngang notch, thêm một hàng dưới notch gồm biểu tượng + thanh mức + phần trăm.
private struct HUDBelowRow: View {
    let controls: SystemControlsStore
    var body: some View {
        let isVolume = controls.hudKind == .volume
        let level = isVolume ? (controls.muted ? 0 : controls.volume) : controls.brightness
        let tint = isVolume ? Color.white : Color(red: 1, green: 0.85, blue: 0.35)
        HStack(spacing: 8) {
            Image(systemName: isVolume ? SystemControlsStore.volumeSymbol(level: controls.volume, muted: controls.muted)
                                       : SystemControlsStore.brightnessSymbol(level: controls.brightness))
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 18)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    Capsule().fill(tint).frame(width: max(5, geo.size.width * CGFloat(level)))
                }
            }
            .frame(height: 5)
            .animation(.smooth(duration: 0.12), value: level)
            Text("\(Int((level * 100).rounded()))").font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(tint).frame(width: 24, alignment: .trailing)
        }
        .padding(.horizontal, 16).padding(.bottom, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HUDTrailing: View {
    let controls: SystemControlsStore
    var body: some View {
        let isVolume = controls.hudKind == .volume
        let level = isVolume ? (controls.muted ? 0 : controls.volume) : controls.brightness
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.22))
            Capsule().fill(isVolume ? Color.white : Color(red: 1, green: 0.85, blue: 0.35))
                .frame(width: max(5, 52 * CGFloat(level)))
        }
        .frame(width: 52, height: 5)
        .animation(.smooth(duration: 0.12), value: level)
        .padding(.trailing, 12).frame(maxWidth: .infinity, alignment: .trailing)
    }
}

// MARK: - Trang "Điều khiển" (âm lượng, độ sáng, chế độ)

@MainActor
final class ControlsPage: IslandActivity {
    let id = "page.controls"
    let priority = 50
    let symbol = "slider.horizontal.3"
    let controls: SystemControlsStore
    let modes: ModesStore
    var peekExtraWidth: CGFloat { 48 }
    var expandedSize: CGSize { CGSize(width: 580, height: 196) }

    init(controls: SystemControlsStore, modes: ModesStore) { self.controls = controls; self.modes = modes }

    /// Peek khi có chế độ đang bật: biểu tượng của chúng bên trái, đồng hồ đếm ngược (giữ máy thức) bên phải.
    func leading() -> AnyView { AnyView(ModeIndicatorLeading(modes: modes)) }
    func trailing() -> AnyView { AnyView(ModeIndicatorTrailing(modes: modes)) }
    func expanded() -> AnyView { AnyView(ControlsPageView(controls: controls, modes: modes)) }
}

private struct ModeIndicatorLeading: View {
    let modes: ModesStore
    var body: some View {
        HStack(spacing: 6) {
            if modes.focusOn { Image(systemName: modes.focusInfo?.symbol ?? "moon.fill").foregroundStyle(Color(red: 0.62, green: 0.55, blue: 1)) }
            if modes.keepAwake { Image(systemName: "cup.and.saucer.fill").foregroundStyle(Color(red: 1, green: 0.7, blue: 0.3)) }
            if modes.micMuted { Image(systemName: "mic.slash.fill").foregroundStyle(Color(red: 1, green: 0.38, blue: 0.35)) }
            if modes.keyboardLocked { Image(systemName: "keyboard.fill").foregroundStyle(Color(red: 0.45, green: 0.8, blue: 1)) }
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.leading, 12).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ModeIndicatorTrailing: View {
    let modes: ModesStore
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            Group {
                if let until = modes.keyboardLockUntil ?? modes.keepAwakeUntil, until > ctx.date {
                    Text(Self.short(until.timeIntervalSince(ctx.date)))
                        .font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white.opacity(0.85))
                } else { Color.clear }
            }
            .padding(.trailing, 12).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
    static func short(_ s: TimeInterval) -> String {
        let m = Int((s / 60).rounded(.up))
        return m >= 60 ? "\(m / 60)h\(String(format: "%02d", m % 60))" : "\(m)′"
    }
}

private struct ControlsPageView: View {
    let controls: SystemControlsStore
    let modes: ModesStore

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Âm lượng & độ sáng").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.5)).textCase(.uppercase)
                LevelSlidersView(controls: controls)
                Spacer(minLength: 0)
                if let m = modes.message {
                    Text(m).font(.system(size: 10.5)).foregroundStyle(.orange).lineLimit(3)
                }
            }
            .frame(width: 230)
            Rectangle().fill(.white.opacity(0.12)).frame(width: 1).padding(.vertical, 4)
            VStack(alignment: .leading, spacing: 10) {
                Text("Chế độ").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.5)).textCase(.uppercase)
                GlassEffectContainer(spacing: 8) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        tile(modes.focusInfo?.symbol ?? "moon.fill", modes.focusInfo?.name ?? "Focus", on: modes.focusOn, tint: Color(red: 0.62, green: 0.55, blue: 1)) { modes.toggleFocus() }
                        tile("cup.and.saucer.fill", "Giữ thức", on: modes.keepAwake, tint: Color(red: 1, green: 0.7, blue: 0.3)) { modes.setKeepAwake(!modes.keepAwake) }
                            .contextMenu {
                                Button("30 phút") { modes.setKeepAwake(true, minutes: 30) }
                                Button("1 giờ") { modes.setKeepAwake(true, minutes: 60) }
                                Button("2 giờ") { modes.setKeepAwake(true, minutes: 120) }
                                Button("Cho tới khi tắt") { modes.setKeepAwake(true) }
                            }
                        tile(modes.micMuted ? "mic.slash.fill" : "mic.fill", modes.micMuted ? "Mic đã tắt" : "Tắt mic", on: modes.micMuted, tint: Color(red: 1, green: 0.38, blue: 0.35)) { modes.toggleMic() }
                            .opacity(modes.micAvailable ? 1 : 0.4)
                        tile(modes.keyboardLocked ? "lock.fill" : "keyboard", modes.keyboardLocked ? "Đang khóa" : "Khóa bàn phím", on: modes.keyboardLocked, tint: Color(red: 0.45, green: 0.8, blue: 1)) { modes.toggleKeyboardLock() }
                            .contextMenu {
                                Button("2 phút") { modes.setKeyboardLock(true, minutes: 2) }
                                Button("5 phút") { modes.setKeyboardLock(true, minutes: 5) }
                                Button("10 phút") { modes.setKeyboardLock(true, minutes: 10) }
                                Button("Cho tới khi bấm mở") { modes.setKeyboardLock(true, minutes: 0) }
                            }
                        tile("display", "Tắt màn hình", on: false, tint: .white) { modes.displayOff() }
                        tile("powersleep", "Ngủ", on: false, tint: .white) { modes.sleepNow() }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 12)
    }

    private func tile(_ symbol: String, _ title: String, on: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(on ? tint : .white.opacity(0.85))
                Text(title).font(.system(size: 10.5, weight: .medium)).lineLimit(1).foregroundStyle(.white.opacity(on ? 1 : 0.75))
            }
            .frame(maxWidth: .infinity).frame(height: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(on ? .regular.tint(tint.opacity(0.35)).interactive() : .clear.interactive(), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Báo Focus bật/tắt

/// Hiện ngắn hai bên notch khi Focus đổi (bấm F6, Control Center, lịch tự động): biểu tượng + "Bật"/"Tắt".
@MainActor @Observable
final class FocusToastState {
    var change = FocusChange(mode: nil, on: false)
}

@MainActor
final class FocusToastActivity: IslandActivity {
    let id = "focus.toast"
    let priority = 92
    let symbol = "moon.fill"
    let state = FocusToastState()
    var peekExtraWidth: CGFloat { 64 }
    var expandedSize: CGSize { CGSize(width: 420, height: 90) }

    func leading() -> AnyView { AnyView(FocusToastLeading(state: state)) }
    func trailing() -> AnyView { AnyView(FocusToastTrailing(state: state)) }
    func expanded() -> AnyView { AnyView(FocusToastExpanded(state: state)) }
}

private let focusTint = Color(red: 0.62, green: 0.55, blue: 1)

private struct FocusToastLeading: View {
    let state: FocusToastState
    var body: some View {
        Image(systemName: state.change.mode?.symbol ?? "moon.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(state.change.on ? focusTint : .white.opacity(0.6))
            .padding(.leading, 12).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FocusToastTrailing: View {
    let state: FocusToastState
    var body: some View {
        Text(state.change.on ? "Bật" : "Tắt")
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
            .padding(.trailing, 12).frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct FocusToastExpanded: View {
    let state: FocusToastState
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: state.change.mode?.symbol ?? "moon.fill").font(.system(size: 28))
                .foregroundStyle(state.change.on ? focusTint : .white.opacity(0.6))
            VStack(alignment: .leading, spacing: 2) {
                Text(state.change.mode?.name ?? "Focus").font(.system(size: 16, weight: .semibold))
                Text(state.change.on ? "Đang bật" : "Đã tắt").font(.system(size: 13)).foregroundStyle(.white.opacity(0.65))
            }
        }
        .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.bottom, 12)
    }
}
