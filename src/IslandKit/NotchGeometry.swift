import AppKit

/// Hình học của notch trên một màn hình, tính bằng điểm (pt), tọa độ màn hình macOS (gốc dưới-trái).
struct NotchGeometry: Equatable {
    /// Khung đầy đủ của màn hình chứa notch.
    var screenFrame: CGRect
    /// Kích thước notch vật lý.
    var notchSize: CGSize

    /// Kích thước notch mặc định khi chưa có màn hình thật (MacBook Pro 14"/16").
    static let fallbackNotch = CGSize(width: 185, height: 32)

    /// Trả về nil nếu màn hình không có notch.
    @MainActor
    static func detect(on screen: NSScreen) -> NotchGeometry? {
        let height = screen.safeAreaInsets.top
        guard height > 0,
              let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea else { return nil }
        let width = right.minX - left.maxX
        guard width > 0 else { return nil }
        return NotchGeometry(screenFrame: screen.frame, notchSize: CGSize(width: width, height: height))
    }

    /// Màn hình built-in có notch (nếu có).
    @MainActor
    static func notchScreen() -> NSScreen? {
        NSScreen.screens.first { detect(on: $0) != nil }
    }

    /// Khung của một hình chữ nhật `size` dán vào mép trên, căn giữa theo chiều ngang.
    func topCenteredFrame(size: CGSize) -> CGRect {
        CGRect(x: screenFrame.midX - size.width / 2,
               y: screenFrame.maxY - size.height,
               width: size.width,
               height: size.height)
    }
}
