import Foundation

/// Chạy `mediaremote-adapter` (perl của Apple có quyền đọc MediaRemote) và đẩy các thay đổi Now Playing về main actor.
/// Framework bị khóa với app thường từ macOS 15.4 nên không gọi trực tiếp được; xem ARCHITECTURE.md mục 10.
final class MediaRemoteAdapter: @unchecked Sendable {
    struct Snapshot: Sendable {
        var info: NowPlayingInfo?
        /// Dữ liệu ảnh bìa đã giải mã; nil nếu bài không có ảnh.
        var artwork: Data?
        var artworkChanged: Bool
    }

    private let scriptURL: URL
    private let frameworkURL: URL
    private let queue = DispatchQueue(label: "windify.mediaremote", qos: .utility)
    private var process: Process?
    private var stopped = true
    private var stream = NowPlayingStream()
    private var buffer = Data()
    private var quickFailures = 0
    private var onSnapshot: (@Sendable (Snapshot) -> Void)?

    /// pid của perl `stream` đang chạy. App bị kill (SIGTERM/SIGINT) thì `exit()` không dừng tiến trình con: nó mồ côi và sống tiếp (~24MB RAM).
    private static let pidLock = NSLock()
    nonisolated(unsafe) private static var streamPID: pid_t = 0
    private static func setStreamPID(_ pid: pid_t) { pidLock.lock(); streamPID = pid; pidLock.unlock() }
    static func terminateStream() {
        pidLock.lock(); let pid = streamPID; streamPID = 0; pidLock.unlock()
        if pid > 0 { kill(pid, SIGTERM) }
    }

    /// Tìm adapter trong bundle (Resources + Frameworks). WINDIFY_ADAPTER_DIR trỏ tới `ThirdParty/mediaremote-adapter` khi chạy thử.
    static func locate() -> MediaRemoteAdapter? {
        let fm = FileManager.default
        var candidates: [(URL, URL)] = []
        if let dir = ProcessInfo.processInfo.environment["WINDIFY_ADAPTER_DIR"] {
            let d = URL(fileURLWithPath: dir)
            candidates.append((d.appendingPathComponent("bin/mediaremote-adapter.pl"), d.appendingPathComponent("build/MediaRemoteAdapter.framework")))
        }
        if let res = Bundle.main.resourceURL, let fw = Bundle.main.privateFrameworksURL {
            candidates.append((res.appendingPathComponent("mediaremote-adapter.pl"), fw.appendingPathComponent("MediaRemoteAdapter.framework")))
        }
        for (s, f) in candidates where fm.fileExists(atPath: s.path) && fm.fileExists(atPath: f.path) {
            return MediaRemoteAdapter(script: s, framework: f)
        }
        return nil
    }

    init(script: URL, framework: URL) { scriptURL = script; frameworkURL = framework }

    func start(_ onSnapshot: @escaping @Sendable (Snapshot) -> Void) {
        queue.async {
            guard self.stopped else { return }
            self.stopped = false
            self.onSnapshot = onSnapshot
            self.killStaleStreams()
            self.launch()
        }
    }

    func stop() {
        queue.sync {
            stopped = true
            process?.terminationHandler = nil
            process?.terminate()
            process = nil
            Self.setStreamPID(0)
        }
    }

    // MARK: Lệnh điều khiển (mỗi lệnh một tiến trình perl ngắn)
    func send(_ command: NowPlayingCommand) {
        guard command != .seek else { return }
        runOnce(["send", String(command.rawValue)])
    }
    func seek(to seconds: Double) { runOnce(["seek", String(Int(max(0, seconds) * 1_000_000))]) }

    private func runOnce(_ args: [String]) {
        queue.async {
            let p = self.makeProcess(args)
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { Debug.log("adapter: không chạy được lệnh \(args): \(error)") }
        }
    }

    // MARK: Luồng stream
    /// Khi app bị dừng đột ngột (⌘. trong Xcode, kill), tiến trình perl con mồ côi vẫn sống tới lần cập nhật nhạc kế tiếp.
    /// Dọn các tiến trình `stream` cùng đường dẫn script + framework này trước khi chạy mới.
    private func killStaleStreams() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        p.arguments = ["-f", "\(scriptURL.path) \(frameworkURL.path) stream"]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run(); p.waitUntilExit()
    }

    private func makeProcess(_ args: [String]) -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [scriptURL.path, frameworkURL.path] + args
        return p
    }

    private func launch() {
        guard !stopped else { return }
        let p = makeProcess(["stream", "--debounce=60"])
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        stream = NowPlayingStream()
        buffer = Data()
        let started = Date()
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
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
                self.quickFailures = Date().timeIntervalSince(started) < 5 ? self.quickFailures + 1 : 0
                Debug.log("adapter: tiến trình thoát (status \(proc.terminationStatus)), lần lỗi nhanh \(self.quickFailures)")
                if self.quickFailures >= 5 { Debug.log("adapter: bỏ cuộc sau 5 lần lỗi liên tiếp"); return }
                self.queue.asyncAfter(deadline: .now() + 2) { self.launch() }
            }
        }
        do {
            try p.run()
            process = p
            Self.setStreamPID(p.processIdentifier)
            Debug.log("adapter: đã chạy stream (pid \(p.processIdentifier))")
        } catch {
            Debug.log("adapter: không chạy được: \(error)")
        }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard !line.isEmpty, let u = stream.apply(line: line) else { continue }
            var art: Data?
            if u.artworkChanged, let b64 = u.artworkBase64 { art = Data(base64Encoded: b64) }
            onSnapshot?(Snapshot(info: u.info, artwork: art, artworkChanged: u.artworkChanged))
        }
        // Dòng có ảnh bìa dài cả trăm KB: đọc hết thì trả lại vùng nhớ (removeSubrange giữ nguyên dung lượng đã cấp).
        if buffer.isEmpty { buffer = Data() }
    }
}
