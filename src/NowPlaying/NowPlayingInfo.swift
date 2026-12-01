import Foundation

/// Bài đang phát (không kèm ảnh bìa, vì ảnh nặng và đổi ít hơn nhiều).
struct NowPlayingInfo: Equatable, Sendable {
    var title: String
    var artist: String
    var album: String
    /// Giây. 0 nếu không biết (livestream...).
    var duration: Double
    /// Vị trí phát tại thời điểm `timestamp`.
    var elapsed: Double
    var timestamp: Date
    var rate: Double
    var playing: Bool
    var bundleID: String
    /// Các lệnh MediaRemote đang bật (id theo `NowPlayingCommand`).
    var enabledCommands: Set<Int>

    /// Định danh bài (không đổi khi tua/tạm dừng) để biết khi nào phải tải lại lời / ảnh.
    var trackKey: String { "\(bundleID)|\(title)|\(artist)|\(album)|\(Int(duration.rounded()))" }

    /// Vị trí phát ước lượng tại `now` (nội suy từ mốc `elapsed`/`timestamp`).
    func position(at now: Date) -> Double {
        var p = elapsed
        if playing { p += max(0, now.timeIntervalSince(timestamp)) * (rate > 0 ? rate : 1) }
        if duration > 0 { p = min(p, duration) }
        return max(0, p)
    }

    func supports(_ c: NowPlayingCommand) -> Bool { enabledCommands.isEmpty || enabledCommands.contains(c.rawValue) }
}

/// Mã lệnh của MediaRemote (khớp `MRMediaRemoteCommand`).
enum NowPlayingCommand: Int {
    case play = 0, pause = 1, togglePlayPause = 2, stop = 3, next = 4, previous = 5
    case seek = 24
}

extension NowPlayingInfo {
    /// Dựng từ payload JSON của adapter. Trả nil nếu thiếu tiêu đề (không có gì đang phát).
    init?(payload p: [String: Any]) {
        guard let title = p["title"] as? String, !title.isEmpty else { return nil }
        let playing = (p["playing"] as? Bool) ?? false
        self.title = title
        self.artist = (p["artist"] as? String) ?? ""
        self.album = (p["album"] as? String) ?? ""
        self.duration = Self.number(p["duration"]) ?? 0
        self.elapsed = Self.number(p["elapsedTime"]) ?? 0
        self.timestamp = Self.date(p["timestamp"]) ?? Date()
        self.rate = Self.number(p["playbackRate"]) ?? (playing ? 1 : 0)
        self.playing = playing
        self.bundleID = (p["bundleIdentifier"] as? String) ?? ""
        var cmds = Set<Int>()
        for c in (p["supportedCommands"] as? [[String: Any]]) ?? [] {
            if (c["enabled"] as? Bool) != false, let id = c["id"] as? Int { cmds.insert(id) }
        }
        self.enabledCommands = cmds
    }

    private static func number(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let n = v as? NSNumber { return n.doubleValue }
        return nil
    }

    private static func date(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        let a = ISO8601DateFormatter(); a.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = a.date(from: s) { return d }
        return ISO8601DateFormatter().date(from: s)
    }
}

/// Trạng thái ghép từ luồng `stream` của adapter (có diff): payload đầy đủ thay thế tất cả,
/// payload diff chỉ ghi đè các khóa đổi, khóa `null` nghĩa là bị xóa.
/// Ảnh bìa (`artworkData`, base64 vài trăm KB) KHÔNG được giữ trong `raw`: chỉ nhớ dấu vân tay để biết khi nào ảnh đổi,
/// chuỗi base64 chỉ được trả ra (một lần) đúng lúc ảnh đổi để giải mã.
struct NowPlayingStream {
    static let artworkKey = "artworkData"
    private(set) var raw: [String: Any] = [:]
    /// Độ dài + hash của chuỗi base64 ảnh bìa hiện tại (nil = không có ảnh).
    private(set) var artworkFingerprint: ArtworkFingerprint?

    struct ArtworkFingerprint: Equatable {
        let length: Int
        let hash: Int
        init(_ base64: String) {
            length = base64.utf8.count
            var h = Hasher(); h.combine(base64); hash = h.finalize()
        }
    }

    struct Update {
        var info: NowPlayingInfo?
        var artworkChanged: Bool
        /// Chỉ có giá trị khi `artworkChanged` (ảnh mới); nil khi ảnh bị xóa hoặc không đổi.
        var artworkBase64: String?
    }

    /// Áp một dòng JSON. Trả nil nếu dòng không hợp lệ.
    mutating func apply(line: Data) -> Update? {
        guard let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let payload = obj["payload"] as? [String: Any] else { return nil }
        let diff = (obj["diff"] as? Bool) ?? false
        // .none = dòng này không nói gì về ảnh; .some(nil) = không còn ảnh; .some(s) = ảnh (có thể vẫn là ảnh cũ).
        var art: String?? = .none
        if !diff { raw = [:]; art = .some(nil) }
        for (k, v) in payload {
            if k == Self.artworkKey { art = .some(v as? String); continue }
            if v is NSNull { raw[k] = nil } else { raw[k] = v }
        }
        var changed = false
        var newBase64: String?
        if let art {
            let fp = art.map(ArtworkFingerprint.init)
            changed = fp != artworkFingerprint
            artworkFingerprint = fp
            if changed { newBase64 = art }
        }
        return Update(info: NowPlayingInfo(payload: raw), artworkChanged: changed, artworkBase64: newBase64)
    }
}
