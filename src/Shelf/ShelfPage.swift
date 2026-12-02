import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Trang shelf: kéo file vào để cất tạm, kéo ra ở đâu cũng được (file gốc không bị sao chép).
@MainActor
final class ShelfPage: IslandActivity {
    let id = "page.shelf"
    let priority = 0
    let symbol = "tray.fill"
    var expandedSize: CGSize { CGSize(width: 600, height: 150) }

    let store: ShelfStore
    /// Gọi khi người dùng bắt đầu kéo một thẻ ra ngoài (để đảo không thu lại giữa chừng).
    var onDragOut: (() -> Void)?
    private let edges = ScrollEdges()
    private static let itemWidth: CGFloat = 112

    init(store: ShelfStore) { self.store = store }

    func expanded() -> AnyView { AnyView(ShelfPageView(store: store, edges: edges, onDragOut: { [weak self] in self?.onDragOut?() })) }

    func canSwipe(toward direction: Int) -> Bool {
        let overflow = ScrollEdges.overflows(count: store.entries.count, itemWidth: Self.itemWidth, spacing: 10, padding: 16, viewport: expandedSize.width)
        return edges.canSwipe(toward: direction, overflowing: overflow)
    }
}

private struct ShelfPageView: View {
    let store: ShelfStore
    let edges: ScrollEdges
    let onDragOut: () -> Void
    @State private var targeted = false

    var body: some View {
        ZStack {
            if store.entries.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 26))
                    Text("Kéo file vào đây").font(.system(size: 13, weight: .medium))
                    Text("File vẫn nằm ở chỗ cũ, kéo ra ở đâu cũng được").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal) {
                    GlassEffectContainer(spacing: 10) {
                        LazyHStack(spacing: 10) {   // chỉ dựng các thẻ đang/sắp hiện
                            ForEach(store.entries) { ShelfCard(entry: $0, store: store, onDragOut: onDragOut) }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .scrollIndicators(.hidden)
                .trackHorizontalEdges(edges)
            }
            if targeted {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(.white.opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(Label("Thả để thêm vào shelf", systemImage: "plus.circle.fill").font(.system(size: 14, weight: .semibold)))
                    .padding(.horizontal, 14)
                    .transition(.opacity)
            }
        }
        .padding(.bottom, 12)
        .animation(.easeOut(duration: 0.15), value: targeted)
        .onAppear { store.refresh(); Debug.log("trang shelf hiện ra") }
        .onChange(of: targeted) { _, now in Debug.log("vùng thả shelf: \(now ? "file đang ở trên" : "file rời đi")") }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            Debug.log("onDrop nhận \(providers.count) mục")
            let wanted = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
            guard !wanted.isEmpty else { return false }
            Task { @MainActor in
                var urls: [URL] = []
                for p in wanted {
                    if let url = await Self.loadFileURL(from: p) { urls.append(url) }
                }
                let n = store.add(urls)
                Debug.log("thả \(urls.count) file vào shelf, thêm mới \(n)")
            }
            return true
        }
    }

    private static func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data { cont.resume(returning: URL(dataRepresentation: data, relativeTo: nil)) }
                else if let url = item as? URL { cont.resume(returning: url) }
                else { cont.resume(returning: nil) }
            }
        }
    }
}

private struct ShelfCard: View {
    let entry: ShelfEntry
    let store: ShelfStore
    let onDragOut: () -> Void
    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 6) {
                thumbnail.frame(width: 52, height: 52)
                Text(entry.name).font(.system(size: 11, weight: .medium)).lineLimit(2).multilineTextAlignment(.center)
                Text(entry.exists ? detail : "Không tìm thấy")
                    .font(.system(size: 9)).foregroundStyle(entry.exists ? .white.opacity(0.5) : .red.opacity(0.9))
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(entry.exists ? 1 : 0.5)

            if hovering {
                Button { store.remove(entry.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 20, height: 20).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .padding(5)
                .transition(.opacity)
            }
        }
        .frame(width: 112, height: 118)
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        // Kéo ra: dùng phiên kéo của AppKit để đưa ĐÚNG file gốc (xem FileDragOut).
        .gesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .global)
                .onChanged { _ in
                    guard entry.exists, !dragging else { return }
                    dragging = true
                    onDragOut()
                    if !FileDragOut.begin(url: entry.url, onEnd: { dragging = false }) { dragging = false }
                }
        )
        .onTapGesture { if entry.exists { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) } }
        .contextMenu {
            Button("Mở") { NSWorkspace.shared.open(entry.url) }.disabled(!entry.exists)
            Button("Hiện trong Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }.disabled(!entry.exists)
            Button("Sao chép đường dẫn") {
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(entry.url.path, forType: .string)
            }
            Divider()
            Button("Gỡ khỏi shelf", role: .destructive) { store.remove(entry.id) }
        }
    }

    @ViewBuilder private var thumbnail: some View {
        if entry.exists, Self.isImage(entry.url) {
            // Ảnh: giải mã đúng cỡ ô 52x52pt ngoài main thread; không đọc được thì về biểu tượng file như trước.
            FileThumbnail(url: entry.url, fill: CGSize(width: 52, height: 52)) { icon }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            icon
        }
    }

    private var icon: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url.path)).resizable().scaledToFit()
    }

    private var detail: String {
        let values = try? entry.url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        if values?.isDirectory == true { return "Thư mục" }
        return (values?.fileSize).map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""
    }

    private static func isImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    }
}
