// Spike 1: panel khớp notch + hover mở rộng.
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) else {
    print("S1: KHÔNG tìm thấy màn hình có notch"); exit(1)
}
let f = screen.frame
let notchH = screen.safeAreaInsets.top
let left = screen.auxiliaryTopLeftArea!, right = screen.auxiliaryTopRightArea!
let notchW = right.minX - left.maxX
print("S1: frame=\(f) notchH=\(notchH) notchW=\(notchW) scale=\(screen.backingScaleFactor)")
print("S1: left=\(left) right=\(right)")

final class IslandView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        let r = bounds
        let p = NSBezierPath(roundedRect: r, xRadius: 0, yRadius: 0)
        // bo tròn hai góc dưới
        let rad: CGFloat = min(20, r.height / 2)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: r.minX, y: r.maxY))
        path.line(to: NSPoint(x: r.minX, y: r.minY + rad))
        path.appendArc(withCenter: NSPoint(x: r.minX + rad, y: r.minY + rad), radius: rad, startAngle: 180, endAngle: 270)
        path.line(to: NSPoint(x: r.maxX - rad, y: r.minY))
        path.appendArc(withCenter: NSPoint(x: r.maxX - rad, y: r.minY + rad), radius: rad, startAngle: 270, endAngle: 360)
        path.line(to: NSPoint(x: r.maxX, y: r.maxY))
        path.close()
        _ = p
        path.fill()
        let label = bounds.height > notchH + 5 ? "EXPANDED" : ""
        (label as NSString).draw(at: NSPoint(x: 12, y: 12), withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 13, weight: .semibold)])
    }
}

let closedSize = NSSize(width: notchW, height: notchH)
let openSize = NSSize(width: 420, height: 160)

func frame(for size: NSSize) -> NSRect {
    NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height)
}

let panel = NSPanel(contentRect: frame(for: closedSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
panel.level = .screenSaver
panel.backgroundColor = .clear
panel.isOpaque = false
panel.hasShadow = false
panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
panel.ignoresMouseEvents = true   // thu gọn: để chuột xuyên qua, dùng global monitor
let view = IslandView(frame: NSRect(origin: .zero, size: closedSize))
view.autoresizingMask = [.width, .height]
panel.contentView = view
panel.orderFrontRegardless()

var isOpen = false
func setOpen(_ open: Bool) {
    guard open != isOpen else { return }
    isOpen = open
    print("S1: \(open ? "OPEN" : "CLOSE")")
    panel.ignoresMouseEvents = !open
    NSAnimationContext.runAnimationGroup { ctx in
        ctx.duration = 0.35
        ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.2, 1)
        panel.animator().setFrame(frame(for: open ? openSize : closedSize), display: true)
    }
}

func mouseInZone(_ p: NSPoint) -> Bool {
    let zone = isOpen ? frame(for: openSize).insetBy(dx: -10, dy: -10) : frame(for: closedSize).insetBy(dx: -8, dy: -4)
    return zone.contains(p)
}
NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { _ in setOpen(mouseInZone(NSEvent.mouseLocation)) }
NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { e in setOpen(mouseInZone(NSEvent.mouseLocation)); return e }
panel.acceptsMouseMovedEvents = true

// Tự thoát để chạy được trong script
let secs = Double(CommandLine.arguments.dropFirst().first ?? "60") ?? 60
DispatchQueue.main.asyncAfter(deadline: .now() + secs) { exit(0) }
app.run()
