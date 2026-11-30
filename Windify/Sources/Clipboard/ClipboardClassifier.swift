import Foundation

enum ClipKind: String, Codable, CaseIterable {
    case text, link, color, otp, email, image, file
}

/// Nhận diện nội dung văn bản: link, màu, mã OTP, email. Thuần logic nên test được.
enum ClipboardClassifier {
    struct Result: Equatable {
        var kind: ClipKind
        /// link: tên miền; color: "#RRGGBB"; otp: mã; còn lại nil.
        var detail: String?
    }

    static func classify(_ raw: String) -> Result {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return Result(kind: .text) }

        if s.count <= 2048, !s.contains(where: \.isNewline) {
            if let hex = colorHex(s) { return Result(kind: .color, detail: hex) }
            if let host = linkHost(s) { return Result(kind: .link, detail: host) }
            if isEmail(s) { return Result(kind: .email) }
        }
        if let code = otpCode(s) { return Result(kind: .otp, detail: code) }
        return Result(kind: .text)
    }

    // MARK: Màu
    static func colorHex(_ s: String) -> String? {
        if let m = s.firstMatch(of: /^#([0-9a-fA-F]{3,8})$/), [3, 4, 6, 8].contains(m.1.count) {
            var h = String(m.1).uppercased()
            if h.count <= 4 { h = h.map { "\($0)\($0)" }.joined() }   // #F80 -> #FF8800
            return "#" + h.prefix(6)
        }
        if let m = s.firstMatch(of: /^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*(?:,\s*[\d.]+\s*)?\)$/),
           let r = Int(m.1), let g = Int(m.2), let b = Int(m.3), r < 256, g < 256, b < 256 {
            return String(format: "#%02X%02X%02X", r, g, b)
        }
        return nil
    }

    // MARK: Link
    static func linkHost(_ s: String) -> String? {
        guard !s.contains(" ") else { return nil }
        var candidate = s
        if s.lowercased().hasPrefix("www.") { candidate = "https://" + s }
        guard let url = URL(string: candidate), let scheme = url.scheme?.lowercased(),
              ["http", "https", "ftp"].contains(scheme),
              let host = url.host, host.contains(".") else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    // MARK: Email
    static func isEmail(_ s: String) -> Bool {
        s.wholeMatch(of: /[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/) != nil
    }

    // MARK: OTP
    private static let keywords = ["code", "otp", "mã", "ma xac", "verification", "verify", "xác minh", "xác thực",
                                   "passcode", "one-time", "một lần", "password", "mật khẩu"]

    static func otpCode(_ s: String) -> String? {
        // Chỉ gồm đúng mã: 4-8 chữ số, hoặc 3+3 có dấu cách/gạch.
        if s.wholeMatch(of: /\d{4,8}/) != nil { return s }
        if let m = s.wholeMatch(of: /(\d{3})[\s\-](\d{3})/) { return "\(m.1)\(m.2)" }
        // Cả tin nhắn có từ khóa: lấy cụm số đầu tiên.
        guard s.count <= 300 else { return nil }
        let lower = s.lowercased()
        guard keywords.contains(where: lower.contains) else { return nil }
        // 3+3 có dấu cách/gạch, hoặc cụm 4-8 chữ số đứng riêng (không dính số khác, không phải số thập phân).
        for pattern in [#"(?<![\d.,])(\d{3})[\s\-](\d{3})(?!\d)"#, #"(?<![\d.,])(\d{4,8})(?![\d])"#] {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { continue }
            let parts = (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: s).map { String(s[$0]) } }
            return parts.joined()
        }
        return nil
    }
}
