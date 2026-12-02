import SwiftUI

/// Giao diện gốc của đảo. Cửa sổ chứa nó lớn hơn đảo; hình đảo co giãn bên trong bằng animation SwiftUI
/// (mượt hơn nhiều so với animate khung NSWindow). Luôn căn giữa, dán mép trên.
struct IslandRootView: View {
    let model: IslandModel
    let lens: LensShapeState
    @AppStorage(Preferences.Key.islandGlass) private var glassPref = false
    @AppStorage(Preferences.Key.islandLens) private var lensEnabled = false
    /// Kính của hệ thống chỉ dùng khi KHÔNG bật kính tự dựng.
    private var glassEnabled: Bool { glassPref && !lensEnabled }
    @State private var lensTask: Task<Void, Never>?
    /// 0 = đen đặc toàn bộ, 1 = lộ kính (nửa dưới). Điều khiển riêng bằng withAnimation trong onChange:
    /// gắn `.animation(_, value:)` lên chính lớp nền sẽ ghi đè lò xo bong bóng của lớp đó (đã đo, xem ARCHITECTURE.md mục 20).
    @State private var glassMix: Double = 0
    @State private var showGlass = false
    /// Thời gian lớp đen phủ lại kính khi đảo thu về (xem `updateGlass`); `IslandController` chờ đúng chừng đó rồi mới tắt cửa sổ kính.
    static let glassCoverDuration = 0.20
    /// Độ tối nhẹ của kính để chữ trắng còn đọc được (WINDIFY_GLASS_DIM để thử mức khác, 0...1).
    private static let glassDim = CGFloat(Double(ProcessInfo.processInfo.environment["WINDIFY_GLASS_DIM"] ?? "") ?? 0.06)
    /// Gradient đen -> kính mượt (xấp xỉ smootherstep từ 46% đến 92% chiều cao): điểm giữa ~69%, đen : kính ~ 7 : 3 mà không có ranh giới cứng.
    private static let blackToGlassStops: [Gradient.Stop] = [
        .init(color: .black, location: 0.46),
        .init(color: .black.opacity(0.95), location: 0.52),
        .init(color: .black.opacity(0.80), location: 0.58),
        .init(color: .black.opacity(0.58), location: 0.64),
        .init(color: .black.opacity(0.36), location: 0.70),
        .init(color: .black.opacity(0.18), location: 0.76),
        .init(color: .black.opacity(0.06), location: 0.84),
        .init(color: .black.opacity(0), location: 0.92),
    ]
    /// Kính trong (clear) có phản ứng với con trỏ (interactive: ánh sáng chạy theo chuột như kính thật của Apple); độ tối rất nhẹ.
    private func glassVariant(_ on: Bool) -> Glass {
        on ? .clear.tint(.black.opacity(Self.glassDim)).interactive() : .identity
    }

    var body: some View {
        let size = model.size
        let growing = model.growing
        let phase = model.phase
        let shape = NotchShape(topRadius: model.topRadius, bottomRadius: model.bottomRadius)

        // Mọi hiệu ứng kính (nền đảo, tab, nút) nằm trong MỘT GlassEffectContainer để hệ thống vẽ chung (theo tài liệu Apple).
        GlassEffectContainer(spacing: 0) {
        content
            .padding(.horizontal, model.topRadius)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // Theo tài liệu Apple ("Applying Liquid Glass to custom views"): glassEffect bọc lên CHÍNH nội dung, hệ thống vẽ kính phía sau
            // và thêm hiệu ứng ánh sáng lên nội dung. Lớp đen gradient (notch + hàng tab) là một phần của nội dung đó, nằm TRÊN kính;
            // không che mặt nạ lên kính vì sẽ làm mất tính chất kính.
            .background(alignment: .top) {
                if glassEnabled {
                    LinearGradient(stops: Self.blackToGlassStops,
                                   startPoint: .top, endPoint: .bottom)
                        .allowsHitTesting(false)
                }
            }
            .clipShape(shape)   // chỉ cắt NỘI DUNG; kính áp sau để viền sáng/bóng của kính không bị cắt theo
            .glassEffect(glassVariant(showGlass), in: shape)
        }
            .animation(Bubble.shape(growing: growing), value: phase)
            .background {
                // Đen phủ kín khi thu gọn / peek / lúc đang nở; khi mở rộng với kính thì mờ đi SAU khi hình đã nở gần xong để lộ kính.
                // Độ trong suốt điều khiển riêng bằng withAnimation trong onChange (không gắn .animation(value:) lên lớp có hình học).
                // Bóng chỉ đổ từ hình đảo (không từ nội dung) để animation rẻ hơn.
                shape.fill(Color.black)
                    .shadow(color: .black.opacity(phase == .expanded && !glassEnabled && !lensEnabled ? 0.35 : 0), radius: 14, y: 6)
                    .opacity(1 - glassMix)
                    .animation(Bubble.shape(growing: growing), value: phase)
                // Viền sáng khi cắm / rút sạc: cùng hình với lớp đen nên bám đúng đường viền đang animate.
                ChargeGlow(shape: shape, effect: phase == .expanded ? nil : model.chargeEffect)     // đang mở rộng thì bỏ viền sáng: vẽ trên hình đảo lớn tốn thêm ~28MB (đo footprint)
            }
            // Hai chiều dùng hai spring khác nhau: đó là thứ tạo cảm giác "bong bóng".
            .frame(width: size.width)
            .animation(Bubble.width(growing: growing), value: size.width)
            .frame(height: size.height)
            .animation(Bubble.height(growing: growing), value: size.height)
            // Đo kích thước ĐANG animate của đảo (SwiftUI nội suy từng khung) để shader kính vẽ đúng hình đó.
            .background(GeometryReader { g in
                Color.clear.onChange(of: g.size, initial: true) { _, new in
                    lens.growing = model.growing
                    lens.target = new
                    lens.topRadius = model.topRadius
                    lens.bottomRadius = model.bottomRadius
                }
            })
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
            .preferredColorScheme(.dark)
            .onChange(of: model.phase) { _, new in updateGlass(for: new) }
            .onChange(of: glassEnabled) { _, _ in updateGlass(for: model.phase) }
            .onChange(of: lensEnabled) { _, _ in updateGlass(for: model.phase) }
    }

    private func updateGlass(for phase: IslandPhase) {
        lensTask?.cancel()
        if phase == .expanded && lensEnabled {
            // Kính tự dựng: chờ có khung hình nền đầu tiên rồi mới cho lớp đen tan đi (thiếu quyền Ghi màn hình thì giữ đen, không bao giờ trong suốt hẳn).
            lensTask = Task { @MainActor in
                for _ in 0..<24 {
                    if lens.ready { break }
                    try? await Task.sleep(for: .milliseconds(50))
                    if Task.isCancelled { return }
                }
                guard lens.ready, model.phase == .expanded, !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.30)) { glassMix = 1 }
            }
        } else if phase == .expanded && glassEnabled {
            showGlass = true
            withAnimation(.easeInOut(duration: 0.36).delay(0.14)) { glassMix = 1 }
        } else {
            // Đen phủ lại TỪ TỪ theo nhịp đảo đang co (trước đây 35ms, hợp lúc đảo co chỉ vài khung; nay đảo còn to ~0,3s nên 35ms làm thân
            // đảo "bật" từ trong suốt sang đen = một khung chớp). Kính chỉ được gỡ sau khi đen đã phủ kín.
            withAnimation(.easeInOut(duration: Self.glassCoverDuration)) { glassMix = 0 }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(Self.glassCoverDuration + 0.03))
                if !(model.phase == .expanded && glassEnabled) { showGlass = false }
            }
        }
    }

    @ViewBuilder private var content: some View {
        ZStack(alignment: .top) {
            switch model.phase {
            case .closed:
                Color.clear
            case .peek:
                if let a = model.center.current {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            a.leading().frame(width: a.peekExtraWidth)
                            Spacer(minLength: model.notch.width)
                            a.trailing().frame(width: a.peekExtraWidth)
                        }
                        .frame(height: model.notch.height)
                        if a.peekExtraHeight > 0 { a.below().frame(height: a.peekExtraHeight) }     // peek dọc: đảo dãn xuống dưới notch
                    }
                    .id("peek.\(a.id)")
                    .transition(.bubblePeek(afterCollapse: !model.growing))
                }
            case .expanded:
                let a = model.expandedActivity ?? model.home
                ZStack(alignment: .top) {
                    if model.expandedPageIndex != nil {
                        // Các trang cố định trượt ngang như băng chuyền; vuốt hoặc bấm tab đều dùng chung.
                        PageCarousel(model: model)
                            .padding(.top, model.notch.height)
                            .transition(.bubbleExpanded)
                    } else {
                        a.expanded()
                            .padding(.top, model.notch.height)
                            .id("open.\(a.id)")
                            .transition(.bubbleExpanded)
                    }
                    ExpandedHeader(model: model)
                        .transition(.bubbleExpanded)
                }
            }
        }
        .animation(.default, value: model.phase)
        .animation(.default, value: model.expandedActivity?.id)
        .animation(.default, value: model.center.current?.id)
    }
}

/// Hàng đầu khi mở rộng: tab chuyển trang bên trái notch, nút cài đặt bên phải (nằm hai bên notch vật lý).
private struct ExpandedHeader: View {
    let model: IslandModel

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 0) {
                HStack(spacing: IslandModel.tabSpacing) { ForEach(model.leftTabs, id: \.id) { tab($0) } }
                    .frame(maxWidth: .infinity, alignment: .leading)

                Color.clear.frame(width: model.notch.width)

                HStack(spacing: IslandModel.tabSpacing) {
                    ForEach(model.rightTabs, id: \.id) { tab($0) }
                    Button { model.openSettings?() } label: {
                        Image(systemName: "gearshape.fill").font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7)).frame(width: IslandModel.tabWidth, height: 24)
                            .contentShape(Capsule())     // bấm TRONG cả viên thuốc, không chỉ trúng nét icon
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.clear.interactive(), in: .capsule)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, IslandModel.headerInset)
            .frame(height: model.notch.height + 2)
        }
    }

    private func tab(_ page: any IslandActivity) -> some View {
        let selected = (model.expandedActivity?.id ?? model.home.id) == page.id
        return Button { model.select(pageID: page.id) } label: {
            Image(systemName: page.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(selected ? .white : .white.opacity(0.55))
                .frame(width: IslandModel.tabWidth, height: 24)
                .contentShape(Capsule())     // bấm TRONG cả viên thuốc, không chỉ trúng nét icon (nhãn trong suốt không nhận chuột)
        }
        .buttonStyle(.plain)
        .glassEffect(selected ? .regular.tint(.white.opacity(0.22)).interactive() : .clear.interactive(), in: .capsule)
    }
}

/// Băng chuyền các trang: trang đang chọn ở giữa, hai trang kề bên nằm ngoài khung (bị cắt bởi hình đảo).
private struct PageCarousel: View {
    let model: IslandModel

    var body: some View {
        let sel = model.expandedPageIndex ?? 0
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .top) {
                ForEach(model.pages.indices, id: \.self) { i in
                    let d = i - sel
                    if abs(d) <= 1 {   // chỉ dựng trang đang xem và hai trang kề bên
                        model.pages[i].expanded()
                            .frame(width: w, height: geo.size.height, alignment: .top)
                            .offset(x: CGFloat(d) * w)
                            .opacity(d == 0 ? 1 : 0)
                            .blur(radius: d == 0 ? 0 : 12)
                            .allowsHitTesting(d == 0)
                    }
                }
            }
            .frame(width: w, height: geo.size.height, alignment: .top)
        }
        .animation(Bubble.page, value: sel)
    }
}
