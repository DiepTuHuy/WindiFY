import Foundation
import Observation

/// Danh sách các activity đang "sống". `current` là cái được ưu tiên hiển thị.
@MainActor @Observable
final class ActivityCenter {
    private(set) var live: [any IslandActivity] = []
    private var order: [String: Int] = [:]
    private var counter = 0

    /// Activity ưu tiên cao nhất; cùng ưu tiên thì lấy cái đến sau.
    var current: (any IslandActivity)? {
        live.max { a, b in
            if a.priority != b.priority { return a.priority < b.priority }
            return (order[a.id] ?? 0) < (order[b.id] ?? 0)
        }
    }

    /// Thêm mới, hoặc thay thế nếu đã có activity cùng id.
    func post(_ activity: any IslandActivity) {
        counter += 1
        order[activity.id] = counter
        if let i = live.firstIndex(where: { $0.id == activity.id }) {
            live[i] = activity
        } else {
            live.append(activity)
        }
    }

    func remove(id: String) {
        live.removeAll { $0.id == id }
        order[id] = nil
    }

    var isEmpty: Bool { live.isEmpty }
}
