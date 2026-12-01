import Foundation

/// Một dòng đồng hồ thế giới đã tính sẵn để hiển thị.
struct WorldClockRow: Equatable, Identifiable {
    var id: String        // identifier múi giờ
    var city: String
    var time: String
    /// -1 hôm qua, 0 hôm nay, +1 ngày mai (so với giờ địa phương).
    var dayOffset: Int
    /// Chênh lệch giờ so với giờ địa phương, đã định dạng ("+2h", "-13h", "+5h30").
    var difference: String
}

enum WorldClock {
    /// Bộ ba thành phố của trang đồng hồ: bắt buộc có (theo yêu cầu), đúng thứ tự này.
    static let requiredZones = ["America/Los_Angeles", "America/New_York", "Asia/Shanghai"]
    static let defaultZones = requiredZones

    /// Tên hiển thị khác tên trong cơ sở dữ liệu múi giờ (không có "San Francisco" trong đó; cùng múi giờ với Los Angeles).
    private static let displayNames = ["America/Los_Angeles": "San Francisco"]

    static func city(_ identifier: String) -> String {
        if let name = displayNames[identifier] { return name }
        return (identifier.split(separator: "/").last.map(String.init) ?? identifier).replacingOccurrences(of: "_", with: " ")
    }

    /// Đảm bảo ba thành phố bắt buộc nằm đầu danh sách (giữ các thành phố khác người dùng đã thêm phía sau).
    static func withRequiredZones(_ zones: [String]) -> [String] {
        requiredZones + zones.filter { !requiredZones.contains($0) }
    }

    /// Cài đặt đã lưu từ trước (vd. chỉ có New York, Shanghai) thiếu thành phố bắt buộc thì bổ sung; đã đủ thì không đụng tới.
    @MainActor static func migrateStoredZones() {
        let d = UserDefaults.standard
        guard let stored = d.string(forKey: Preferences.Key.worldClockZones), !stored.isEmpty else { return }
        let zones = decode(stored)
        if Array(zones.prefix(3)) != requiredZones, !requiredZones.allSatisfy(zones.contains) {
            d.set(encode(withRequiredZones(zones)), forKey: Preferences.Key.worldClockZones)
        }
    }

    /// Dùng `secondsFromGMT(for:)` tại chính thời điểm hiển thị nên đúng cả khi có giờ mùa hè.
    static func row(zoneID: String, at date: Date, local: TimeZone = .current, locale: Locale = .current) -> WorldClockRow? {
        guard let zone = TimeZone(identifier: zoneID) else { return nil }
        var zc = Calendar(identifier: .gregorian); zc.timeZone = zone
        var lc = Calendar(identifier: .gregorian); lc.timeZone = local
        let zd = zc.dateComponents([.year, .month, .day], from: date)
        let ld = lc.dateComponents([.year, .month, .day], from: date)
        // So sánh ngày lịch bằng cách đưa cả hai về cùng một múi giờ (UTC) rồi lấy số ngày chênh.
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let dayOffset = utc.dateComponents([.day], from: utc.date(from: ld)!, to: utc.date(from: zd)!).day ?? 0
        let fmt = DateFormatter()
        fmt.locale = locale; fmt.timeZone = zone; fmt.dateFormat = "HH:mm"
        let diff = zone.secondsFromGMT(for: date) - local.secondsFromGMT(for: date)
        return WorldClockRow(id: zoneID, city: city(zoneID), time: fmt.string(from: date), dayOffset: dayOffset,
                             difference: formatDifference(seconds: diff))
    }

    static func formatDifference(seconds: Int) -> String {
        if seconds == 0 { return "0h" }
        let sign = seconds > 0 ? "+" : "-"
        let a = abs(seconds)
        let h = a / 3600, m = (a % 3600) / 60
        return m == 0 ? "\(sign)\(h)h" : "\(sign)\(h)h\(String(format: "%02d", m))"
    }

    static func dayLabel(_ offset: Int) -> String {
        switch offset { case ..<0: "Hôm qua"; case 0: "Hôm nay"; default: "Ngày mai" }
    }

    // MARK: Cài đặt (lưu thành chuỗi cách nhau bằng dấu phẩy để dùng được với @AppStorage)
    static func decode(_ s: String) -> [String] {
        s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { TimeZone(identifier: $0) != nil }
    }
    static func encode(_ zones: [String]) -> String { zones.joined(separator: ",") }

    @MainActor static var configuredZones: [String] {
        decode(UserDefaults.standard.string(forKey: Preferences.Key.worldClockZones) ?? "")
    }
}
