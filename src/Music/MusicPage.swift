import SwiftUI

/// Trang nhạc: vừa là trang cố định (tab ♫) vừa là activity "đang phát" hiện ở hai bên notch.
@MainActor
final class MusicPage: IslandActivity {
    let id = "page.music"
    let priority = 30
    let symbol = "music.note"
    let store: NowPlayingStore

    init(store: NowPlayingStore) { self.store = store }

    var peekExtraWidth: CGFloat { 38 }
    var expandedSize: CGSize {
        store.lyricsVisible && store.info != nil ? CGSize(width: 540, height: 348) : CGSize(width: 540, height: 136)
    }

    func leading() -> AnyView { AnyView(MusicPeekLeading(store: store)) }
    func trailing() -> AnyView { AnyView(MusicPeekTrailing(store: store)) }
    func expanded() -> AnyView { AnyView(MusicPageView(store: store)) }
}

// MARK: - Peek

private struct MusicPeekLeading: View {
    let store: NowPlayingStore
    var body: some View {
        ArtworkView(image: store.artwork, radius: 5)
            .frame(width: 22, height: 22)
            .padding(.leading, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MusicPeekTrailing: View {
    let store: NowPlayingStore
    var body: some View {
        EqualizerBars(playing: store.isPlaying, color: store.accent)
            .padding(.trailing, 10)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// Bốn thanh nhảy theo nhịp giả (không có phân tích âm thanh thật), chỉ vẽ lại ~8 lần/giây để rẻ.
struct EqualizerBars: View {
    let playing: Bool
    let color: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.12)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2.5) {
                ForEach(0..<4, id: \.self) { i in
                    Capsule().fill(color)
                        .frame(width: 2.5, height: playing ? 4 + 11 * abs(sin(t * 3.3 + Double(i) * 1.9)) : 3)
                }
            }
            .frame(height: 16)
            .animation(.easeInOut(duration: 0.12), value: ctx.date)
        }
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let radius: CGFloat
    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Color.white.opacity(0.12)
                Image(systemName: "music.note").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Trang mở rộng

private struct MusicPageView: View {
    let store: NowPlayingStore
    @AppStorage(Preferences.Key.islandGlass) private var glass = false
    @State private var scrub: Double?

    var body: some View {
        Group {
            if let info = store.info {
                player(info)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "music.note").font(.system(size: 24))
                    Text("Chưa có nhạc đang phát").font(.system(size: 13, weight: .medium))
                    Text("Phát nhạc từ Spotify, Apple Music, YouTube... nó sẽ hiện ở đây")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.bottom, 12)
        .background(alignment: .topLeading) {
            // Ánh màu của ảnh bìa lan nhẹ từ góc trên trái, tràn ra ngoài trang (hình đảo sẽ cắt) để không lộ mép hình chữ nhật.
            RadialGradient(colors: [store.accent.opacity(store.info == nil ? 0 : (glass ? 0.0 : 0.32)), .clear],
                           center: .center, startRadius: 0, endRadius: 330)
                .frame(width: 660, height: 660)
                .offset(x: -190, y: -330)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func player(_ info: NowPlayingInfo) -> some View {
        VStack(spacing: store.lyricsVisible ? 8 : 0) {
            HStack(alignment: .center, spacing: 14) {
                ArtworkView(image: store.artwork, radius: store.lyricsVisible ? 10 : 14)
                    .frame(width: store.lyricsVisible ? 56 : 100, height: store.lyricsVisible ? 56 : 100)
                    .shadow(color: store.accent.opacity(0.35), radius: 10, y: 4)
                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text(subtitle(info)).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    if !store.lyricsVisible { miniLyric }
                    Spacer(minLength: 0)
                    if !store.lyricsVisible { progress(info); controls(info) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if store.lyricsVisible { controls(info) }
            }
            .frame(height: store.lyricsVisible ? 56 : 100)
            if store.lyricsVisible {
                progress(info)
                LyricsView(store: store)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .padding(.top, 16)
    }

    private func subtitle(_ i: NowPlayingInfo) -> String {
        [i.artist, i.album].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Dòng lời đang hát, hiện dưới tên bài khi chưa mở khung lời.
    @ViewBuilder private var miniLyric: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let lines = store.lyrics.syncedLines
            if let i = store.currentLyricIndex(at: ctx.date), !lines[i].text.isEmpty {
                Text(lines[i].text).id(i)
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(glass ? store.accent.mix(with: .white, by: 0.55) : store.accent).lineLimit(1)
                    .transition(.blurReplace)
            } else {
                Text(" ").font(.system(size: 12))
            }
        }
        .animation(.smooth(duration: 0.25), value: store.currentLyricIndex())
    }

    private func progress(_ info: NowPlayingInfo) -> some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let pos = scrub ?? store.position(at: ctx.date)
            HStack(spacing: 8) {
                Text(format(pos)).frame(width: 36, alignment: .trailing)
                ProgressBar(value: info.duration > 0 ? pos / info.duration : 0, color: store.accent,
                            enabled: info.duration > 0) { frac in
                    scrub = frac * info.duration
                } onCommit: { frac in
                    store.seek(to: frac * info.duration)
                    scrub = nil
                }
                Text(info.duration > 0 ? "-" + format(max(0, info.duration - pos)) : "--:--").frame(width: 40, alignment: .leading)
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
        }
    }



    private func controls(_ info: NowPlayingInfo) -> some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                roundButton("backward.fill", enabled: info.supports(.previous)) { store.previous() }
                roundButton(info.playing ? "pause.fill" : "play.fill", size: 34, enabled: true) { store.togglePlayPause() }
                roundButton("forward.fill", enabled: info.supports(.next)) { store.next() }
                Spacer(minLength: 0)
                Button { withAnimation(.smooth(duration: 0.3)) { store.lyricsVisible.toggle() } } label: {
                    Image(systemName: "quote.bubble.fill").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(store.lyricsVisible ? store.accent : .white.opacity(0.7))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .glassEffect(store.lyricsVisible ? .regular.tint(store.accent.opacity(0.25)).interactive() : .clear.interactive(), in: .circle)
            }
        }
        .frame(width: store.lyricsVisible ? 190 : nil)
    }

    private func roundButton(_ symbol: String, size: CGFloat = 30, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size > 30 ? 14 : 12, weight: .bold))
                .foregroundStyle(.white.opacity(enabled ? 1 : 0.3))
                .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .glassEffect(size > 30 ? .regular.interactive() : .clear.interactive(), in: .circle)
    }

    private func format(_ s: Double) -> String {
        let t = Int(max(0, s).rounded(.down))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Thanh tiến độ kéo để tua.
private struct ProgressBar: View {
    let value: Double
    let color: Color
    let enabled: Bool
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let f = min(1, max(0, value))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(color).frame(width: max(0, w * f))
            }
            .frame(height: dragging ? 7 : 4)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    guard enabled else { return }
                    dragging = true
                    onScrub(min(1, max(0, g.location.x / w)))
                }
                .onEnded { g in
                    guard enabled else { return }
                    dragging = false
                    onCommit(min(1, max(0, g.location.x / w)))
                })
            .animation(.smooth(duration: 0.15), value: dragging)
        }
        .frame(height: 16)
    }
}

// MARK: - Lời

struct LyricsView: View {
    let store: NowPlayingStore
    var fontSize: CGFloat = 20
    var lineSpacing: CGFloat = 12

    var body: some View {
        switch store.lyrics {
        case .idle, .notFound:
            message("Không tìm thấy lời cho bài này", "text.badge.xmark")
        case .loading:
            VStack { ProgressView().controlSize(.small).tint(.white) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .plain(let text):
            ScrollView { Text(text).font(.system(size: max(14, fontSize * 0.7), weight: .medium)).foregroundStyle(.white.opacity(0.85))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8) }
                .scrollIndicators(.hidden)
        case .synced(let lines):
            SyncedLyrics(store: store, lines: lines, fontSize: fontSize, lineSpacing: lineSpacing)
        }
    }

    private func message(_ text: String, _ symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 20))
            Text(text).font(.system(size: 12))
        }
        .foregroundStyle(.white.opacity(0.5))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SyncedLyrics: View {
    let store: NowPlayingStore
    let lines: [LyricLine]
    var fontSize: CGFloat = 20
    var lineSpacing: CGFloat = 12

    var body: some View {
        // TimelineView chỉ tính dòng hiện tại; danh sách (mọi dòng, mỗi dòng có blur) là view Equatable nên chỉ được dựng lại
        // khi dòng hiện tại đổi (vài giây một lần), không phải 4 lần mỗi giây.
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            SyncedLyricsList(store: store, lines: lines, current: store.currentLyricIndex(at: ctx.date),
                             fontSize: fontSize, lineSpacing: lineSpacing)
                .equatable()
        }
    }
}

private struct SyncedLyricsList: View, Equatable {
    let store: NowPlayingStore
    let lines: [LyricLine]
    let current: Int?
    let fontSize: CGFloat
    let lineSpacing: CGFloat

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.current == b.current && a.fontSize == b.fontSize && a.lineSpacing == b.lineSpacing && a.lines == b.lines && a.store === b.store
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: lineSpacing) {
                    Color.clear.frame(height: 40)
                    ForEach(lines.indices, id: \.self) { i in
                        let isCurrent = i == current
                        Text(lines[i].text.isEmpty ? "♪" : lines[i].text)
                            .font(.system(size: fontSize, weight: .bold))
                            .foregroundStyle(isCurrent ? Color.white : Color.white.opacity(0.32))
                            .blur(radius: isCurrent ? 0 : (current.map { abs($0 - i) > 2 } ?? true ? 1.6 : 0.8))
                            .scaleEffect(isCurrent ? 1 : 0.94, anchor: .leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { store.seek(to: max(0, lines[i].time)) }
                            .id(i)
                    }
                    Color.clear.frame(height: 80)
                }
                .animation(.smooth(duration: 0.35), value: current)
            }
            .scrollIndicators(.hidden)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.18),
                                         .init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .onChange(of: current) { _, new in
                guard let new else { return }
                withAnimation(.smooth(duration: 0.5)) { proxy.scrollTo(new, anchor: UnitPoint(x: 0.5, y: 0.32)) }
            }
        }
    }
}
