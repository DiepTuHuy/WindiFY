import AppKit
import Metal
import MetalKit
import ScreenCaptureKit
import CoreMedia
import QuartzCore

// Bản mẫu: kính "bẻ cong ánh sáng" tự dựng bằng Swift + Metal. Chụp vùng phía sau cửa sổ bằng ScreenCaptureKit (loại trừ chính cửa sổ này),
// rồi shader tính khúc xạ theo khoảng cách tới mép (SDF), tán sắc nhẹ, viền sáng, mờ nhẹ, gradient đen ở trên.
let shaderSource = """
#include <metal_stdlib>
using namespace metal;
struct VOut { float4 pos [[position]]; float2 uv; };
vertex VOut vmain(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    VOut o; o.pos = float4(p * 2.0 - 1.0, 0, 1); o.uv = float2(p.x, 1.0 - p.y); return o;
}
struct U { float2 size; float radius; float band; float strength; float blur; float topBlack; float pad; };
float sdf(float2 p, float2 size, float R) {
    // hộp bo góc, kéo dài lên trên mép để hai góc trên nằm ngoài màn hình (đảo dán sát mép trên)
    float2 hb = float2(size.x * 0.5, (size.y + 2.0 * R) * 0.5);
    float2 c = float2(size.x * 0.5, (size.y - 2.0 * R) * 0.5);
    float2 q = abs(p - c) - (hb - R);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - R;
}
fragment float4 fmain(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], constant U& u [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 p = in.uv * u.size;
    float d = sdf(p, u.size, u.radius);
    float alpha = 1.0 - smoothstep(-1.0, 1.0, d);
    if (alpha <= 0.0) return float4(0);
    float inside = max(-d, 0.0);
    float e = 1.0;
    float2 n = normalize(float2(sdf(p + float2(e, 0), u.size, u.radius) - sdf(p - float2(e, 0), u.size, u.radius),
                                sdf(p + float2(0, e), u.size, u.radius) - sdf(p - float2(0, e), u.size, u.radius)) + 1e-5);
    float t = clamp(1.0 - inside / u.band, 0.0, 1.0);
    float lens = t * t * (3.0 - 2.0 * t);                 // 0 ở sâu bên trong, 1 sát mép
    float2 off = -n * lens * u.strength;                   // lấy mẫu lệch vào trong: hình sát mép bị kéo giãn / bẻ cong
    float2 texSize = float2(tex.get_width(), tex.get_height());
    float2 base = (p + off) / u.size;
    // mờ nhẹ (đĩa 12 điểm) + tán sắc: kênh R và B lệch ngược nhau theo hướng pháp tuyến
    float3 col = float3(0);
    float2 aber = n * lens * 2.5 / texSize;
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
    float thin = 1.0 - smoothstep(0.0, 2.2, inside);
    col += float3(1.0) * (rim * 0.45 + thin * (0.10 + 0.35 * facing));
    // hơi tối + tăng tương phản nhẹ cho chữ trắng đọc được
    col = mix(col, float3(0.0), 0.10);
    // gradient đen ở trên (notch + hàng tab)
    float y = in.uv.y;
    float black = 1.0 - smoothstep(u.topBlack * 0.55, u.topBlack, y);
    col = mix(col, float3(0.0), black);
    return float4(col * alpha, alpha);
}
"""

struct Uniforms { var size: SIMD2<Float>; var radius: Float; var band: Float; var strength: Float; var blur: Float; var topBlack: Float; var pad: Float = 0 }

final class MetalView: NSView {
    let metalLayer = CAMetalLayer()
    override func makeBackingLayer() -> CALayer { metalLayer }
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }
}

final class Renderer: NSObject, SCStreamOutput {
    let device = MTLCreateSystemDefaultDevice()!
    lazy var queue = device.makeCommandQueue()!
    var pipeline: MTLRenderPipelineState!
    var cache: CVMetalTextureCache!
    let layer: CAMetalLayer
    var uniforms: Uniforms
    var frames = 0
    var callbacks = 0

    init(layer: CAMetalLayer, uniforms: Uniforms) {
        self.layer = layer; self.uniforms = uniforms
        super.init()
        layer.device = device; layer.pixelFormat = .bgra8Unorm; layer.framebufferOnly = true; layer.isOpaque = false
        layer.contentsScale = 2; layer.drawableSize = CGSize(width: Double(uniforms.size.x), height: Double(uniforms.size.y))
        let lib = try! device.makeLibrary(source: shaderSource, options: nil)
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "vmain"); d.fragmentFunction = lib.makeFunction(name: "fmain")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try! device.makeRenderPipelineState(descriptor: d)
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        callbacks += 1
        guard type == .screen, let pb = CMSampleBufferGetImageBuffer(sb) else { if callbacks < 5 { print("cb sin buffer type=\(type.rawValue)") }; return }
        var cvTex: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb), 0, &cvTex)
        guard let cvTex, let tex = CVMetalTextureGetTexture(cvTex) else { print("không tạo được texture"); return }
        guard let drawable = layer.nextDrawable() else { print("không có drawable, size \(layer.drawableSize)"); return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        let cb = queue.makeCommandBuffer()!
        let enc = cb.makeRenderCommandEncoder(descriptor: pass)!
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentTexture(tex, index: 0)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.size, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cb.addCompletedHandler { _ in _ = cvTex }   // giữ texture sống tới khi GPU xong
        cb.present(drawable); cb.commit()
        frames += 1
    }
}

var keepStream: SCStream?   // phải giữ tham chiếu, nếu không stream bị giải phóng và dừng chụp
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main!
let f = screen.frame
let W: CGFloat = 560, H: CGFloat = 200
let panel = NSPanel(contentRect: NSRect(x: f.midX - W / 2, y: f.maxY - H, width: W, height: H),
                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
panel.level = .init(rawValue: 1300); panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.ignoresMouseEvents = true
let mv = MetalView(frame: NSRect(x: 0, y: 0, width: W, height: H))
panel.contentView = mv
// nhãn mẫu để xem độ đọc chữ
func label(_ s: String, _ size: CGFloat, _ y: CGFloat, _ alpha: CGFloat = 1) {
    let t = NSTextField(labelWithString: s); t.font = .systemFont(ofSize: size, weight: .semibold); t.textColor = NSColor(white: 1, alpha: alpha)
    t.frame = NSRect(x: 150, y: y, width: 380, height: size + 6); mv.addSubview(t)
}
label("Lean On (feat. MØ & DJ Snake)", 16, 118); label("Major Lazer · Peace Is The Mission", 12, 98, 0.65); label("0:34   ━━━━━━━━━━━━━━━━━━   -2:21", 11, 62, 0.7); label("⏮        ⏸        ⏭", 22, 24)
let art = NSView(frame: NSRect(x: 28, y: 40, width: 100, height: 100)); art.wantsLayer = true
art.layer?.backgroundColor = NSColor(red: 0.8, green: 0.2, blue: 0.4, alpha: 1).cgColor; art.layer?.cornerRadius = 14; mv.addSubview(art)

let params = CommandLine.arguments.dropFirst().compactMap { Float($0) }
let strength = params.count > 0 ? params[0] : 46, band = params.count > 1 ? params[1] : 80, blur = params.count > 2 ? params[2] : 2.2
let scale: Float = 2
let renderer = Renderer(layer: mv.metalLayer, uniforms: Uniforms(size: SIMD2(Float(W) * scale, Float(H) * scale), radius: 34 * scale, band: band, strength: strength, blur: blur, topBlack: 0.62))
panel.orderFrontRegardless()

Task {
    try? await Task.sleep(nanoseconds: 400_000_000)
    do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) }) ?? content.displays.first else { print("không có display"); return }
        let mine = content.windows.filter { $0.windowID == CGWindowID(panel.windowNumber) }
        let filter = SCContentFilter(display: display, excludingWindows: mine)
        let cfg = SCStreamConfiguration()
        cfg.sourceRect = CGRect(x: f.midX - W / 2, y: 0, width: W, height: H)      // điểm, gốc trên-trái của màn hình
        cfg.width = Int(W) * 2; cfg.height = Int(H) * 2; cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.queueDepth = 3; cfg.minimumFrameInterval = CMTime(value: 1, timescale: 60); cfg.showsCursor = false
        let stream = SCStream(filter: filter, configuration: cfg, delegate: nil)
        keepStream = stream
        try stream.addStreamOutput(renderer, type: .screen, sampleHandlerQueue: DispatchQueue(label: "lens.frames", qos: .userInteractive))
        try await stream.startCapture()
        print("đang chụp, loại trừ \(mine.count) cửa sổ của chính nó")
    } catch { print("LỖI:", error) }
}
Timer.scheduledTimer(withTimeInterval: Double(ProcessInfo.processInfo.environment["LENS_SECS"] ?? "25") ?? 25, repeats: false) { _ in print("frames:", renderer.frames, "callbacks:", renderer.callbacks); exit(0) }
app.run()
