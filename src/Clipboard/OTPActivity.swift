import SwiftUI

/// Hiện khi vừa copy một mã OTP: peek có mã, hover mở ra xem to.
@MainActor
final class OTPActivity: IslandActivity {
    let id = "clipboard.otp"
    let priority = 60
    let code: String
    let symbol = "lock.shield.fill"
    var peekExtraWidth: CGFloat { 18 + CGFloat(code.count) * 9 }
    var expandedSize: CGSize { CGSize(width: 340, height: 96) }

    init(code: String) { self.code = code }

    func leading() -> AnyView {
        AnyView(Image(systemName: "lock.shield.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.green))
    }

    func trailing() -> AnyView {
        AnyView(Text(code).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(.white))
    }

    func expanded() -> AnyView {
        AnyView(
            VStack(spacing: 4) {
                Text(code)
                    .font(.system(size: 34, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                Label("Mã OTP đã được sao chép", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12)).foregroundStyle(.green)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 12)
        )
    }
}
