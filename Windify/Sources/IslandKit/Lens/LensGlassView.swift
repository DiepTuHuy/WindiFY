import AppKit
import Metal
import QuartzCore

/// Kính "bẻ cong ánh sáng" tự dựng: vẽ hình đảo bằng shader Metal, lấy mẫu hình nền đã chụp (ScreenBackdrop) lệch theo pháp tuyến của mép
/// (khúc xạ), kèm tán sắc nhẹ, mờ nhẹ, viền sáng từ trên-trái và gradient đen ở trên. Hoạt động với bất kỳ hình nào phía sau.
/// View phủ cố định cả panel (800x480) và nằm DƯỚI giao diện SwiftUI; hình đảo lấy từ `LensShapeState` (đang animate) nên không cần animate khung view.
/// Việc vẽ chạy trên MỘT LUỒNG RIÊNG (`LensRenderer`): `nextDrawable()` có thể chờ tới 8–20ms khi trình ghép hình bận, nếu chờ trên main thread
/// thì animation SwiftUI của cả đảo bị rớt khung (đã đo: 46/72 khung main thread trễ >20ms).
@MainActor
final class LensGlassView: NSView {
    /// Vùng phủ của kính (điểm): rộng nhất ~636pt + dư cho lò xo nảy, cao nhất ~240pt. Bộ đệm vẽ, vùng chụp nền tỉ lệ với diện tích này.
    static let region = CGSize(width: 720, height: 300)
    private let metalLayer = CAMetalLayer()
    private let renderer: LensRenderer
    let backdrop: ScreenBackdrop

    override func makeBackingLayer() -> CALayer { metalLayer }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }     // chuột xuyên xuống giao diện SwiftUI phía trên

    init?(frame: NSRect, shape: LensShapeState) {
        guard let dev = MTLCreateSystemDefaultDevice() else { return nil }
        backdrop = ScreenBackdrop(device: dev)
        renderer = LensRenderer(device: dev, layer: metalLayer, shape: shape, backdrop: backdrop)
        super.init(frame: frame)
        wantsLayer = true
        metalLayer.device = dev
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = false
        metalLayer.maximumDrawableCount = 3
        metalLayer.contentsScale = 2
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Bật / tắt (chỉ tốn tài nguyên khi đảo đang mở)
    func activate() {
        alphaValue = 1
        guard !renderer.isRunning else { return }
        metalLayer.drawableSize = CGSize(width: bounds.width * 2, height: bounds.height * 2)
        isHidden = false
        renderer.start(link: displayLink(target: renderer, selector: #selector(LensRenderer.tick(_:))), panel: bounds.size)
    }

    /// Thu lại: ẩn kính gần như tức thì (kính ở mép dưới từng đuổi theo hình đang co làm đảo có cảm giác trễ); lớp đen SwiftUI phủ lại ngay phía trên.
    func fadeOutQuickly() {
        guard !isHidden else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.04
            animator().alphaValue = 0
        }
    }

    func deactivate() {
        renderer.stop()
        isHidden = true
    }
}

/// Phần vẽ của kính, chạy trên luồng riêng với CADisplayLink riêng. Không đụng tới AppKit/SwiftUI; chỉ đọc `LensShapeState` (đã có khóa).
final class LensRenderer: NSObject, @unchecked Sendable {
    /// Toàn float (12 phần tử = 48 byte) để bố cục bộ nhớ khớp tuyệt đối với struct `U` trong shader.
    struct Uniforms {
        var panelW: Float, panelH: Float
        var x: Float, y: Float, w: Float, h: Float      // thân đảo (điểm, gốc trên-trái của panel)
        var radius: Float, band: Float, strength: Float, blur: Float, topBlack: Float
        var pad: Float = 0
    }
    static let trace = ProcessInfo.processInfo.environment["WINDIFY_LENSLOG"] != nil

    private let device: MTLDevice
    private let layer: CAMetalLayer
    private let shape: LensShapeState
    private let backdrop: ScreenBackdrop
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private let lock = NSLock()
    private var needsRender = false
    private var generation = 0          // mỗi lần start tăng 1; luồng cũ thấy khác thì tự thoát
    private var running = false
    private var panel = CGSize(width: 800, height: 480)

    init(device: MTLDevice, layer: CAMetalLayer, shape: LensShapeState, backdrop: ScreenBackdrop) {
        self.device = device; self.layer = layer; self.shape = shape; self.backdrop = backdrop
        super.init()
        backdrop.onFrame = { [weak self] in self?.setNeedsRender() }
        shape.onChange = { [weak self] in self?.setNeedsRender() }
    }

    var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return running }
    func setNeedsRender() { lock.lock(); needsRender = true; lock.unlock() }
    private func takeNeedsRender() -> Bool { lock.lock(); defer { lock.unlock() }; let v = needsRender; needsRender = false; return v }

    /// Gọi từ main thread. `link` tạo từ view (đúng màn hình); được gắn vào run loop của luồng vẽ.
    func start(link: CADisplayLink, panel: CGSize) {
        lock.lock()
        generation += 1; running = true; needsRender = true; self.panel = panel
        let gen = generation
        lock.unlock()
        if pipeline == nil { buildPipeline() }
        let t = Thread { [weak self] in
            let rl = RunLoop.current
            link.add(to: rl, forMode: .default)
            while let self, self.isCurrent(gen) { rl.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05)) }
            link.invalidate()
            guard let self else { return }
            self.lock.lock(); let latest = self.generation == gen; self.lock.unlock()
            if latest {                                      // luồng mới hơn chưa thay thế: trả bộ nhớ drawable
                self.layer.drawableSize = CGSize(width: 1, height: 1)
                self.shape.ready = false
            }
        }
        t.name = "windify.lens"; t.qualityOfService = .userInteractive
        t.start()
    }

    func stop() {
        lock.lock(); running = false; lock.unlock()
        shape.ready = false
    }

    private func isCurrent(_ gen: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return running && generation == gen }

    private func buildPipeline() {
        guard let lib = try? device.makeLibrary(source: LensShader.source, options: nil) else { Debug.log("kính: không biên dịch được shader"); return }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "vmain"); d.fragmentFunction = lib.makeFunction(name: "fmain")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try? device.makeRenderPipelineState(descriptor: d)
        queue = device.makeCommandQueue()
    }

    @objc func tick(_ link: CADisplayLink) {
        // Tiến mô phỏng tới ĐÚNG thời điểm khung này được hiển thị (thời gian thật, không phải số khung): rớt khung không làm kính chậm hơn animation SwiftUI.
        let moving = shape.advance(to: link.targetTimestamp)
        let needs = takeNeedsRender()
        guard moving || needs else { return }
        let t0 = CACurrentMediaTime()
        render()
        if Self.trace {
            let s = shape.size
            Debug.log(String(format: "LENS ts=%.4f w=%.1f h=%.1f render=%.2fms", link.timestamp, s.width, s.height, (CACurrentMediaTime() - t0) * 1000))
        }
    }

    private func render() {
        let size = shape.size
        guard let pipeline, let queue, let (tex, cv) = backdrop.latest(), size.width > 1 else { return }
        let tw = CACurrentMediaTime()
        guard let drawable = layer.nextDrawable() else { return }
        if Self.trace, CACurrentMediaTime() - tw > 0.002 { Debug.log(String(format: "LENS nextDrawable chờ %.2fms", (CACurrentMediaTime() - tw) * 1000)) }
        let w = Float(min(size.width, panel.width)), h = Float(min(size.height, panel.height)), top = Float(shape.topRadius)
        let panelW = Float(panel.width), panelH = Float(panel.height)
        var u = Uniforms(panelW: panelW, panelH: panelH, x: (panelW - w) / 2 + top, y: 0, w: w - 2 * top, h: h,
                         radius: Float(shape.bottomRadius), band: 40, strength: 22, blur: 1.1, topBlack: 0)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let cb = queue.makeCommandBuffer(), let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentTexture(tex, index: 0)
        enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.size, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        let trace = Self.trace
        cb.addCompletedHandler { b in
            _ = cv      // giữ khung hình nền sống tới khi GPU vẽ xong
            if trace { Debug.log(String(format: "LENS gpu=%.2fms", (b.gpuEndTime - b.gpuStartTime) * 1000)) }
        }
        cb.present(drawable)
        cb.commit()
        if !shape.ready { shape.ready = true }
    }
}

enum LensShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct VOut { float4 pos [[position]]; float2 uv; };
    vertex VOut vmain(uint vid [[vertex_id]]) {
        float2 p = float2((vid << 1) & 2, vid & 2);
        VOut o; o.pos = float4(p * 2.0 - 1.0, 0, 1); o.uv = float2(p.x, 1.0 - p.y); return o;
    }
    struct U { float panelW; float panelH; float x; float y; float w; float h; float radius; float band; float strength; float blur; float topBlack; float pad; };
    // Hộp bo góc, kéo dài lên trên mép để hai góc trên nằm ngoài màn hình (đảo dán sát mép trên).
    float sdf(float2 p, constant U& u) {
        float R = u.radius;
        float2 hb = float2(u.w * 0.5, (u.h + 2.0 * R) * 0.5);
        float2 c = float2(u.x + u.w * 0.5, u.y + (u.h - 2.0 * R) * 0.5);
        float2 q = abs(p - c) - (hb - R);
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - R;
    }
    fragment float4 fmain(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], constant U& u [[buffer(0)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        float2 panel = float2(u.panelW, u.panelH);
        float2 p = in.uv * panel;
        float d = sdf(p, u);
        float alpha = 1.0 - smoothstep(-0.7, 0.7, d);
        if (alpha <= 0.0) return float4(0);
        float inside = max(-d, 0.0);
        float e = 0.75;
        float2 n = normalize(float2(sdf(p + float2(e, 0), u) - sdf(p - float2(e, 0), u),
                                    sdf(p + float2(0, e), u) - sdf(p - float2(0, e), u)) + 1e-5);
        float t = clamp(1.0 - inside / u.band, 0.0, 1.0);
        float lens = t * t * (3.0 - 2.0 * t);                  // 0 sâu bên trong, 1 sát mép
        float2 base = (p - n * lens * u.strength) / panel;       // lấy mẫu lệch vào trong: hình sát mép bị kéo giãn / bẻ cong
        float2 texSize = float2(tex.get_width(), tex.get_height());
        float2 aber = n * lens * 1.6 / texSize;                  // tán sắc: R và B lệch ngược nhau theo pháp tuyến
        float3 col = float3(0);
        const int N = 12;
        for (int i = 0; i < N; i++) {
            float a = 6.2831853 * float(i) / float(N);
            float2 o = float2(cos(a), sin(a)) * u.blur / texSize;
            col.r += tex.sample(s, base + o + aber).r;
            col.g += tex.sample(s, base + o).g;
            col.b += tex.sample(s, base + o - aber).b;
        }
        col /= float(N);
        // viền sáng kiểu phản chiếu: sáng ở cạnh trên-trái, mờ ở dưới-phải, cộng một đường mảnh sát mép
        float2 L = normalize(float2(-1.0, -1.0));
        float facing = clamp(dot(n, L) * 0.5 + 0.5, 0.0, 1.0);
        float rim = pow(t, 5.0) * (0.15 + 0.85 * facing);
        float thin = 1.0 - smoothstep(0.0, 1.2, inside);
        col += float3(1.0) * (rim * 0.40 + thin * (0.10 + 0.35 * facing));
        col = mix(col, float3(0.0), 0.12);                       // hơi tối để chữ trắng đọc được
        // Đen -> kính chuyển DẦN bằng đường cong mượt (smootherstep 6t^5-15t^4+10t^3), điểm giữa ~69% chiều cao thân đảo (đen : kính ~ 7 : 3).
        // Vùng kính ngay dưới chuyển tiếp được làm tối dần rồi sáng dần xuống đáy, để không có "hai thái cực" đen / trong suốt.
        float relY = (p.y - u.y) / max(u.h, 1.0);
        float tb = clamp((relY - 0.46) / 0.46, 0.0, 1.0);
        float black = 1.0 - tb * tb * tb * (tb * (tb * 6.0 - 15.0) + 10.0);
        float soft = 0.30 * (1.0 - smoothstep(0.55, 1.0, relY));     // hơi tối nhẹ ở vùng kính phía trên, hết dần xuống đáy
        col = mix(col, float3(0.0), clamp(soft, 0.0, 1.0));
        col = mix(col, float3(0.0), black);
        return float4(col * alpha, alpha);
    }
    """
}
