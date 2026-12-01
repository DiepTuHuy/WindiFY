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
                            .foregroundStyle(.white.opacity(0.85)).frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .lockGlass(.clear.interactive(), in: Circle())
                }
                .foregroundStyle(.white)
                .padding(16)
                .lockGlass(.regular.tint(.black.opacity(0.16)), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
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
                .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .lockGlass(prominent ? .regular.interactive() : .clear.interactive(), in: Circle())
    }
}
