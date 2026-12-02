import AppKit
import notify

/// Cho phép điều khiển đảo từ dòng lệnh khi bật WINDIFY_DEBUG_HOOKS (không bật sẵn trong Xcode), để kiểm thử tự động:
///   notifyutil -p com.windify.debug.peek | .expand | .collapse
@MainActor
enum DebugHooks {
    private static var tokens: [Int32] = []

    static func install(model: IslandModel, nowPlaying: NowPlayingStore, timer: TimerEngine, lock: LockScreenController, notifications: NotificationStore, controls: SystemControlsStore, modes: ModesStore, stat: StatStore, snapshot: @escaping (URL) -> Void) {
        guard ProcessInfo.processInfo.environment["WINDIFY_DEBUG_HOOKS"] != nil else { return }
        func hook(_ name: String, _ action: @escaping @MainActor () -> Void) {
            var token: Int32 = 0
            notify_register_dispatch(name, &token, .main) { _ in MainActor.assumeIsolated { action() } }
            tokens.append(token)
        }
        hook("com.windify.debug.peek") {
            model.present(DemoActivity(title: "Debug", detail: "peek từ dòng lệnh"))
        }
        hook("com.windify.debug.snapshot") {
            let dir = ProcessInfo.processInfo.environment["WINDIFY_DATA_DIR"] ?? NSTemporaryDirectory()
            snapshot(URL(fileURLWithPath: dir).appendingPathComponent("snapshot.png"))
        }
        hook("com.windify.debug.lock.show") { lock.show(autoHideAfter: 20) }
        hook("com.windify.debug.lock.show.invisible") { lock.show(autoHideAfter: 20, invisible: true) }
        hook("com.windify.debug.lock.hide") { lock.hide() }
        hook("com.windify.debug.lock.artwork") { lock.model.setArtworkMode(true) }
        hook("com.windify.debug.lock.artwork.close") { lock.model.setArtworkMode(false) }
        hook("com.windify.debug.lock.snapshot") {
            lock.snapshots(to: URL(fileURLWithPath: ProcessInfo.processInfo.environment["WINDIFY_DATA_DIR"] ?? NSTemporaryDirectory()))
        }
        hook("com.windify.debug.notif.fake") {
            notifications.receive(RawNotification(id: UUID().uuidString, appName: "Messages", title: "Lan", subtitle: "",
                                                  body: "Tối nay 7h ăn cơm nhé, nhớ mang theo ô vì dự báo có mưa lớn"))
        }
        // Thông báo có nút trả lời, bộ gửi GIẢ (ghi độ dài chữ ra log, không gửi đi đâu): thử ô nhập / thả tim / hết hạn.
        hook("com.windify.debug.notif.fake.reply") {
            notifications.replier = { _, text in
                Debug.log("trả lời giả: \(text.count) ký tự")
                try? await Task.sleep(for: .milliseconds(400))
                return .sent
            }
            notifications.receive(RawNotification(id: UUID().uuidString, appName: "Messages", title: "Lan", subtitle: "",
                                                  body: "Tối nay 7h ăn cơm nhé, nhớ mang theo ô", replyAction: "Name:Reply\nTarget:0x0\nSelector:(null)"))
        }
        hook("com.windify.debug.notif.fake.expired") {
            notifications.replier = { _, _ in .expired }
            notifications.receive(RawNotification(id: UUID().uuidString, appName: "Telegram", title: "Nam", subtitle: "",
                                                  body: "Bạn ơi, file hôm qua gửi lại giúp mình với", replyAction: "Name:Reply\nTarget:0x0\nSelector:(null)"))
        }
        // Thông báo có avatar giả (hình tròn gradient + chữ cái): thử giao diện avatar mà không cần banner thật.
        hook("com.windify.debug.notif.fake.avatar") {
            // Bitmap thật (CGImage 72x72 như ảnh chụp từ banner), KHÔNG vẽ bằng drawing handler: đường vẽ khác nhau tốn RAM khác nhau.
            let ctx = CGContext(data: nil, width: 72, height: 72, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [CGColor(red: 0.95, green: 0.45, blue: 0.55, alpha: 1), CGColor(red: 0.45, green: 0.35, blue: 0.9, alpha: 1)] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 72, y: 72), options: [])
            // Nét mảnh 1px để nhìn độ nét khi hiển thị (ảnh phóng to sẽ nhòe các nét này)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 1)); ctx.setLineWidth(1)
            for i in stride(from: 8, to: 72, by: 8) { ctx.move(to: CGPoint(x: i, y: 0)); ctx.addLine(to: CGPoint(x: i, y: 72)) }
            ctx.strokePath()
            let img = NSImage(cgImage: ctx.makeImage()!, size: NSSize(width: 36, height: 36))
            notifications.receive(RawNotification(id: UUID().uuidString, appName: "Messages", title: "Lan", subtitle: "",
                                                  body: "Tối nay 7h ăn cơm nhé, nhớ mang theo ô", avatar: img))
        }
        hook("com.windify.debug.sidebar.off") { notifications.debugForceClearSidebar(false) }
        hook("com.windify.debug.sidebar.on") { notifications.debugForceClearSidebar(true) }
        hook("com.windify.debug.page.notifications") { model.expand(); model.select(pageID: "page.notifications") }
        hook("com.windify.debug.settings") { model.openSettings?() }
        hook("com.windify.debug.page.stat") { model.expand(); model.select(pageID: "page.stat") }
        hook("com.windify.debug.power.plug") { stat.simulate(.plugged) }
        hook("com.windify.debug.power.unplug") { stat.simulate(.unplugged) }
        hook("com.windify.debug.power.full") { stat.simulate(.full) }
        hook("com.windify.debug.page.controls") { model.expand(); model.select(pageID: "page.controls") }
        hook("com.windify.debug.hud.volume") { _ = controls.handle(key: .volumeUp, isDown: true, fine: false) }
        hook("com.windify.debug.hud.volume.down") { _ = controls.handle(key: .volumeDown, isDown: true, fine: false) }
        hook("com.windify.debug.hud.brightness") { _ = controls.handle(key: .brightnessUp, isDown: true, fine: false) }
        hook("com.windify.debug.hud.brightness.down") { _ = controls.handle(key: .brightnessDown, isDown: true, fine: false) }
        hook("com.windify.debug.mode.awake") { modes.setKeepAwake(!modes.keepAwake, minutes: 30) }
        hook("com.windify.debug.mode.mic") { modes.toggleMic() }
        hook("com.windify.debug.mode.keylock") { modes.toggleKeyboardLock() }
        hook("com.windify.debug.mode.keylock.short") { modes.setKeyboardLock(true, minutes: 1) }
        hook("com.windify.debug.expand") { model.expand() }
        hook("com.windify.debug.collapse") { model.collapse() }
        hook("com.windify.debug.page.shelf") { model.expand(); model.select(pageID: "page.shelf") }
        hook("com.windify.debug.page.music") { model.expand(); model.select(pageID: "page.music") }
        // Nhạc giả để thử giao diện + LRCLIB mà không đụng vào trình phát thật.
        hook("com.windify.debug.music.play") { nowPlaying.apply(info: fakeInfo(playing: true), artwork: .some(fakeArtwork())) }
        hook("com.windify.debug.music.pause") { nowPlaying.togglePlayPause() }
        hook("com.windify.debug.music.stop") { nowPlaying.apply(info: nil, artwork: .some(nil)) }
        hook("com.windify.debug.music.lyrics") { nowPlaying.lyricsVisible.toggle() }
        hook("com.windify.debug.page.calendar") { model.expand(); model.select(pageID: "page.calendar") }
        hook("com.windify.debug.page.timer") { model.expand(); model.select(pageID: "page.timer") }
        hook("com.windify.debug.page.clock") { model.expand(); model.select(pageID: "page.clock") }
        hook("com.windify.debug.timer.quick") { timer.reset(); timer.setMode(.countdown); timer.setCountdown(10); timer.start() }
        hook("com.windify.debug.timer.pomodoro") { timer.reset(); timer.setMode(.pomodoro); timer.config.focus = 12; timer.config.shortBreak = 8; timer.start() }
        hook("com.windify.debug.timer.toggle") { timer.toggle() }
        hook("com.windify.debug.timer.reset") { timer.reset() }
        hook("com.windify.debug.page.clipboard") { model.expand(); model.select(pageID: "page.clipboard") }
    }
}

@MainActor private func fakeInfo(playing: Bool) -> NowPlayingInfo {
    NowPlayingInfo(payload: ["title": "Lean On (feat. MØ & DJ Snake) - Remastered Special Edition", "artist": "Major Lazer", "album": "Peace Is The Mission", "duration": 176.0,
                             "elapsedTime": 30.0, "playing": playing, "playbackRate": playing ? 1.0 : 0.0,
                             "bundleIdentifier": "com.spotify.client", "timestamp": ISO8601DateFormatter().string(from: .now)])!
}

private func fakeArtwork() -> Data? {
    let size = NSSize(width: 300, height: 300)
    let img = NSImage(size: size, flipped: false) { rect in
        NSGradient(colors: [NSColor(red: 0.9, green: 0.15, blue: 0.25, alpha: 1), NSColor(red: 0.25, green: 0.05, blue: 0.5, alpha: 1)])?
            .draw(in: rect, angle: 60)
        return true
    }
    guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
    return rep.representation(using: .png, properties: [:])
}
