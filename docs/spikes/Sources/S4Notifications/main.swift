// Spike 4: đọc banner thông báo qua Accessibility và thử ẩn banner gốc.
// Cần cấp quyền Accessibility cho app đang chạy lệnh này (Terminal / VS Code).
import AppKit
import ApplicationServices

setvbuf(stdout, nil, _IOLBF, 0)
let hide = CommandLine.arguments.contains("--hide")
let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
let trusted = AXIsProcessTrustedWithOptions(opts)
print("S4: Accessibility trusted = \(trusted)")
if !trusted { print("S4: Chưa có quyền. Vào System Settings > Privacy & Security > Accessibility, bật cho Terminal/VS Code, rồi chạy lại."); exit(3) }

guard let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else {
    print("S4: không thấy tiến trình notificationcenterui"); exit(1)
}
print("S4: notificationcenterui pid=\(nc.processIdentifier)")
let appEl = AXUIElementCreateApplication(nc.processIdentifier)

func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?; return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
}
func dump(_ el: AXUIElement, depth: Int = 0, into out: inout [String]) {
    let role = attr(el, kAXRoleAttribute) as? String ?? "?"
    var bits: [String] = []
    for k in [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute, "AXIdentifier"] {
        if let s = attr(el, k) as? String, !s.isEmpty { bits.append("\(k.replacingOccurrences(of: "AX", with: ""))=\"\(s)\"") }
    }
    out.append(String(repeating: "  ", count: depth) + role + (bits.isEmpty ? "" : " " + bits.joined(separator: " ")))
    if depth > 12 { return }
    if let kids = attr(el, kAXChildrenAttribute) as? [AXUIElement] { for k in kids { dump(k, depth: depth + 1, into: &out) } }
}

var seen = Set<String>()
func scan() {
    guard let wins = attr(appEl, kAXWindowsAttribute) as? [AXUIElement] else { return }
    for w in wins {
        var lines: [String] = []; dump(w, into: &lines)
        let key = lines.joined(separator: "\n")
        guard !key.isEmpty, seen.insert(key).inserted else { continue }
        print("S4: ===== NHÌN THẤY CỬA SỔ MỚI (\(wins.count) cửa sổ) =====")
        print(key)
        // Chỉ ẩn cửa sổ thật sự chứa banner (có phần body); tuyệt đối không động vào widget desktop.
        if hide && key.contains("Identifier=\"body\"") {
            let pt = AXValueCreate(.cgPoint, [CGPoint(x: -3000, y: -3000)])!
            let r = AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, pt)
            print("S4: thử đẩy banner ra ngoài màn hình, kết quả AXError=\(r.rawValue) (0 = thành công)")
        }
    }
}
Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { _ in scan() }
let secs = Double(CommandLine.arguments.dropFirst().first(where: { Double($0) != nil }) ?? "30") ?? 30
print("S4: theo dõi \(Int(secs))s\(hide ? " (chế độ --hide)" : ""). Hãy gửi thông báo thử.")
DispatchQueue.main.asyncAfter(deadline: .now() + secs) { print("S4: hết giờ"); exit(0) }
RunLoop.main.run()
