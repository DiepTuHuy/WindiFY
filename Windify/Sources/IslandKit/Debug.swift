import Foundation

/// In log khi chạy với biến môi trường WINDIFY_DEBUG=1 (scheme Xcode bật sẵn).
enum Debug {
    private static var lastBeat = Date()
    private static var beatTimer: Timer?
    /// Khi bật WINDIFY_DEBUG: mỗi 0.1s kiểm tra, nếu main thread bị đứng quá 0.4s thì ghi log (phát hiện treo).
    @MainActor static func startHeartbeat() {
        guard enabled, beatTimer == nil else { return }
        lastBeat = Date()
        beatTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            let now = Date(), gap = now.timeIntervalSince(lastBeat)
            if gap > 0.4 { log(String(format: "MAIN THREAD ĐỨNG %.2fs", gap)) }
            lastBeat = now
        }
    }

    static let enabled = ProcessInfo.processInfo.environment["WINDIFY_DEBUG"] != nil
    static func log(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        let t = Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)
        let line = String(format: "[Windify %.3f] ", t) + message() + "\n"
        FileHandle.standardOutput.write(Data(line.utf8))
    }
}
