import Foundation

struct LyricLine: Equatable, Codable, Sendable {
    var time: Double
    var text: String
}

/// Đọc định dạng LRC (`[mm:ss.xx]lời`). Hỗ trợ nhiều mốc thời gian trên một dòng và thẻ `[offset:±ms]`.
enum LRCParser {
    static func parse(_ lrc: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var offset = 0.0
        for rawLine in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(rawLine).trimmingCharacters(in: .whitespaces)[...]
            var times: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                rest = rest[rest.index(after: close)...]
                if let t = timestamp(tag) { times.append(t); continue }
                if tag.lowercased().hasPrefix("offset:"), let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    offset = ms / 1000
                }
                // thẻ metadata khác ([ar:], [ti:]...) bỏ qua
            }
            guard !times.isEmpty else { continue }
            let text = rest.trimmingCharacters(in: .whitespaces)
            for t in times { lines.append(LyricLine(time: t, text: text)) }
        }
        // offset dương nghĩa là lời phải hiện sớm hơn (theo quy ước LRC).
        return lines.map { LyricLine(time: max(0, $0.time - offset), text: $0.text) }.sorted { $0.time < $1.time }
    }

    private static func timestamp(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) else { return nil }
        return m * 60 + s
    }

    /// Chỉ số dòng đang hát tại `t` (dòng cuối cùng có `time <= t`); nil nếu chưa tới dòng đầu.
    static func index(in lines: [LyricLine], at t: Double) -> Int? {
        var lo = 0, hi = lines.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo == 0 ? nil : lo - 1
    }
}
