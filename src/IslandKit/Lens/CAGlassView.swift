import AppKit
import SwiftUI
import QuartzCore

/// Kính "bẻ cong ánh sáng" dựng bằng chính các lớp của bộ ghép hình macOS (CABackdropLayer + bộ lọc `glassBackground` + hình SDF),
/// y hệt cách `NSGlassEffectView` của Apple tự dựng. KHÔNG chụp màn hình: không cần quyền Ghi màn hình, không có chấm tím trên menu bar,
/// không có bộ nhớ đệm khung hình nền; việc bẻ cong do WindowServer làm với MỌI thứ nằm phía sau cửa sổ.
/// Dùng API riêng của QuartzCore (cho phép vì app dùng cá nhân): mọi lớp/khóa đều kiểm tra tồn tại, thiếu thì `isAvailable` = false và app tự rơi về kính Apple công khai.
@MainActor
final class CAGlassView: NSView {
    /// Hình kính: hộp bo góc kéo dài lên trên mép (hai góc trên nằm ngoài cửa sổ vì đảo dán sát mép trên màn hình), giống shader Metal cũ.
    struct Style {
        // Hiệu chỉnh bằng nền lưới thử + so với kính Metal cũ (cùng độ cong sát mép, tán sắc nhẹ, nền ở giữa nét): đo ngày 2026-12-02.
        var innerRefraction = -32.0, innerHeight = 32.0
        var outerRefraction = 0.0, outerHeight = 0.0
        var blur = 0.0
        var aberrationAmount = 3.5, aberrationHeight = 32.0
        /// Các khóa khác của `glassBackground` (ghi đè trực tiếp, tên đầy đủ "inputXxx").
        var extra: [String: Double] = [:]
    }

    static let region = CGSize(width: 800, height: 300)
    private let shape: LensShapeState
    private let backdrop: CALayer
    private let element: CALayer
    private let sdf: CALayer
    private let darken = CAGradientLayer()
    /// Cạnh sáng ở đáy đảo: chính hiệu ứng `CASDFKeyFillHighlightEffect` mà `NSGlassEffectView` của Apple dùng cho mép kính (nằm trên kính và lớp tối).
    private let edge: CALayer?
    private let edgeElement: CALayer?
    /// Mặt nạ hai lớp: ngang (sáng đều hai bên, giữa dịu hơn, tắt sát hai đầu như ảnh mẫu) và dọc (chỉ dải đáy).
    private let edgeMaskH = CAGradientLayer()
    private let edgeMask = CAGradientLayer()
    private var link: CADisplayLink?
    private let style: Style

    override func makeBackingLayer() -> CALayer { CALayer() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    nonisolated static func env(_ key: String) -> Double? { ProcessInfo.processInfo.environment[key].flatMap(Double.init) }

    // MARK: Có dùng được không
    private static func layerClass(_ name: String) -> CALayer.Type? { NSClassFromString(name) as? CALayer.Type }
    private static func makeFilter(_ type: String) -> NSObject? {
        guard let cls = NSClassFromString("CAFilter") as? NSObject.Type else { return nil }
        let sel = NSSelectorFromString("filterWithType:")
        guard cls.responds(to: sel) else { return nil }
        return cls.perform(sel, with: type)?.takeUnretainedValue() as? NSObject
    }
    /// Kiểm tra MỘT lần (tạo thử một bộ lọc): hệ thống phải có đủ các lớp và khóa mà kính cần.
    static let isAvailable: Bool = {
        guard layerClass("CABackdropLayer") != nil, layerClass("CASDFLayer") != nil, layerClass("CASDFElementLayer") != nil,
              let f = makeFilter("glassBackground"), let keys = f.value(forKey: "inputKeys") as? [String] else { return false }
        return keys.contains("inputSourceSublayerName") && keys.contains("inputInnerRefractionAmount")
    }()

    /// Bộ lọc `glassBackground` đã chỉnh theo `style` (nil nếu hệ thống thiếu). Dùng chung cho kính đảo và kính thẻ lockscreen.
    static func makeGlassFilter(_ style: Style) -> NSObject? {
        guard let f = makeFilter("glassBackground"), let keys = f.value(forKey: "inputKeys") as? [String] else { return nil }
        func set(_ key: String, _ v: Any) { if keys.contains(key) { f.setValue(v, forKey: key) } }      // khóa lạ gây NSUnknownKeyException: chỉ ghi khóa có thật
        set("inputSourceSublayerName", "@0")
        set("inputInnerRefractionAmount", style.innerRefraction); set("inputInnerRefractionHeight", style.innerHeight)
        set("inputOuterRefractionAmount", style.outerRefraction); set("inputOuterRefractionHeight", style.outerHeight)
        set("inputRefractionDistance0", -1.0); set("inputRefractionDistance1", 0.0); set("inputRefractionOpacity", 1.0)
        set("inputBlurRadius", style.blur)
        // Mặc định của Apple làm mờ cả mặt kính (nền bị nhòe như kính mờ); mặc định ở đây kính TRONG: chỉ mờ khi style.blur > 0.
        for i in 0..<4 { set("inputBlurOpacity\(i)", style.blur > 0 ? 1.0 : 0.0); set("inputBlurDistance\(i)", 0.0) }
        set("inputFaceOpacity", 0.0)      // không "mặt kính" đục
        for k in ["inputBlurFillBlurRadius", "inputBlurFillLightenOpacity", "inputBlurFillDarkenOpacity", "inputBlurFillNormalOpacity",
                  "inputBleedOpacity", "inputBleedAmount", "inputBleedHeight", "inputShadowOpacity", "inputRingShadowOpacity"] { set(k, 0.0) }
        if style.aberrationAmount != 0 {
            set("inputAberrationAmount", style.aberrationAmount); set("inputAberrationHeight", style.aberrationHeight)
            set("inputAberrationOffset", 0.0); set("inputAberrationAngle", 0.0)
        }
        for (k, v) in style.extra { set(k, v) }
        // Chỉ để chỉnh thông số lúc thử: WINDIFY_GLASS_SET="inputInnerRefractionAmount=-40,inputBlurRadius=0"
        if let raw = ProcessInfo.processInfo.environment["WINDIFY_GLASS_SET"] {
            for pair in raw.split(separator: ",") {
                let kv = pair.split(separator: "=").map(String.init)
                if kv.count == 2, let d = Double(kv[1]) { set(kv[0], d) }
            }
        }
        return f
    }

    /// Ba lớp dựng kính: backdrop (có bộ lọc), SDF (hình kính, có `CASDFOutputEffect` như của Apple), phần tử hình (hộp bo góc).
    static func makeLayers(style: Style) -> (backdrop: CALayer, sdf: CALayer, element: CALayer)? {
        guard let bdCls = layerClass("CABackdropLayer"), let sdfCls = layerClass("CASDFLayer"), let elCls = layerClass("CASDFElementLayer"),
              let f = makeGlassFilter(style) else { return nil }
        let backdrop = bdCls.init(), sdf = sdfCls.init(), element = elCls.init()
        backdrop.name = "@0"
        backdrop.setValue(true, forKey: "windowServerAware")
        backdrop.setValue("windify.glass", forKey: "groupName")
        // Mặc định CABackdropLayer lấy mẫu nền ở nửa độ phân giải (scale 0.5): nền qua kính bị nhòe. Dùng đủ độ phân giải.
        backdrop.setValue(env("WINDIFY_GLASS_SCALE") ?? 1.0, forKey: "scale")
        sdf.name = "@0"
        // Lớp SDF của Apple luôn có `effect = CASDFOutputEffect`; thiếu thì lớp tự vẽ hình trường khoảng cách (các dải màu) đè lên kính.
        if let cls = NSClassFromString("CASDFOutputEffect") as? NSObject.Type, sdf.responds(to: NSSelectorFromString("setEffect:")) { sdf.setValue(cls.init(), forKey: "effect") }
        let holder = CALayer(); holder.frame = .zero
        holder.addSublayer(element); sdf.addSublayer(holder); backdrop.addSublayer(sdf)
        backdrop.filters = ProcessInfo.processInfo.environment["WINDIFY_GLASS_NOFILTER"] != nil ? [] : [f]
        return (backdrop, sdf, element)
    }

    // MARK: Cạnh sáng đáy
    /// Thông số cạnh sáng: góc là hướng ÁNH SÁNG đến mép (rad), `height` = độ dày vạch sáng (1 ~ 1pt = 2px Retina, như ảnh mẫu của người dùng; 0,5 chỉ 1px; 2 ~ 2pt bị chê quá dày; đo bằng profile độ sáng ngang mép), `spread` = độ rộng góc sáng.
    /// Cả đèn chính lẫn đèn phụ cùng chiếu vào đáy nên chỉ cạnh dưới sáng. Chỉnh khi thử: WINDIFY_HL_SET="keyAngle=-1.57,keyHeight=1".
    static let edgeDefaults: [String: Double] = [
        "keyAngle": -Double.pi / 2, "keyHeight": 1, "keySpread": 2.2, "keyAmount": 0.8,
        "fillAngle": -Double.pi / 2, "fillHeight": 1, "fillSpread": 2.2, "fillAmount": 0.5,
        "curvature": 0.75,
    ]
    /// Chiều cao (pt) của dải cạnh dưới được giữ lại (phần trên mờ dần tới 0). `WINDIFY_EDGE_FADE` để chỉnh.
    static let edgeBand: Double = env("WINDIFY_EDGE_FADE") ?? 34

    static func makeEdgeLight() -> (sdf: CALayer, element: CALayer)? {
        guard ProcessInfo.processInfo.environment["WINDIFY_GLASS_NORIM"] == nil,
              let sdfCls = layerClass("CASDFLayer"), let elCls = layerClass("CASDFElementLayer"),
              let effCls = NSClassFromString("CASDFKeyFillHighlightEffect") as? NSObject.Type else { return nil }
        let eff = effCls.init()
        var props = edgeDefaults
        if let raw = ProcessInfo.processInfo.environment["WINDIFY_HL_SET"] {
            for pair in raw.split(separator: ",") { let kv = pair.split(separator: "=").map(String.init); if kv.count == 2, let d = Double(kv[1]) { props[kv[0]] = d } }
        }
        for (k, v) in props {
            // Khóa lạ gây NSUnknownKeyException: chỉ ghi thuộc tính có setter thật.
            if eff.responds(to: NSSelectorFromString("set" + k.prefix(1).uppercased() + k.dropFirst() + ":")) { eff.setValue(v, forKey: k) }
        }
        let sdf = sdfCls.init(), element = elCls.init()
        sdf.name = "edgelight"
        guard sdf.responds(to: NSSelectorFromString("setEffect:")) else { return nil }
        sdf.setValue(eff, forKey: "effect")
        let holder = CALayer(); holder.frame = .zero
        holder.addSublayer(element); sdf.addSublayer(holder)
        sdf.isOpaque = false
        return (sdf, element)
    }

    init?(shape: LensShapeState, style: Style = Style()) {
        guard let layers = Self.makeLayers(style: style) else { return nil }
        self.shape = shape; self.style = style
        backdrop = layers.backdrop; sdf = layers.sdf; element = layers.element
        let e = Self.makeEdgeLight()
        edge = e?.sdf; edgeElement = e?.element
        super.init(frame: CGRect(origin: .zero, size: Self.region))
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(backdrop)
        // Lớp tối: đen -> trong (đen : kính ~ 7 : 3) như shader cũ; nằm TRÊN kính, cắt theo cùng hình.
        darken.colors = Self.darkenStops.map { CGColor(gray: 0, alpha: $0.1) }
        darken.locations = Self.darkenStops.map { NSNumber(value: $0.0) }
        darken.startPoint = CGPoint(x: 0.5, y: 1); darken.endPoint = CGPoint(x: 0.5, y: 0)   // lớp không lật: y=1 là mép trên
        darken.masksToBounds = true
        layer?.addSublayer(darken)
        if ProcessInfo.processInfo.environment["WINDIFY_GLASS_NODARKEN"] != nil { darken.isHidden = true }
        if let edge {
            edgeMask.startPoint = CGPoint(x: 0.5, y: 1); edgeMask.endPoint = CGPoint(x: 0.5, y: 0)      // y=1 là mép trên
            edgeMask.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1)]
            edgeMaskH.startPoint = CGPoint(x: 0, y: 0.5); edgeMaskH.endPoint = CGPoint(x: 1, y: 0.5)
            // Sáng đều hai bên, giữa dịu hơn một chút (người dùng: "dàn ánh sáng ra đều 2 bên, ở giữa bớt sáng"); chỉ tắt ở sát hai đầu.
            edgeMaskH.colors = [0, 1, 0.55, 1, 0].map { CGColor(gray: 0, alpha: $0) }
            edgeMaskH.locations = [0.02, 0.16, 0.5, 0.84, 0.98]
            edgeMaskH.mask = edgeMask
            edge.mask = edgeMaskH
            layer?.addSublayer(edge)
        }
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    /// (vị trí 0...1 từ trên xuống, độ đen). Công thức của shader Metal cũ (smootherstep 6t^5-15t^4+10t^3 từ đen sang kính + chút tối nhẹ ở vùng kính phía trên
    /// + tối 12% đều cho chữ trắng đọc được), nhưng theo yêu cầu đã đẩy điểm giữa từ ~69% lên ~80% (đen : kính ~ 8 : 2: kính ít hơn để nút/chữ trong
    /// vùng kính dễ nhìn) và giữ đoạn chuyển rộng (0,53 -> 1,07, hết ở đáy) với 48 điểm mẫu để mượt, không thấy vạch.
    static let darkenStops: [(Double, CGFloat)] = (0...48).map { i in
        let r = Double(i) / 48
        let tb = min(max((r - 0.53) / (1.07 - 0.53), 0), 1)
        let black = 1 - tb * tb * tb * (tb * (tb * 6 - 15) + 10)
        let ss = min(max((r - 0.55) / 0.45, 0), 1)
        let soft = 0.30 * (1 - ss * ss * (3 - 2 * ss))
        let total = 1 - (1 - 0.12) * (1 - soft) * (1 - black)       // ba lớp tối chồng lên nhau (như mix() liên tiếp trong shader)
        return (r, CGFloat(min(1, total)))
    }

    // MARK: Bật / tắt
    func activate() {
        guard link == nil else { return }
        isHidden = false
        layoutShape(shape.size, animated: false)
        link = displayLink(target: self, selector: #selector(tick(_:)))
        link?.add(to: .main, forMode: .common)
        shape.ready = true
    }

    /// Tắt kính sau `delay` giây (chờ lớp đen của SwiftUI phủ kín thân đảo đang co, nếu không thân đảo "bật" từ trong suốt sang đen).
    /// `reveal()` hủy lần tắt đang chờ (đảo mở lại ngay).
    func fadeOutQuickly(after delay: TimeInterval = 0) {
        guard !isHidden else { return }
        pendingFade?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isHidden else { return }
            NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.04; self.animator().alphaValue = 0 }
        }
        pendingFade = work
        if delay > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) } else { work.perform() }
    }
    private var pendingFade: DispatchWorkItem?

    func deactivate() {
        pendingFade?.cancel(); pendingFade = nil
        link?.invalidate(); link = nil
        isHidden = true
        alphaValue = 1
        shape.ready = false
    }

    func reveal() { pendingFade?.cancel(); pendingFade = nil; alphaValue = 1 }

    @objc private func tick(_ l: CADisplayLink) {
        let moving = shape.advance(to: l.targetTimestamp)
        if moving || lastApplied != shape.size { layoutShape(shape.size, animated: false) }
    }

    // MARK: Hình
    private var lastApplied: CGSize = .zero

    /// Đặt hình kính theo kích thước đảo đang animate. Hộp bo góc kéo dài lên trên cửa sổ để hai góc trên bị cắt (đảo dán mép trên).
    private func layoutShape(_ size: CGSize, animated: Bool) {
        guard size.width > 1 else { return }
        lastApplied = size
        let W = bounds.width, H = bounds.height
        let top = shape.topRadius, R = shape.bottomRadius
        let w = min(size.width, W) - 2 * top, h = min(size.height, H)
        let x = (W - (w + 2 * top)) / 2 + top
        CATransaction.begin(); CATransaction.setDisableActions(true)
        backdrop.frame = bounds
        sdf.frame = bounds
        // Hệ tọa độ lớp KHÔNG lật: y tăng lên trên; mép trên cửa sổ là y = H.
        element.frame = CGRect(x: x, y: H - h, width: w, height: h + 2 * R)
        element.cornerRadius = R
        darken.frame = CGRect(x: x, y: H - h, width: w, height: h)
        darken.cornerRadius = R
        darken.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]        // chỉ hai góc DƯỚI
        if let edge, let edgeElement {
            edge.frame = bounds
            edgeElement.frame = element.frame
            edgeElement.cornerRadius = R
            // Chỉ giữ dải đáy: mặt nạ phủ thân đảo, trong suốt ở trên, đặc ở `edgeBand` pt cuối.
            edgeMaskH.frame = CGRect(x: x - 4, y: H - h, width: w + 8, height: h)
            edgeMask.frame = edgeMaskH.bounds
            let solidFrom = min(0.98, max(0.02, 1 - CGFloat(Self.edgeBand) / max(h, 1)))
            edgeMask.locations = [NSNumber(value: Double(solidFrom * 0.55)), NSNumber(value: Double(solidFrom))]
        }
        CATransaction.commit()
    }
}

// MARK: - Kính cho thẻ (lockscreen)

/// Kính bẻ cong cho một thẻ hình chữ nhật bo góc (thẻ nhạc trên lockscreen): cùng bộ lọc như kính của đảo nhưng nhẹ hơn và có mờ + hơi tối để chữ đọc được
/// trên mọi hình nền. Co giãn theo khung của view (SwiftUI đặt khung).
@MainActor
final class CAGlassCardView: NSView {
    /// Độ mờ mặc định của thẻ (người dùng chỉnh được trong Cài đặt > Màn hình khóa).
    static let defaultBlur = 2.5
    static func style(blur: Double) -> CAGlassView.Style {
        CAGlassView.Style(innerRefraction: -28, innerHeight: 22, blur: blur, aberrationAmount: 3, aberrationHeight: 22)
    }
    private let backdrop: CALayer, sdf: CALayer, element: CALayer
    private let tint = CALayer()
    var cornerRadius: CGFloat { didSet { relayout() } }

    override func makeBackingLayer() -> CALayer { CALayer() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private(set) var blur: Double

    init?(cornerRadius: CGFloat, blur: Double = CAGlassCardView.defaultBlur, darkness: CGFloat = 0.20) {
        guard let layers = CAGlassView.makeLayers(style: CAGlassCardView.style(blur: blur)) else { return nil }
        self.blur = blur
        backdrop = layers.backdrop; sdf = layers.sdf; element = layers.element
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(backdrop)
        tint.backgroundColor = CGColor(gray: 0, alpha: darkness)
        layer?.addSublayer(tint)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() { super.layout(); relayout() }

    /// Đổi độ mờ khi đang chạy (thanh trượt trong Cài đặt): dựng lại bộ lọc, giữ nguyên các lớp.
    func setBlur(_ value: Double) {
        guard value != blur, let f = CAGlassView.makeGlassFilter(CAGlassCardView.style(blur: value)) else { return }
        blur = value
        backdrop.filters = [f]
    }

    private func relayout() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        backdrop.frame = bounds; sdf.frame = bounds
        element.frame = bounds; element.cornerRadius = cornerRadius
        tint.frame = bounds; tint.cornerRadius = cornerRadius
        CATransaction.commit()
    }
}

/// Dùng trong SwiftUI: nền kính của thẻ. Không có lớp kính của bộ ghép hình thì không vẽ gì (nơi gọi dùng kính Apple công khai).
struct CAGlassCard: NSViewRepresentable {
    let cornerRadius: CGFloat
    var blur: Double = CAGlassCardView.defaultBlur
    static var isAvailable: Bool { CAGlassView.isAvailable }
    func makeNSView(context: Context) -> NSView { CAGlassCardView(cornerRadius: cornerRadius, blur: blur) ?? NSView() }
    func updateNSView(_ v: NSView, context: Context) {
        guard let card = v as? CAGlassCardView else { return }
        card.cornerRadius = cornerRadius; card.setBlur(blur)
    }
}
