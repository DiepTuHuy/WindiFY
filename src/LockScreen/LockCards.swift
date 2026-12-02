import SwiftUI

/// `glassEffect` thật; khi đặt WINDIFY_NO_GLASS (chỉ để chụp ảnh debug, vì chữ nằm trong kính không hiện trong ảnh chụp) thì thay bằng nền mờ đơn giản.
extension View {
    @ViewBuilder
    func lockGlass<S: Shape>(_ glass: Glass = .regular, in shape: S) -> some View {
        if ProcessInfo.processInfo.environment["WINDIFY_NO_GLASS"] != nil {
            self.background(shape.fill(Color.black.opacity(0.55)))
        } else {
            self.glassEffect(glass, in: shape)
        }
    }
}

/// Nền thẻ: kính bẻ cong dựng bằng bộ ghép hình (cùng kiểu với kính của đảo, không cần quyền gì); thiếu thì dùng kính Apple công khai như trước.
struct LockCardBackground: ViewModifier {
    let cornerRadius: CGFloat
    /// Độ mờ do người dùng chọn (Cài đặt > Màn hình khóa).
    @AppStorage(Preferences.Key.lockCardBlur) private var blur = CAGlassCardView.defaultBlur
    func body(content: Content) -> some View {
        if CAGlassCard.isAvailable, ProcessInfo.processInfo.environment["WINDIFY_NO_GLASS"] == nil {
            content.background { CAGlassCard(cornerRadius: cornerRadius, blur: blur) }
        } else {
            content.lockGlass(.regular.tint(.black.opacity(0.16)), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

private let cardAnimation = Animation.smooth(duration: 0.5)

private extension View {
    /// Hiện/ẩn kiểu "nổi lên": mờ + phóng nhẹ.
    func lockAppear(_ visible: Bool) -> some View {
        self.opacity(visible ? 1 : 0).scaleEffect(visible ? 1 : 0.94).blur(radius: visible ? 0 : 10).animation(cardAnimation, value: visible)
    }
}

// MARK: - Thẻ nhạc

struct LockMusicCard: View {
    let model: LockScreenModel
    let store: NowPlayingStore

    var body: some View {
        Group {
            if let info = store.info {
                HStack(spacing: 14) {
                    ArtworkView(image: store.artwork, radius: 14).frame(width: 74, height: 74)
                        .shadow(color: store.accent.opacity(0.4), radius: 10, y: 4)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(info.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        Text(info.artist).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                        progress(info)
                        controls(info)
                    }
                    Button { model.setArtworkMode(true) } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85)).frame(width: 32, height: 32).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .lockGlass(.clear.interactive(), in: Circle())
                }
                .foregroundStyle(.white)
                .padding(16)
                .modifier(LockCardBackground(cornerRadius: 30))
                .padding(20)
            }
        }
        .lockAppear(model.visible && store.info != nil)
    }

    private func progress(_ info: NowPlayingInfo) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let f = info.duration > 0 ? min(1, store.position(at: ctx.date) / info.duration) : 0
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(.white.opacity(0.9)).frame(width: geo.size.width * f)
                }
            }
            .frame(height: 4)
        }
        .padding(.vertical, 3)
    }

    private func controls(_ info: NowPlayingInfo) -> some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 10) {
                LockControlButton(symbol: "backward.fill") { store.previous() }
                LockControlButton(symbol: info.playing ? "pause.fill" : "play.fill", prominent: true) { store.togglePlayPause() }
                LockControlButton(symbol: "forward.fill") { store.next() }
            }
        }
    }
}

struct LockControlButton: View {
    let symbol: String
    var prominent = false
    var size: CGFloat = 30
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(.white)
                .frame(width: size, height: size).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .lockGlass(prominent ? .regular.interactive() : .clear.interactive(), in: Circle())
    }
}


// MARK: - Bản xem thử trong Cài đặt

/// Thẻ nhạc giả cùng bố cục và cùng nền kính với thẻ thật, để xem độ mờ mà không cần khóa máy. Đặt TRÊN một nền có hoa văn (do nơi gọi vẽ).
struct LockCardPreview: View {
    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.86, green: 0.25, blue: 0.35), Color(red: 0.32, green: 0.2, blue: 0.75)], startPoint: .bottomLeading, endPoint: .topTrailing))
                .frame(width: 74, height: 74)
            VStack(alignment: .leading, spacing: 4) {
                Text("Tên bài hát").font(.system(size: 15, weight: .semibold))
                Text("Nghệ sĩ").font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.65))
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2)); Capsule().fill(.white.opacity(0.9)).frame(width: 90)
                }.frame(height: 4).padding(.vertical, 3)
                HStack(spacing: 14) {
                    Image(systemName: "backward.fill"); Image(systemName: "pause.fill"); Image(systemName: "forward.fill")
                }.font(.system(size: 14, weight: .bold))
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(16)
        .modifier(LockCardBackground(cornerRadius: 30))
        .frame(width: 330)
    }
}
