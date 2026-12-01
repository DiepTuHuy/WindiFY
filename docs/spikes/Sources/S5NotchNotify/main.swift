// Spike 5: thông báo hiện trong notch (kiểu Dynamic Island), banner gốc bị giữ ngoài màn hình.
// Cần quyền Accessibility. Chạy: swift run S5NotchNotify 120
import AppKit
import ApplicationServices

setvbuf(stdout, nil, _IOLBF, 0)
guard AXIsProcessTrusted() else { print("S5: chưa có quyền Accessibility"); exit(3) }
guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }),
      let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { print("S5: thiếu notch hoặc NC"); exit(1) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

// ---------- Island ----------
let f = screen.frame
let notchH = screen.safeAreaInsets.top
let notchW = screen.auxiliaryTopRightArea!.minX - screen.auxiliaryTopLeftArea!.maxX
let closedSize = NSSize(width: notchW, height: notchH)
let openSize = NSSize(width: 440, height: 96)
func frame(for s: NSSize) -> NSRect { NSRect(x: f.midX - s.width / 2, y: f.maxY - s.height, width: s.width, height: s.height) }

final class IslandView: NSView {
    let icon = NSImageView(), appLabel = NSTextField(labelWithString: ""), titleLabel = NSTextField(labelWithString: ""), bodyLabel = NSTextField(labelWithString: "")
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        appLabel.font = .systemFont(ofSize: 11, weight: .medium); appLabel.textColor = NSColor(white: 1, alpha: 0.55)
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold); titleLabel.textColor = .white
        bodyLabel.font = .systemFont(ofSize: 13); bodyLabel.textColor = NSColor(white: 1, alpha: 0.8)
        bodyLabel.maximumNumberOfLines = 2; bodyLabel.lineBreakMode = .byTruncatingTail
        for l in [appLabel, titleLabel, bodyLabel] { l.lineBreakMode = .byTruncatingTail; addSubview(l) }
        icon.imageScaling = .scaleProportionallyUpOrDown; addSubview(icon)
        alphaValue = 1
    }
    required init?(coder: NSCoder) { fatalError() }
    func layoutContent() {
        let b = bounds
        icon.frame = NSRect(x: 20, y: b.height - 64, width: 40, height: 40)
        let x: CGFloat = 72, w = b.width - x - 24
        appLabel.frame = NSRect(x: x, y: b.height - 36 - 6, width: w, height: 14)
        titleLabel.frame = NSRect(x: x, y: b.height - 56 - 4, width: w, height: 18)
        bodyLabel.frame = NSRect(x: x, y: 10, width: w, height: 34)
    }
    override func layout() { super.layout(); layoutContent() }
    func setContentVisible(_ v: Bool) { [icon, appLabel, titleLabel, bodyLabel].forEach { $0.alphaValue = v ? 1 : 0 } }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        let r = bounds, rad: CGFloat = min(26, r.height / 2)
        let p = NSBezierPath()
        p.move(to: NSPoint(x: r.minX, y: r.maxY)); p.line(to: NSPoint(x: r.minX, y: r.minY + rad))
        p.appendArc(withCenter: NSPoint(x: r.minX + rad, y: r.minY + rad), radius: rad, startAngle: 180, endAngle: 270)
        p.line(to: NSPoint(x: r.maxX - rad, y: r.minY))
        p.appendArc(withCenter: NSPoint(x: r.maxX - rad, y: r.minY + rad), radius: rad, startAngle: 270, endAngle: 360)
        p.line(to: NSPoint(x: r.maxX, y: r.maxY)); p.close(); p.fill()
    }
}
let panel = NSPanel(contentRect: frame(for: closedSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
panel.level = .screenSaver; panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = false
panel.ignoresMouseEvents = true
panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
let view = IslandView(frame: NSRect(origin: .zero, size: closedSize)); view.autoresizingMask = [.width, .height]
view.setContentVisible(false)
panel.contentView = view
panel.orderFrontRegardless()

var collapseWork: DispatchWorkItem?
func show(app name: String, title: String, subtitle: String, body: String) {
    view.appLabel.stringValue = name.uppercased()
    view.titleLabel.stringValue = subtitle.isEmpty ? title : "\(title) · \(subtitle)"
    view.bodyLabel.stringValue = body
    view.icon.image = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == name })?.icon
        ?? NSImage(systemSymbolName: "bell.fill", accessibilityDescription: nil)
    view.icon.contentTintColor = view.icon.image?.isTemplate == true ? .white : nil
    collapseWork?.cancel()
    NSAnimationContext.runAnimationGroup { c in
        c.duration = 0.4; c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.2, 1)
        panel.animator().setFrame(frame(for: openSize), display: true)
    } completionHandler: { view.setContentVisible(true) }
    let w = DispatchWorkItem {
        view.setContentVisible(false)
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.35; c.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.0, 0.2, 1)
            panel.animator().setFrame(frame(for: closedSize), display: true)
        }
    }
    collapseWork = w
    DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: w)
}

// ---------- Accessibility ----------
let appEl = AXUIElementCreateApplication(nc.processIdentifier)
let offscreen = CGPoint(x: -3000, y: -3000)
func attr(_ el: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(el, n as CFString, &v) == .success ? v : nil }
func position(_ w: AXUIElement) -> CGPoint? {
    guard let v = attr(w, kAXPositionAttribute) else { return nil }
    var p = CGPoint.zero; AXValueGetValue(v as! AXValue, .cgPoint, &p); return p
}
func setPosition(_ w: AXUIElement, _ pt: CGPoint) { var p = pt; AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!) }
func ncWindows() -> [AXUIElement] {
    (attr(appEl, kAXWindowsAttribute) as? [AXUIElement] ?? []).filter { (attr($0, kAXTitleAttribute) as? String) == "Notification Center" }
}
func find(_ el: AXUIElement, id: String, depth: Int = 0) -> String? {
    if (attr(el, "AXIdentifier") as? String) == id { return attr(el, kAXValueAttribute) as? String }
    if depth > 9 { return nil }
    for k in attr(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let s = find(k, id: id, depth: depth + 1) { return s } }
    return nil
}
func bannerGroups(_ el: AXUIElement, depth: Int = 0, out: inout [AXUIElement]) {
    if let d = attr(el, kAXDescriptionAttribute) as? String, !d.isEmpty, find(el, id: "body") != nil, (attr(el, "AXIdentifier") as? String)?.count == 36 { out.append(el); return }
    if depth > 9 { return }
    for k in attr(el, kAXChildrenAttribute) as? [AXUIElement] ?? [] { bannerGroups(k, depth: depth + 1, out: &out) }
}

var seen = Set<String>()
var hiddenAt: Date?
func enforce() {
    for w in ncWindows() {
        if let p = position(w), p != offscreen { setPosition(w, offscreen); print("S5: giữ banner ngoài màn hình (đặt lại từ \(p))") }
    }
}
func scan() {
    enforce()
    for w in ncWindows() {
        var groups: [AXUIElement] = []; bannerGroups(w, out: &groups)
        for g in groups {
            let id = attr(g, "AXIdentifier") as? String ?? UUID().uuidString
            guard seen.insert(id).inserted else { continue }
            let desc = attr(g, kAXDescriptionAttribute) as? String ?? ""
            let appName = desc.components(separatedBy: ", ").first ?? "Thông báo"
            let t = find(g, id: "title") ?? "", s = find(g, id: "subtitle") ?? "", b = find(g, id: "body") ?? ""
            print("S5: THÔNG BÁO app=\(appName) title=\(t) subtitle=\(s) body=\(b)")
            show(app: appName, title: t, subtitle: s, body: b)
        }
    }
}

// Quan sát tức thời: mỗi lần cửa sổ bị đặt lại vị trí hoặc tạo mới thì ép ra ngoài ngay
var observer: AXObserver?
let cb: AXObserverCallback = { _, _, _, _ in enforce() }
if AXObserverCreate(nc.processIdentifier, cb, &observer) == .success, let obs = observer {
    AXObserverAddNotification(obs, appEl, kAXWindowCreatedNotification as CFString, nil)
    for w in ncWindows() { AXObserverAddNotification(obs, w, kAXMovedNotification as CFString, nil) }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
    print("S5: AXObserver đã gắn")
}
Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { _ in scan() }

// ---------- Dọn dẹp: LUÔN trả cửa sổ NC về (0,0) ----------
func restore() { for w in ncWindows() { setPosition(w, .zero) }; print("S5: đã trả Notification Center về vị trí cũ") }
var sigSources: [DispatchSourceSignal] = []
for sig in [SIGINT, SIGTERM] {
    signal(sig, SIG_IGN)
    let s = DispatchSource.makeSignalSource(signal: sig, queue: .main); s.setEventHandler { restore(); exit(0) }; s.resume()
    sigSources.append(s)
}
let secs = Double(CommandLine.arguments.dropFirst().first ?? "120") ?? 120
print("S5: chạy \(Int(secs))s. Hãy gửi thông báo thử (ví dụ osascript display notification, hoặc nhắn Messages/Telegram).")
DispatchQueue.main.asyncAfter(deadline: .now() + secs) { restore(); exit(0) }
app.run()
