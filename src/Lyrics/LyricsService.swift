import Foundation
import CryptoKit

/// Kết quả lời bài hát của một bài.
enum LyricsState: Equatable {
    case idle
    case loading
    case synced([LyricLine])
    case plain(String)
    case notFound

    var syncedLines: [LyricLine] { if case .synced(let l) = self { return l } else { return [] } }
}

struct LyricsResult: Codable, Equatable, Sendable {
    var synced: [LyricLine]?
    var plain: String?
}

/// Tải lời từ LRCLIB (https://lrclib.net), có cache trên đĩa. Chỉ gửi tên bài, nghệ sĩ, album, độ dài.
final class LyricsService: @unchecked Sendable {
    typealias Fetcher = @Sendable (URL) async throws -> (data: Data, status: Int)

    private let directory: URL?
    private let fetcher: Fetcher
    private let lock = NSLock()
    private var misses: [String: Date] = [:]

    init(directory: URL?, fetcher: @escaping Fetcher = LyricsService.urlSessionFetcher) {
        self.directory = directory
        self.fetcher = fetcher
        if let directory { try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
    }

    static var defaultDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["WINDIFY_DATA_DIR"] {
            return URL(fileURLWithPath: override).appendingPathComponent("Lyrics", isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Windify/Lyrics", isDirectory: true)
    }

    static let urlSessionFetcher: Fetcher = { url in
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("Windify/0.1 (personal notch app)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }

    // MARK: API
    func lyrics(title: String, artist: String, album: String, duration: Double) async -> LyricsResult? {
        let key = Self.cacheKey(title: title, artist: artist, duration: duration)
        if let hit = readCache(key) { return hit }
        if recentlyMissed(key) { return nil }
        let found = await lookup(title: title, artist: artist, album: album, duration: duration)
        if let found { writeCache(key, found) } else { markMissed(key) }
        return found
    }

    // MARK: Tra cứu
    private func lookup(title: String, artist: String, album: String, duration: Double) async -> LyricsResult? {
        let cleanTitle = Self.cleanTitle(title)
        let mainArtist = Self.firstArtist(artist)
        // 1) khớp chính xác theo tên gốc, 2) theo tên đã làm sạch, 3) tìm mờ.
        var attempts: [(String, String)] = [(title, artist)]
        if cleanTitle != title || mainArtist != artist { attempts.append((cleanTitle, mainArtist)) }
        for (t, a) in attempts {
            if let r = await exact(title: t, artist: a, album: album, duration: duration) { return r }
        }
        // Tìm mờ: tên đã làm sạch, rồi tên gốc nhất (bỏ mọi thứ sau " - " hoặc trong ngoặc, vd. "X - Y remake" → "X").
        var titles = [cleanTitle]
        let base = Self.baseTitle(title)
        if base != cleanTitle { titles.append(base) }
        for t in titles {
            if let r = await search(title: t, artist: mainArtist, duration: duration) { return r }
        }
        return nil
    }

    private func exact(title: String, artist: String, album: String, duration: Double) async -> LyricsResult? {
        var items = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        if !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
        if duration > 0 { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        guard let url = Self.url("get", items) else { return nil }
        guard let (data, status) = try? await fetcher(url), status == 200 else { return nil }
        return Self.result(from: data)
    }

    private func search(title: String, artist: String, duration: Double) async -> LyricsResult? {
        var items = [URLQueryItem(name: "track_name", value: title)]
        if !artist.isEmpty { items.append(URLQueryItem(name: "artist_name", value: artist)) }
        guard let url = Self.url("search", items),
              let (data, status) = try? await fetcher(url), status == 200,
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        return Self.best(of: arr, duration: duration)
    }

    // MARK: Thuần (test được)
    static func url(_ path: String, _ items: [URLQueryItem]) -> URL? {
        var c = URLComponents(string: "https://lrclib.net/api/\(path)")
        c?.queryItems = items
        return c?.url
    }

    static func result(from data: Data) -> LyricsResult? {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return result(from: obj)
    }

    static func result(from obj: [String: Any]) -> LyricsResult? {
        if (obj["instrumental"] as? Bool) == true { return nil }
        let synced = (obj["syncedLyrics"] as? String).map(LRCParser.parse).flatMap { $0.isEmpty ? nil : $0 }
        let plain = (obj["plainLyrics"] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        if synced == nil && plain == nil { return nil }
        return LyricsResult(synced: synced, plain: plain)
    }

    /// Chọn kết quả tìm kiếm tốt nhất: ưu tiên có lời đồng bộ, rồi độ dài gần nhất (lệch quá 6 giây thì loại nếu biết độ dài).
    static func best(of candidates: [[String: Any]], duration: Double) -> LyricsResult? {
        let scored = candidates.compactMap { c -> (LyricsResult, Double, Bool)? in
            guard let r = result(from: c) else { return nil }
            let d = (c["duration"] as? Double) ?? (c["duration"] as? NSNumber)?.doubleValue ?? 0
            let diff = (duration > 0 && d > 0) ? abs(d - duration) : 0
            if duration > 0 && d > 0 && diff > 6 { return nil }
            return (r, diff, r.synced != nil)
        }
        return scored.min { a, b in
            if a.2 != b.2 { return a.2 }
            return a.1 < b.1
        }?.0
    }

    /// Bỏ phần phụ của tên bài: "(feat. X)", "- Remastered 2011", "(Official Video)"...
    static func cleanTitle(_ s: String) -> String {
        var t = s
        let patterns = [
            #"\s*[\(\[][^\)\]]*(feat|ft\.|with|remaster|live|official|lyrics?|video|audio|version|mix|edit)[^\)\]]*[\)\]]"#,
            #"\s+-\s+(remaster(ed)?|\d{4}\s+remaster|live|single version|radio edit|mono|stereo|bonus track|from\b).*$"#,
        ]
        for p in patterns {
            t = t.replacingOccurrences(of: p, with: "", options: [.regularExpression, .caseInsensitive])
        }
        t = t.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? s : t
    }

    static func baseTitle(_ s: String) -> String {
        var t = s
        if let r = t.range(of: " - ") { t = String(t[..<r.lowerBound]) }
        t = t.replacingOccurrences(of: #"\s*[\(\[].*$"#, with: "", options: .regularExpression)
        t = t.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? s : t
    }

    static func firstArtist(_ s: String) -> String {
        let seps = [",", " & ", " feat.", " ft.", " x ", " × ", ";"]
        var cut = s.endIndex
        for sep in seps { if let r = s.range(of: sep, options: .caseInsensitive), r.lowerBound < cut { cut = r.lowerBound } }
        let a = s[..<cut].trimmingCharacters(in: .whitespaces)
        return a.isEmpty ? s : a
    }

    static func cacheKey(title: String, artist: String, duration: Double) -> String {
        let raw = "\(title.lowercased())|\(artist.lowercased())|\(Int((duration / 3).rounded()))"
        return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined().prefix(32).description
    }

    // MARK: Cache
    private func fileURL(_ key: String) -> URL? { directory?.appendingPathComponent("\(key).json") }

    private func readCache(_ key: String) -> LyricsResult? {
        guard let url = fileURL(key), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LyricsResult.self, from: data)
    }

    private func writeCache(_ key: String, _ r: LyricsResult) {
        guard let url = fileURL(key), let data = try? JSONEncoder().encode(r) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Bài không có lời: nhớ trong phiên 10 phút để khỏi gọi mạng liên tục (vd. video trình duyệt).
    private func recentlyMissed(_ key: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if let t = misses[key], Date().timeIntervalSince(t) < 600 { return true }
        return false
    }
    private func markMissed(_ key: String) {
        lock.lock(); defer { lock.unlock() }
        let now = Date()
        misses = misses.filter { now.timeIntervalSince($0.value) < 600 }   // bỏ mục đã hết hạn, không để phình theo thời gian
        misses[key] = now
    }
}
