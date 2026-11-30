// Spike 3a: gọi MediaRemote trực tiếp (dự kiến bị chặn từ macOS 15.4).
import Foundation

let path = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
guard let h = dlopen(path, RTLD_NOW) else { print("S3: dlopen thất bại"); exit(1) }
guard let sym = dlsym(h, "MRMediaRemoteGetNowPlayingInfo") else { print("S3: không có symbol"); exit(1) }
typealias Fn = @convention(c) (DispatchQueue, @escaping ([String: Any]?) -> Void) -> Void
let fn = unsafeBitCast(sym, to: Fn.self)

let sem = DispatchSemaphore(value: 0)
fn(DispatchQueue.main) { info in
    if let info, !info.isEmpty {
        print("S3: TRỰC TIẾP CHẠY ĐƯỢC, \(info.count) khóa")
        for (k, v) in info where !(v is Data) { print("  \(k) = \(v)") }
    } else {
        print("S3: TRỰC TIẾP BỊ CHẶN hoặc không có gì đang phát (info rỗng/nil)")
    }
    sem.signal()
}
DispatchQueue.global().asyncAfter(deadline: .now() + 5) { print("S3: timeout 5s, callback không bao giờ gọi"); exit(2) }
_ = sem.wait(timeout: .now() + 6)
