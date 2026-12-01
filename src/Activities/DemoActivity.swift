import SwiftUI

/// Activity mẫu để thử vỏ đảo (menu bar → "Thử peek demo"). Sẽ bị thay bằng nhạc/timer/thông báo thật.
@MainActor
final class DemoActivity: IslandActivity {
    let id: String
    let priority: Int
    let symbol: String
    let title: String
    let detail: String
    var expandedSize: CGSize { CGSize(width: 400, height: 100) }

    init(id: String = "demo", priority: Int = 10, symbol: String = "sparkles", title: String, detail: String) {
        self.id = id; self.priority = priority; self.symbol = symbol; self.title = title; self.detail = detail
    }

    func leading() -> AnyView {
        AnyView(Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.yellow))
    }

    func trailing() -> AnyView {
        AnyView(Circle().fill(.green).frame(width: 7, height: 7))
    }

    func expanded() -> AnyView {
        AnyView(
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(.yellow)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Text(detail).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 26).padding(.bottom, 14)
            .foregroundStyle(.white)
        )
    }
}
