import SwiftUI
import AppKit

/// Trang clipboard: hàng thẻ cuộn ngang, mới nhất ở đầu.
@MainActor
final class ClipboardPage: IslandActivity {
    let id = "page.clipboard"
    let priority = 0
    let symbol = "doc.on.clipboard.fill"
    var expandedSize: CGSize { CGSize(width: 600, height: 150) }

    let store: ClipboardStore
    let monitor: ClipboardMonitor
    private let edges = ScrollEdges()

    func canSwipe(toward direction: Int) -> Bool {
        let overflow = ScrollEdges.overflows(count: store.items.count, itemWidth: 138, spacing: 10, padding: 16, viewport: expandedSize.width)
        return edges.canSwipe(toward: direction, overflowing: overflow)
    }

    init(store: ClipboardStore, monitor: ClipboardMonitor) {
        self.store = store; self.monitor = monitor
    }

    func expanded() -> AnyView { AnyView(ClipboardPageView(store: store, monitor: monitor, edges: edges)) }
}

private struct ClipboardPageView: View {
    let store: ClipboardStore
    let monitor: ClipboardMonitor
    let edges: ScrollEdges

    var body: some View {
        Group {
            if store.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard").font(.system(size: 24))
                    Text("Chưa có gì được sao chép").font(.system(size: 13, weight: .medium))
                    Text("Copy thứ gì đó, nó sẽ hiện ở đây").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal) {
                    GlassEffectContainer(spacing: 10) {
                        // Lazy: chỉ dựng các thẻ đang/sắp hiện (tối đa ~5 trên 100 mục), không giải mã ảnh của thẻ ngoài khung.
                        LazyHStack(spacing: 10) {
                            ForEach(store.items) { item in
                                ClipCard(item: item, store: store, monitor: monitor)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .scrollIndicators(.hidden)
                .trackHorizontalEdges(edges)
            }
        }
        .padding(.bottom, 12)
    }
}

// MARK: - Thẻ

private struct ClipCard: View {
    let item: ClipItem
    let store: ClipboardStore
    let monitor: ClipboardMonitor
    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 6) {
                header
                preview
                Spacer(minLength: 0)
                Text(item.createdAt.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
            }
            .padding(11)

            if hovering {
                HStack(spacing: 4) {
                    miniButton(item.pinned ? "pin.slash.fill" : "pin.fill") { store.togglePin(item.id) }
                    miniButton("trash.fill") { store.delete(item.id) }
                }
                .frame(maxWidth: .infinity, alignment: .topTrailing)
                .padding(6)
                .transition(.opacity)
            }
            if copied {
                Label("Đã chép", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .transition(.opacity)
            }
        }
        .frame(width: 138, height: 118)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))      // chốt cuối: không thứ gì (ảnh, chữ dài) tràn ra ngoài thẻ
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.easeOut(duration: 0.15), value: copied)
        .onTapGesture {
            monitor.copy(item)
            copied = true
            Task { try? await Task.sleep(for: .seconds(0.9)); copied = false }
        }
        .contextMenu {
            Button("Ghim / bỏ ghim") { store.togglePin(item.id) }
            Button("Xóa", role: .destructive) { store.delete(item.id) }
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
            Text(item.sourceApp ?? label).font(.system(size: 10, weight: .medium)).lineLimit(1)
                .foregroundStyle(.white.opacity(0.6))
            if item.pinned { Image(systemName: "pin.fill").font(.system(size: 8)).foregroundStyle(.orange) }
        }
        .frame(maxWidth: hovering ? 70 : .infinity, alignment: .leading)
    }

    @ViewBuilder private var preview: some View {
        switch item.kind {
        case .color:
            HStack(spacing: 8) {
                Circle().fill(Color(hex: item.detail ?? "#000000")).frame(width: 34, height: 34)
                    .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                Text(item.detail ?? "").font(.system(size: 12, weight: .semibold, design: .monospaced))
            }
        case .link:
            VStack(alignment: .leading, spacing: 2) {
                Text(item.detail ?? "").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(item.text ?? "").font(.system(size: 10)).foregroundStyle(.white.opacity(0.55)).lineLimit(3)
            }
        case .otp:
            Text(item.detail ?? "").font(.system(size: 22, weight: .semibold, design: .monospaced)).minimumScaleFactor(0.6)
        case .image:
            if let url = store.imageURL(for: item) {
                // Giải mã đúng cỡ khung xem trước (thẻ 138pt - lề 2x11 = 116 x 62pt), ngoài main thread.
                FileThumbnail(url: url, fill: CGSize(width: 116, height: 62)) { EmptyView() }
                    .frame(width: 116, height: 62).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))   // khung cố định: ảnh quá cỡ chỉ bị cắt, không làm thẻ nở ra
            }
        case .file:
            Text(item.summary).font(.system(size: 11)).lineLimit(3)
        default:
            Text(item.text ?? "").font(.system(size: 11)).lineLimit(4).multilineTextAlignment(.leading)
        }
    }

    private func miniButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).frame(width: 20, height: 20).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
    }

    private var icon: String {
        switch item.kind {
        case .text: "text.alignleft"; case .link: "link"; case .color: "paintpalette.fill"; case .otp: "lock.shield.fill"
        case .email: "envelope.fill"; case .image: "photo.fill"; case .file: "doc.fill"
        }
    }
    private var label: String {
        switch item.kind {
        case .text: "Văn bản"; case .link: "Liên kết"; case .color: "Màu"; case .otp: "Mã OTP"
        case .email: "Email"; case .image: "Ảnh"; case .file: "Tệp"
        }
    }
    private var tint: Color {
        switch item.kind {
        case .link: .blue; case .color: .pink; case .otp: .green; case .image: .purple; case .email: .orange; case .file: .yellow
        case .text: .white
        }
    }
}

extension Color {
    /// "#RRGGBB" -> Color (đen nếu sai định dạng).
    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255, opacity: 1)
    }
}
