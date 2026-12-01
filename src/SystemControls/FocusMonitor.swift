import Foundation

/// Theo dõi chế độ Focus đang bật bằng log hệ thống của donotdisturbd (không cần Full Disk Access):
/// mỗi lần đổi, daemon ghi "Delivering active mode update: ... activeModeIdentifier=<id hoặc (null)>".
/// Đã kiểm chứng bằng F6 thật và F6 giả (xem ARCHITECTURE.md mục 19).
final class FocusMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "windify.focus", qos: .utility)
    private var process: Process?
    private var buffer = Data()
    private var last: String??            // chưa biết / nil = tắt / id
    private var stopped = true
    private var onChange: (@Sendable (String?) -> Void)?
    private var failures = 0

    private static let childLock = NSLock()
    nonisolated(unsafe) private static var children: [Process] = []
    /// Dọn các `log stream` MỒ CÔI (cha là launchd, pid 1) do lần chạy trước bị kill để lại: tìm thấy ~40 tiến trình như vậy tích tụ sau nhiều lần chạy thử.
    static func killOrphans() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        p.arguments = ["-P", "1", "-f", "log stream .*com.apple.donotdisturb"]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run(); p.waitUntilExit()
    }
    /// Gọi khi app bị kill (SIGTERM/SIGINT): `exit()` không dừng tiến trình con nên phải tự dừng.
    static func terminateChildren() {
        childLock.lock(); defer { childLock.unlock() }
        for c in children where c.isRunning { c.terminate() }
        children = []
    }

    static let predicate = "subsystem == \"com.apple.donotdisturb\" AND eventMessage CONTAINS \"Delivering active mode update\""

    /// Trả `.some(nil)` = dòng báo Focus tắt, `.some(id)` = đang bật `id`, `nil` = không phải dòng liên quan.
    static func parse(line: String) -> String?? {
        guard line.contains("Delivering active mode update"), let r = line.range(of: "activeModeIdentifier=") else { return nil }
        let rest = line[r.upperBound...]
        let value = rest.prefix { $0 != "," && $0 != " " && $0 != "\n" }
        if value == "(null)" || value.isEmpty { return .some(nil) }
        return .some(String(value))
    }

    func start(onChange: @escaping @Sendable (String?) -> Void) {
        queue.async {
            guard self.stopped else { return }
            self.stopped = false
            self.onChange = onChange
            Self.killOrphans()
            self.syncInitialState()
            self.launchStream()
        }
    }

    func stop() {
        queue.sync { stopped = true; process?.terminationHandler = nil; process?.terminate(); process = nil }
        Self.terminateChildren()
    }

    private func emit(_ id: String?) {
        if let last, last == id { return }       // daemon báo lặp cho từng client (nhiều pid)
        last = .some(id)
        onChange?(id)
    }

    /// Trạng thái hiện tại: dòng "Delivering..." gần nhất trong 1 ngày qua (nếu không có dòng nào thì giữ giá trị đã nhớ).
    private func syncInitialState() {
        let p = Process(); let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        p.arguments = ["show", "--last", "1d", "--style", "compact", "--predicate", Self.predicate]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        var latest: String??
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            if let v = Self.parse(line: String(line)) { latest = v }
        }
        if let latest { emit(latest) } else { onChange?(nil); last = .some(nil); _ = 0 }
    }

    private func launchStream() {
        guard !stopped else { return }
        let p = Process(); let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        p.arguments = ["stream", "--style", "compact", "--predicate", Self.predicate]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        buffer = Data()
        let started = Date()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard let self else { return }
            if d.isEmpty { h.readabilityHandler = nil; return }
            self.queue.async { self.consume(d) }
        }
        p.terminationHandler = { [weak self] proc in
            guard let self else { return }
            self.queue.async {
                guard !self.stopped, self.process === proc else { return }
                self.process = nil
                self.failures = Date().timeIntervalSince(started) < 5 ? self.failures + 1 : 0
                if self.failures >= 5 { Debug.log("focus: bỏ cuộc sau 5 lần log stream thoát nhanh"); return }
                self.queue.asyncAfter(deadline: .now() + 2) { self.launchStream() }
            }
        }
        do { try p.run(); process = p; Self.childLock.lock(); Self.children.append(p); Self.childLock.unlock(); Debug.log("focus: đang nghe log donotdisturbd") }
        catch { Debug.log("focus: không chạy được log stream: \(error)") }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = String(decoding: buffer.subdata(in: buffer.startIndex..<nl), as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...nl)
            if let v = Self.parse(line: line) { emit(v) }
        }
    }
}
