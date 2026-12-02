import AppKit
import SwiftUI

/// Gắn model vào thế giới AppKit: tạo panel, đặt đúng vị trí notch, theo dõi hover và đổi màn hình.
@MainActor
final class IslandController {
    let model: IslandModel
    private let panel: IslandPanel
    private var hover: HoverMonitor?
    private var screenObserver: NSObjectProtocol?
    private let frames = FrameMonitor()
    private let probe = GeometryProbe()
    private let dragWatcher = DragWatcher()
    private var scrollMonitor: Any?
    private var swipe = SwipeGesture()
    private var lastScrollTime: TimeInterval = 0
    private let host: FirstMouseHostingView<IslandRootView>
    private var lensPanel: NSPanel?
    private let lensState = LensShapeState()
    private var lensView: LensGlassView?
    private var lensStopTask: Task<Void, Never>?
    private var lensStarting = false
    /// Kính dựng bằng lớp backdrop của bộ ghép hình (không chụp màn hình, không cần quyền): dùng mặc định khi có; kính Metal + ScreenCaptureKit chỉ là đường dự phòng.
    private var caGlass: CAGlassView?
    private var caStopTask: Task<Void, Never>?
    private var useCompositorGlass: Bool { CAGlassView.isAvailable && ProcessInfo.processInfo.environment["WINDIFY_LENS_METAL"] == nil }

    init(model: IslandModel) {
        self.model = model
        panel = IslandPanel(contentRect: CGRect(origin: .zero, size: model.maxSize))
        host = FirstMouseHostingView(rootView: IslandRootView(model: model, lens: lensState))
        host.sizingOptions = []          // không để SwiftUI tự đổi kích thước cửa sổ
        // View kính Metal nằm DƯỚI giao diện SwiftUI, phủ cố định cả panel (hình đảo vẽ theo kích thước đang animate trong shader).
        host.frame = CGRect(origin: .zero, size: model.maxSize)
        host.autoresizingMask = [.width, .height]
        // Hosting view PHẢI là contentView trực tiếp của panel: bọc nó trong một NSView trung gian làm RAM lúc mở vọt từ ~24MB lên ~100MB (đã đo, Release).
        panel.contentView = host
        FileDragOut.hostView = host
    }

    func start() {
        model.onPhaseChange = { [weak self] phase in
            // Thu gọn/peek: chuột xuyên qua; mở rộng: nhận chuột để bấm nút bên trong.
            guard let self else { return }
            self.refreshInteractivity()
            self.updateLens()
            // Đảo thu lại thì không thẻ nào còn hiện: bỏ ảnh thu nhỏ đã giải mã (lần mở sau giải mã lại vài thẻ đang thấy).
            if phase != .expanded { Thumbnails.purge(); self.relinquishKey() }
            if Debug.enabled, let screen = self.panel.screen ?? NSScreen.main {
                self.frames.measure("\(phase)", for: 1.6, on: screen)
                if ProcessInfo.processInfo.environment["WINDIFY_PROBE"] != nil {
                    self.probe.run("\(phase)", view: self.host, duration: 0.9, on: screen)
                }
            }
        }
        hover = HoverMonitor(rect: { [weak model] in model?.hitRect() },
                             onChange: { [weak self] inside in
                                 self?.model.setPointerInside(inside)
                                 self?.refreshInteractivity()
                             })
        model.onReplyHoldChange = { [weak self] on in if !on { self?.relinquishKey() } }
        model.holdTick = { [weak self] in self?.hover?.evaluate() }
        hover?.start()
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(forName: name, object: panel, queue: .main) { [weak self] n in
                let became = n.name == NSWindow.didBecomeKeyNotification
                Debug.log("panel \(became ? "thành key" : "thôi key")")
                // Bấm một nút thường cũng làm panel thành key: nếu không phải đang soạn trả lời thì trả bàn phím lại ngay,
                // kẻo phím gõ của người dùng rơi vào đảo thay vì app của họ.
                if became {
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .milliseconds(300))
                        guard let self, !self.model.replyHold else { return }
                        self.relinquishKey()
                    }
                }
            }
        }
        startSwipeMonitor()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateLens() }
        }
        dragWatcher.onDragChanged = { [weak self] dragging in
            guard let self else { return }
            self.model.setFileDrag(dragging)
            self.refreshInteractivity()
        }
        dragWatcher.onTick = { [weak self] in self?.hover?.evaluate() }
        dragWatcher.start()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reposition() } }
        reposition()
        if ProcessInfo.processInfo.environment["WINDIFY_PROBE"] != nil, let screen = panel.screen ?? NSScreen.main {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self else { return }
                self.probe.run("nghỉ", view: self.host, duration: 0.5, on: screen)
            }
        }
    }

    // MARK: - Kính bẻ cong (Metal + ScreenCaptureKit)
    /// Bật khi đảo mở rộng + cài đặt bật + đã có quyền Ghi màn hình; tắt (sau 0.7s, khi hiệu ứng thu lại xong) để không chụp màn hình lúc không cần.
    /// View kính (Metal) chỉ được tạo khi cài đặt kính bật: nếu không, thiết bị Metal / pipeline / SCStream cache không tốn RAM.
    private func makeLensViewIfNeeded() -> LensGlassView? {
        if let lensView { return lensView }
        guard let lv = LensGlassView(frame: CGRect(origin: .zero, size: LensGlassView.region), shape: lensState) else { return nil }
        // Kính nằm trong cửa sổ con RIÊNG nằm dưới panel đảo (không đụng tới nội dung của panel đảo).
        let lp = NSPanel(contentRect: lensFrame(), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        lp.level = panel.level; lp.backgroundColor = .clear; lp.isOpaque = false; lp.hasShadow = false
        lp.ignoresMouseEvents = true; lp.isReleasedWhenClosed = false
        lp.collectionBehavior = panel.collectionBehavior
        lp.contentView = lv
        lensPanel = lp
        lensView = lv
        return lv
    }

    /// Kính bằng bộ ghép hình: không có bước xin quyền, không có luồng chụp màn hình; chỉ tạo cửa sổ kính con dưới panel đảo khi đảo mở.
    private func updateCompositorGlass() {
        let enabled = UserDefaults.standard.bool(forKey: Preferences.Key.islandLens)
        let want = enabled && model.phase == .expanded
        if want {
            caStopTask?.cancel(); caStopTask = nil
            if caGlass == nil, let v = CAGlassView(shape: lensState) {
                let lp = NSPanel(contentRect: lensFrame(), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                lp.level = panel.level; lp.backgroundColor = .clear; lp.isOpaque = false; lp.hasShadow = false
                lp.ignoresMouseEvents = true; lp.isReleasedWhenClosed = false
                lp.collectionBehavior = panel.collectionBehavior
                lp.contentView = v
                lensPanel = lp; caGlass = v
            }
            guard let v = caGlass, let lp = lensPanel else { return }
            if lp.parent == nil { lp.setFrame(lensFrame(), display: false); panel.addChildWindow(lp, ordered: .below); lp.orderFront(nil); SkyLightSpace.island.attach([lp]) }
            v.reveal(); v.activate()
        } else if let v = caGlass, caStopTask == nil {
            v.fadeOutQuickly(after: IslandRootView.glassCoverDuration + 0.03)
            caStopTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled, let self, let v = self.caGlass else { return }
                v.deactivate()
                if let lp = self.lensPanel { self.panel.removeChildWindow(lp); lp.orderOut(nil); if !enabled { lp.contentView = nil } }
                if !enabled { self.lensPanel = nil; self.caGlass = nil }
                self.caStopTask = nil
            }
        }
    }

    private func updateLens() {
        if useCompositorGlass { updateCompositorGlass(); return }
        let enabled = UserDefaults.standard.bool(forKey: Preferences.Key.islandLens)
        let want = enabled && model.phase == .expanded
        if !enabled, lensStopTask == nil, lensView?.isHidden == true {
            removeLens()      // tắt cài đặt: giải phóng hẳn cửa sổ + view kính
            return
        }
        guard let lensView = want ? makeLensViewIfNeeded() : lensView else { return }
        if want {
            lensStopTask?.cancel(); lensStopTask = nil
            guard ScreenBackdrop.hasPermission else { Debug.log("kính: chưa có quyền Ghi màn hình"); return }
            attachLensPanel()
            lensView.activate()
            startBackdrop(lensView)
        } else if lensStopTask == nil, !lensView.isHidden {
            lensView.fadeOutQuickly()
            lensStopTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled, let self, let lv = self.lensView else { return }
                lv.deactivate()
                self.detachLensPanel()
                await lv.backdrop.stop()
                self.lensStopTask = nil
                if !UserDefaults.standard.bool(forKey: Preferences.Key.islandLens) { self.removeLens() }
                Debug.log("kính: đã dừng chụp màn hình")
            }
        }
    }

    /// Vùng kính: chỉ phủ phần đảo có thể chiếm (căn giữa, dán mép trên panel), nhỏ hơn panel 800x480 để bộ đệm vẽ và vùng chụp màn hình nhỏ đi nhiều.
    private func lensFrame() -> CGRect {
        let r = useCompositorGlass ? CAGlassView.region : LensGlassView.region
        return CGRect(x: panel.frame.midX - r.width / 2, y: panel.frame.maxY - r.height, width: r.width, height: r.height)
    }

    /// Cửa sổ kính chỉ tồn tại trên màn hình khi đảo đang mở với kính (cửa sổ ẩn khỏi màn hình thì không giữ bộ nhớ vẽ).
    private func attachLensPanel() {
        guard let lp = lensPanel, lp.parent == nil else { return }
        lp.setFrame(lensFrame(), display: false)
        panel.addChildWindow(lp, ordered: .below)
        lp.orderFront(nil)
        SkyLightSpace.island.attach([lp])
    }
    private func detachLensPanel() {
        guard let lp = lensPanel else { return }
        panel.removeChildWindow(lp); lp.orderOut(nil)
    }

    private func removeLens() {
        if let lp = lensPanel { panel.removeChildWindow(lp); lp.orderOut(nil); lp.contentView = nil }
        lensPanel = nil; lensView = nil
    }

    private func startBackdrop(_ lensView: LensGlassView) {
        guard !lensView.backdrop.isRunning, !lensStarting, let screen = panel.screen ?? NSScreen.main else { return }
        lensStarting = true
        let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? CGMainDisplayID()
        let pf = lensFrame(), sf = screen.frame
        let region = CGRect(x: pf.minX - sf.minX, y: sf.maxY - pf.maxY, width: pf.width, height: pf.height)   // điểm, gốc trên-trái của màn hình
        let windowIDs = [CGWindowID(panel.windowNumber)] + (lensPanel.map { [CGWindowID($0.windowNumber)] } ?? [])
        Task { @MainActor [weak self] in
            defer { self?.lensStarting = false }
            do {
                try await lensView.backdrop.start(region: region, displayID: id, excludingWindowIDs: windowIDs)
                Debug.log("kính: bắt đầu chụp nền \(Int(region.width))x\(Int(region.height))")
            } catch { Debug.log("kính: không chụp được nền: \(error)") }
        }
    }

    /// Panel chỉ nhận chuột (và nhận thả file) khi con trỏ đang nằm TRONG hình đảo. Ngoài ra phải xuyên chuột hoàn toàn:
    /// cửa sổ là một vùng trong suốt lớn, nếu luôn nhận chuột nó sẽ chặn click và thả file vào các cửa sổ nằm dưới.
    /// macOS chỉ gửi sự kiện kéo-thả cho cửa sổ không xuyên chuột, nên khi đang kéo file cũng cần bật đúng lúc con trỏ vào đảo.
    private func refreshInteractivity() {
        let interactive = model.pointerInside && (model.phase == .expanded || model.fileDragActive)
        if panel.ignoresMouseEvents == interactive { panel.ignoresMouseEvents = !interactive }
    }

    /// Panel đang là cửa sổ key (do bấm vào ô trả lời): trả bàn phím lại cho app người dùng đang dùng.
    /// Panel không kích hoạt Windify nên app đó vẫn là app đứng đầu; chỉ cần panel thôi làm key.
    /// Không làm thì mọi phím gõ sau đó vào ô trả lời vô hình thay vì app của người dùng.
    private func relinquishKey() {
        guard panel.isKeyWindow else { return }
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
        showPanel()
        Debug.log("panel trả bàn phím lại cho app đang dùng")
    }

    func stop() {
        hover?.stop()
        dragWatcher.stop()
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        panel.orderOut(nil)
    }

    // MARK: - Vuốt ngang để chuyển trang
    /// Dùng local monitor (thấy sự kiện TRƯỚC khi SwiftUI xử lý) để quyết định: cú vuốt này là chuyển trang hay cuộn nội dung.
    private func startSwipeMonitor() {
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.handleScroll(event) }
        }
    }

    private func handleScroll(_ event: NSEvent) -> NSEvent? {
        guard event.window === panel, model.phase == .expanded, event.hasPreciseScrollingDeltas else { return event }

        // Biên của một cú vuốt: pha `began`, hoặc im lặng quá 0.25s (phòng khi thiết bị không báo pha).
        let momentum = !event.momentumPhase.isEmpty
        let gap = event.timestamp - lastScrollTime
        lastScrollTime = event.timestamp
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) || (!momentum && gap > 0.25) { swipe.reset() }

        if momentum { return swipe.swallowsMomentum ? nil : event }   // quán tính sau khi nhấc tay
        // Quy về hướng NGÓN TAY: ngón sang trái => dx < 0, bất kể bật/tắt "cuộn tự nhiên".
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let outcome = swipe.feed(dx: event.scrollingDeltaX * sign, dy: event.scrollingDeltaY * sign) { [model] dir in
            model.canSwipe(toward: dir)
        }
        switch outcome {
        case .passThrough: return event
        case .consume: return nil
        case .switchPage(let dir):
            Debug.log("vuốt \(dir > 0 ? "sang phải (trang kế)" : "sang trái (trang trước)")")
            model.selectAdjacentPage(dir)
            return nil
        }
    }

    /// Đưa panel lên và đặt vào space riêng của SkyLight để đảo vẫn hiện trong Mission Control (cửa sổ thường của app bị ẩn ở đó). Gọi lại mỗi lần panel
    /// được đưa lên vì orderOut có thể làm mất việc thuộc space. Không có SkyLight thì chỉ còn orderFront như cũ.
    private func showPanel() {
        panel.orderFrontRegardless()
        SkyLightSpace.island.attach([panel])
    }

    /// Cửa sổ có kích thước CỐ ĐỊNH (model.maxSize): đảo co giãn bên trong. Đã thử co giãn cả cửa sổ theo phase
    /// nhưng khung hình đầu của animation bị tụt khỏi notch (đo bằng GeometryProbe), nên bỏ.
    /// Tính lại vị trí khi cắm/rút màn hình, đổi độ phân giải, mở/đóng nắp.
    func reposition() {
        guard let screen = NotchGeometry.notchScreen(), let g = NotchGeometry.detect(on: screen) else {
            Debug.log("không có màn hình notch, ẩn đảo")
            model.geometry = nil
            panel.orderOut(nil)
            return
        }
        model.geometry = g
        panel.setFrame(g.topCenteredFrame(size: model.maxSize), display: true)
        showPanel()
        Debug.log("đặt đảo: notch=\(g.notchSize) panel=\(panel.frame)")
    }

    /// Debug: lưu ảnh chụp view của đảo ra PNG (không cần quyền Screen Recording). Kính Liquid Glass có thể không hiện trong ảnh này.
    func snapshot(to url: URL) {
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let d = rep.bitmapData, rep.samplesPerPixel == 4 {
            var minX = rep.pixelsWide, maxX = -1, minY = rep.pixelsHigh, maxY = -1
            for y in 0..<rep.pixelsHigh { let row = d + y * rep.bytesPerRow
                for x in 0..<rep.pixelsWide where row[x * 4 + 3] > 128 {
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) } }
            let sc = Double(rep.pixelsWide) / host.bounds.width
            Debug.log(String(format: "ảnh chụp: hộp bao đục x=%.0f..%.0f y=%.0f..%.0f (pt), model.size=%@", Double(minX)/sc, Double(maxX)/sc, Double(minY)/sc, Double(maxY)/sc, "\(model.size)"))
        }
        if let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: url) }
    }
}

/// Panel không bao giờ là cửa sổ chính, nên phải cho phép "bấm lần đầu" ăn ngay (không cần kích hoạt trước).
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    required init(rootView: Content) {
        super.init(rootView: rootView)
        registerForDraggedTypes([.fileURL])   // chắc chắn cửa sổ này nhận kéo-thả file
    }
    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }
}
