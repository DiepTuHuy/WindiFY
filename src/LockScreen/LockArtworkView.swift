import SwiftUI

/// Chế độ nghệ thuật toàn màn hình. Mở ra từ thẻ nhạc: khung bo góc của thẻ nở ra phủ kín màn hình (spring), ảnh bìa bay từ ô nhỏ
/// trên thẻ tới vị trí lớn, phần còn lại hiện lên sau một nhịp. Nền là chính ảnh bìa của bài, nhòe nhẹ và trôi chậm.
struct LockArtworkView: View {
    let model: LockScreenModel
    let store: NowPlayingStore
    /// Khung thẻ nhạc và ô ảnh bìa nhỏ trên đó, theo tọa độ của view này (gốc ở góc trên trái).
    let fromCard: CGRect
    let fromArt: CGRect

    @State private var open = false
    @State private var finalArt: CGRect = .zero

    private static let spring = Animation.spring(response: 0.62, dampingFraction: 0.84)
    /// Thời gian cho lò xo thu về lắng xuống hẳn (response 0,62s, damping 0,84 -> ~1,0s) + dư; controller gỡ cửa sổ SAU khoảng này.
    static let closeDuration: Double = 1.1

    var body: some View {
        GeometryReader { geo in
            let full = CGRect(origin: .zero, size: geo.size)
            let rect = open ? full : fromCard
            let art = min(geo.size.height * 0.46, geo.size.width * 0.28)

            ZStack(alignment: .topLeading) {
                background(geo.size)
                    // Lúc mở: hiện ngay theo khung nở. Lúc thu: giữ nguyên trong lúc khung co rồi tan dần ở nửa sau, để lộ thẻ nhạc nằm dưới
                    // (cùng ảnh bìa ở đúng ô nhỏ) thay vì bị cắt cụt/đổi nền đột ngột khi cửa sổ bị gỡ.
                    .opacity(open ? 1 : 0)
                    .animation(open ? .easeOut(duration: 0.12) : .easeIn(duration: 0.4).delay(0.4), value: open)

                HStack(alignment: .center, spacing: geo.size.width * 0.06) {
                    VStack(spacing: 18) {
                        // Ảnh bìa: đo vị trí cuối trên một khung trong suốt KHÔNG bị biến đổi (nếu đo ngay trên ảnh đang scale/offset thì giá trị đo
                        // lại đổi theo chính phép biến đổi → vòng phản hồi, CPU 70%+). Ảnh thật nằm trong overlay nên bay từ/về ô nhỏ trên thẻ nhạc.
                        Color.clear
                            .frame(width: art, height: art)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("lockArt")) } action: { finalArt = $0 }
                            .overlay {
                                ArtworkView(image: store.artwork, radius: open ? 26 : 14)
                                    .scaleEffect(open || finalArt.width == 0 ? 1 : fromArt.width / finalArt.width, anchor: .center)
                                    .offset(open || finalArt.width == 0 ? .zero : CGSize(width: fromArt.midX - finalArt.midX, height: fromArt.midY - finalArt.midY))
                                    // Scale/offset/bo góc đi cùng spring với khung nở (animation ngay sau chúng chỉ phủ phần đứng trước nó),
                                    // còn opacity/bóng có animation riêng — bản cũ dùng chung easeOut 0,1s nên ảnh "nhảy" về chỗ cuối trong 0,1s thay vì bay.
                                    .animation(Self.spring, value: open)
                                    .shadow(color: .black.opacity(open ? 0.5 : 0), radius: 30, y: 14)
                                    .opacity(open ? 1 : 0)
                                    .animation(open ? .easeOut(duration: 0.1) : .easeIn(duration: 0.2).delay(0.55), value: open)
                            }
                        if let info = store.info {
                            VStack(spacing: 14) {
                                VStack(spacing: 4) {
                                    Text(info.title).font(.system(size: 24, weight: .bold)).lineLimit(2).multilineTextAlignment(.center)
                                    Text(info.artist).font(.system(size: 17)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                                }
                                .frame(width: art + 40)
                                controls(info)
                            }
                            .modifier(Reveal(open: open, delay: 0.16))
                        }
                    }
                    LyricsView(store: store, fontSize: 36, lineSpacing: 20)
                        .frame(maxWidth: .infinity, maxHeight: geo.size.height * 0.78)
                        .modifier(Reveal(open: open, delay: 0.24))
                }
                .padding(.horizontal, geo.size.width * 0.09)
                .foregroundStyle(.white)

                VStack {
                    HStack {
                        Spacer()
                        Button { model.setArtworkMode(false) } label: {
                            Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 44, height: 44).contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .lockGlass(.regular.interactive(), in: Circle())
                    }
                    Spacer()
                }
                .padding(28)
                .modifier(Reveal(open: open, delay: 0.3))
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            // Khung cắt nở từ thẻ nhạc ra toàn màn hình.
            .mask(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: open ? 0 : 32, style: .continuous)
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
            }
            .animation(Self.spring, value: open)
        }
        .coordinateSpace(name: "lockArt")
                .task {
            // Chờ có khung cuối của ảnh bìa (đo xong) rồi mới mở, để ảnh bìa BẮT ĐẦU từ đúng ô nhỏ trên thẻ nhạc (tối đa 0,3s).
            for _ in 0..<20 where finalArt.width == 0 { try? await Task.sleep(for: .milliseconds(15)) }
            open = true
        }
        .onChange(of: model.artworkMode) { _, on in open = on }
        .ignoresSafeArea()
    }

    /// Chính ảnh bìa làm nền: nhòe vừa phải để vẫn nhận ra, đậm màu, trôi chậm; phủ tối nhẹ cho lời dễ đọc.
    private func background(_ size: CGSize) -> some View {
        ZStack {
            Color.black
            if let img = store.artwork {
                DriftingArtwork(image: img, size: size)
            } else {
                LinearGradient(colors: [store.accent.opacity(0.7), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            LinearGradient(colors: [.black.opacity(0.18), .black.opacity(0.52)], startPoint: .top, endPoint: .bottom)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
    }

    private func controls(_ info: NowPlayingInfo) -> some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 18) {
                LockControlButton(symbol: "backward.fill", size: 46) { store.previous() }
                LockControlButton(symbol: info.playing ? "pause.fill" : "play.fill", prominent: true, size: 58) { store.togglePlayPause() }
                LockControlButton(symbol: "forward.fill", size: 46) { store.next() }
            }
        }
    }
}

/// Hiện dần (mờ + nhòe + nhích lên) sau một nhịp trễ khi mở; biến mất ngay khi đóng để khỏi đè lên khung đang co.
private struct Reveal: ViewModifier {
    let open: Bool
    let delay: Double
    func body(content: Content) -> some View {
        content
            .opacity(open ? 1 : 0)
            .blur(radius: open ? 0 : 12)
            .offset(y: open ? 0 : 16)
            .animation(open ? .smooth(duration: 0.5).delay(delay) : .easeOut(duration: 0.22), value: open)
    }
}

/// Ảnh bìa phủ kín, nhòe 38pt, phóng to và trôi chậm qua lại. Nhòe được rasterize một lần rồi chỉ biến đổi nên rẻ.
private struct DriftingArtwork: View {
    let image: NSImage
    let size: CGSize
    @State private var drift = false

    var body: some View {
        let side = max(size.width, size.height)
        Image(nsImage: image)
            .resizable().aspectRatio(contentMode: .fill)
            .frame(width: side, height: side)
            .blur(radius: 38)
            .saturation(1.35)
            .drawingGroup()
            .scaleEffect(drift ? 1.5 : 1.22)
            .rotationEffect(.degrees(drift ? 5 : -5))
            .offset(x: drift ? -side * 0.05 : side * 0.05, y: drift ? side * 0.03 : -side * 0.03)
            .frame(width: size.width, height: size.height)
            .clipped()
            .onAppear { withAnimation(.easeInOut(duration: 22).repeatForever(autoreverses: true)) { drift = true } }
    }
}
