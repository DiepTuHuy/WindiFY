// Spike 2: cửa sổ hiện TRÊN màn hình khóa qua SkyLight (private API).
// Chạy, rồi khóa máy (Ctrl+Cmd+Q) và nhìn xem cửa sổ có hiện không.
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
let log = FileHandle(forWritingAtPath: "/dev/stdout")!
func say(_ s: String) {
    let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(s)\n"
    FileHandle.standardOutput.write(line.data(using: .utf8)!)
    if let p = ProcessInfo.processInfo.environment["S2_LOG"] {
        if let h = FileHandle(forWritingAtPath: p) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(toFile: p, atomically: false, encoding: .utf8) }
    }
}
_ = log

// --- SkyLight qua dlsym (không cần link private framework) ---
let sl = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
func sym<T>(_ name: String, _ t: T.Type) -> T? {
    guard let sl, let p = dlsym(sl, name) else { say("THIẾU symbol \(name)"); return nil }
    return unsafeBitCast(p, to: t)
}
typealias MainConn = @convention(c) () -> Int32
typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> Int32
typealias SetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

guard let mainConn = sym("SLSMainConnectionID", MainConn.self),
      let spaceCreate = sym("SLSSpaceCreate", SpaceCreate.self),
      let setLevel = sym("SLSSpaceSetAbsoluteLevel", SetLevel.self),
      let showSpaces = sym("SLSShowSpaces", ShowSpaces.self),
      let addWindows = sym("SLSSpaceAddWindowsAndRemoveFromSpaces", AddWindows.self) else {
    say("S2: không resolve được SkyLight, dừng"); exit(1)
}

// --- Cửa sổ thử: nền đỏ, đồng hồ, nút bấm để thử tương tác ---
let screen = NSScreen.main!
let size = NSSize(width: 520, height: 240)
let win = NSWindow(contentRect: NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2 + 150, width: size.width, height: size.height),
                   styleMask: [.borderless], backing: .buffered, defer: false)
win.level = .init(rawValue: Int(Int32.max - 2))
win.canBecomeVisibleWithoutLogin = true   // quan trọng: cho phép hiện khi chưa đăng nhập (màn hình khóa)
win.hasShadow = false
win.backgroundColor = .clear
win.isOpaque = false
win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
win.isReleasedWhenClosed = false

let root = NSView(frame: NSRect(origin: .zero, size: size))
root.wantsLayer = true
root.layer?.backgroundColor = NSColor.systemRed.cgColor
root.layer?.cornerRadius = 28

let title = NSTextField(labelWithString: "WINDIFY S2: tôi đang ở trên lockscreen?")
title.font = .systemFont(ofSize: 18, weight: .bold); title.textColor = .white
title.frame = NSRect(x: 20, y: 190, width: 480, height: 28)
let clock = NSTextField(labelWithString: "--:--:--")
clock.font = .monospacedDigitSystemFont(ofSize: 56, weight: .bold); clock.textColor = .white
clock.frame = NSRect(x: 20, y: 110, width: 480, height: 70)
var clicks = 0
let counter = NSTextField(labelWithString: "clicks: 0")
counter.font = .systemFont(ofSize: 16); counter.textColor = .white
counter.frame = NSRect(x: 160, y: 30, width: 200, height: 24)
final class Target: NSObject {
    @objc func tap() { clicks += 1; counter.stringValue = "clicks: \(clicks)"; say("S2: NÚT ĐƯỢC BẤM, clicks=\(clicks)") }
}
let target = Target()
let button = NSButton(title: "Bấm thử", target: target, action: #selector(Target.tap))
button.frame = NSRect(x: 20, y: 28, width: 120, height: 32)
[title, clock, counter, button].forEach(root.addSubview)
win.contentView = root
win.orderFrontRegardless()

Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
    let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; clock.stringValue = f.string(from: Date())
}

// --- Tạo space mức cao + thêm cửa sổ ---
let cid = mainConn()
let space = spaceCreate(cid, 1, 0)
let level = Int32(ProcessInfo.processInfo.environment["S2_LEVEL"] ?? "400") ?? 400   // 400 = NotificationCenterAtScreenLock
let r1 = setLevel(cid, space, level)
let r2 = showSpaces(cid, [space] as CFArray)
let wid = Int32(win.windowNumber)
let r3 = addWindows(cid, space, [wid] as CFArray, 7)
say("S2: level=\(level) cid=\(cid) space=\(space) windowNumber=\(wid) setLevel=\(r1) showSpaces=\(r2) addWindows=\(r3)")

// --- Theo dõi khóa/mở khóa ---
let dnc = DistributedNotificationCenter.default()
dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in say("S2: >>> MÁY ĐÃ KHÓA") }
dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in say("S2: >>> MÁY ĐÃ MỞ KHÓA") }
dnc.addObserver(forName: .init("com.apple.screensaver.didstart"), object: nil, queue: .main) { _ in say("S2: >>> screensaver bắt đầu") }

let secs = Double(CommandLine.arguments.dropFirst().first ?? "120") ?? 120
say("S2: chạy \(Int(secs))s. HÃY KHÓA MÁY (Ctrl+Cmd+Q) rồi nhìn màn hình khóa.")
DispatchQueue.main.asyncAfter(deadline: .now() + secs) { say("S2: hết giờ, thoát"); exit(0) }
app.run()
