import AppKit
import SwiftUI
import Observation

/// Nguồn sự thật về bài đang phát: thông tin, ảnh bìa, màu chủ đạo, lời, và các lệnh điều khiển.
@MainActor @Observable
final class NowPlayingStore {
    private(set) var info: NowPlayingInfo?
    private(set) var artwork: NSImage?
    private(set) var accent: Color = .white
    private(set) var lyrics: LyricsState = .idle
    /// Dòng lời đang hát (đã cộng `lyricLead`). Cập nhật bằng bộ hẹn giờ CHÍNH XÁC tới thời điểm dòng kế (không còn hỏi 4 lần/giây),
    /// nên giao diện chỉ vẽ lại đúng lúc đổi dòng và dòng mới hiện ngay khi tới giờ.
    private(set) var lyricIndex: Int?
    /// Đang xem lời (trang nhạc to ra).
    var lyricsVisible = false

    @ObservationIgnored var onPlayingChange: ((Bool) -> Void)?
    @ObservationIgnored private let adapter: MediaRemoteAdapter?
    @ObservationIgnored private let lyricsService: LyricsService
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var lastTrackKey: String?
    @ObservationIgnored private var colorTask: Task<Void, Never>?
    @ObservationIgnored private var lyricClock: Task<Void, Never>?
    @ObservationIgnored var lyricsEnabled: () -> Bool = { UserDefaults.standard.bool(forKey: Preferences.Key.lyricsEnabled) }

    var isPlaying: Bool { info?.playing == true }

    init(adapter: MediaRemoteAdapter?, lyricsService: LyricsService) {
        self.adapter = adapter
        self.lyricsService = lyricsService
    }

    func start() {
        guard let adapter else { Debug.log("nhạc: không tìm thấy adapter, tắt tính năng nhạc"); return }
        adapter.start { [weak self] snap in
            Task { @MainActor in self?.apply(snap) }
        }
    }

    func stop() { adapter?.stop() }

    // MARK: Cập nhật
    func apply(_ snap: MediaRemoteAdapter.Snapshot) {
        apply(info: snap.info, artwork: snap.artworkChanged ? .some(snap.artwork) : .none)
    }

    /// `artwork`: nil = không đổi; .some(nil) = bài không còn ảnh; .some(data) = ảnh mới.
    func apply(info new: NowPlayingInfo?, artwork: Data??) {
        let wasPlaying = isPlaying
        let oldKey = info?.trackKey
        info = new
        if let artwork { setArtwork(artwork) }
        if new?.trackKey != oldKey || new == nil {
            if new != nil, artwork == nil { /* giữ ảnh cũ tới khi adapter gửi ảnh mới */ }
            if new == nil { setArtwork(nil) }
            loadLyrics()
        }
        resyncLyrics()          // mốc phát đổi (adapter báo lại vị trí, tua, tạm dừng, đổi bài): tính lại dòng và hẹn lại giờ
        if isPlaying != wasPlaying { onPlayingChange?(isPlaying) }
    }

    /// Cạnh dài tối đa của ảnh bìa đã giải mã. Chỗ lớn nhất là ảnh ở chế độ nghệ thuật màn hình khóa (~423pt = 846px trên màn
    /// MacBook); ảnh bìa từ trình duyệt/app có thể tới 3000px (36 MB khi giải mã) nên luôn thu về cỡ này.
    static let artworkMaxPixel = 1024

    private func setArtwork(_ data: Data?) {
        colorTask?.cancel()
        // Giải mã MỘT lần ở cỡ cần dùng (ImageIO), không giữ NSImage(data:) đầy đủ + dữ liệu nén.
        guard let data, let cg = ImageDownsampler.image(data: data, maxPixel: Self.artworkMaxPixel) else {
            artwork = nil; accent = .white; return
        }
        artwork = ImageDownsampler.nsImage(cg)
        colorTask = Task { [weak self] in
            let c = await Task.detached(priority: .utility) { ArtworkColor.dominant(of: data) }.value
            guard !Task.isCancelled, let self, let c else { return }
            withAnimation(.easeInOut(duration: 0.5)) { self.accent = Color(nsColor: c) }
        }
    }

    // MARK: Lời
    private func loadLyrics() {
        lyricsTask?.cancel()
        guard let info, lyricsEnabled() else { setLyrics(.idle); lastTrackKey = nil; return }
        if info.trackKey == lastTrackKey { return }
        lastTrackKey = info.trackKey
        setLyrics(.loading)
        let (t, a, al, d) = (info.title, info.artist, info.album, info.duration)
        let key = info.trackKey
        lyricsTask = Task { [weak self, lyricsService] in
            let r = await lyricsService.lyrics(title: t, artist: a, album: al, duration: d)
            guard !Task.isCancelled, let self, self.info?.trackKey == key else { return }
            if let s = r?.synced { self.setLyrics(.synced(s)) }
            else if let p = r?.plain { self.setLyrics(.plain(p)) }
            else { self.setLyrics(.notFound) }
            Debug.log("lời: \(t) → \(self.lyrics.debugName)")
        }
    }

    // MARK: Vị trí
    func position(at date: Date = .now) -> Double { info?.position(at: date) ?? 0 }

    /// Cho dòng lời hiện SỚM hơn mốc trong file LRC chừng này (giây) để chữ kịp hiện trước khi hát (đã tăng từ 0,25 lên 0,30 cùng với việc rút ngắn animation).
    nonisolated static let lyricLead = 0.30
    /// Tối đa bao lâu bộ hẹn giờ ngủ một mạch (giây): dù adapter không báo gì thì vẫn tính lại định kỳ (phòng trôi nhịp).
    nonisolated static let lyricMaxSleep = 2.0

    /// Dòng lời đang hát (đã cộng một chút trước để chữ hiện kịp lúc), tính trực tiếp từ vị trí phát.
    func currentLyricIndex(at date: Date = .now) -> Int? {
        LRCParser.index(in: lyrics.syncedLines, at: position(at: date) + Self.lyricLead)
    }

    /// Số giây (theo đồng hồ thật) tới lúc dòng lời đổi tiếp theo; nil nếu đã hết lời. Thuần hàm nên kiểm thử được.
    nonisolated static func nextLyricDelay(lines: [LyricLine], position: Double, rate: Double, lead: Double = lyricLead) -> Double? {
        let current = LRCParser.index(in: lines, at: position + lead)
        let next = (current ?? -1) + 1
        guard lines.indices.contains(next) else { return nil }
        return max(0, (lines[next].time - lead - position) / max(rate, 0.1))
    }

    func setLyrics(_ new: LyricsState) {
        lyrics = new
        resyncLyrics()
    }

    /// Tính lại dòng đang hát và hẹn đúng giờ đổi dòng kế tiếp. Gọi mỗi khi mốc phát hoặc lời đổi (không gọi định kỳ).
    private func resyncLyrics() {
        lyricClock?.cancel(); lyricClock = nil
        let lines = lyrics.syncedLines
        let now = Date.now
        let idx = LRCParser.index(in: lines, at: position(at: now) + Self.lyricLead)
        if idx != lyricIndex {
            lyricIndex = idx
            if Debug.enabled, let idx, lines.indices.contains(idx) {
                // Độ trễ của lần đổi dòng so với mốc lý tưởng (mốc LRC - lead): đo độ chính xác của đồng bộ.
                let late = (position(at: now) + Self.lyricLead - lines[idx].time) * 1000
                Debug.log(String(format: "lời: dòng %d lúc %.2fs, trễ %.0f ms so với mốc", idx, position(at: now), late))
            }
        }
        guard isPlaying, let info, let delay = Self.nextLyricDelay(lines: lines, position: position(at: now), rate: info.rate > 0 ? info.rate : 1) else { return }
        lyricClock = Task { @MainActor [weak self] in
            // Thức dậy hơi SỚM (12ms) vì hẹn giờ thường trễ vài chục ms khi giao diện đang vẽ; nếu còn sớm thì vòng sau hẹn lại phần còn lại.
            try? await Task.sleep(for: .seconds(max(0.004, min(delay, Self.lyricMaxSleep) - 0.012)))
            guard !Task.isCancelled else { return }
            self?.resyncLyrics()
        }
    }

    // MARK: Điều khiển
    func togglePlayPause() {
        guard var i = info else { return }
        // Cập nhật lạc quan để nút phản hồi ngay; luồng stream sẽ chỉnh lại nếu sai.
        i.elapsed = i.position(at: .now); i.timestamp = .now; i.playing.toggle()
        let was = isPlaying
        info = i
        resyncLyrics()
        if isPlaying != was { onPlayingChange?(isPlaying) }
        adapter?.send(.togglePlayPause)
    }
    func next() { adapter?.send(.next) }
    func previous() {
        // Quá 3 giây đầu bài thì "trước" nghĩa là về đầu bài, giống mọi trình phát.
        adapter?.send(.previous)
    }
    func seek(to seconds: Double) {
        guard var i = info else { return }
        i.elapsed = seconds; i.timestamp = .now
        info = i
        resyncLyrics()          // tua: lời nhảy tới dòng mới NGAY, không chờ nhịp kế
        adapter?.seek(to: seconds)
    }
}

extension LyricsState {
    var debugName: String {
        switch self {
        case .idle: "idle"
        case .loading: "loading"
        case .synced(let l): "synced(\(l.count) dòng)"
        case .plain: "plain"
        case .notFound: "không có lời"
        }
    }
}
