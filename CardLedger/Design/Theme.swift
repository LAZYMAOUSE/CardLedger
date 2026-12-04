import SwiftUI
import UIKit

/// 全 App 共用的設計 token。畫面上不要直接寫死顏色或尺寸，一律從這裡取。
///
/// 配色原則（淺色／深色各自驗證過對比）：
/// - 主色：信任感的深藍；淺色模式用 #1E40AF（白底 8.7:1），深色模式用 #60A5FA（黑底 8.3:1）
/// - 退款／入帳：綠色；警示：琥珀色
/// - 摘要卡片：深藍漸層，白字在漸層最淺處仍有 6.7:1
enum Theme {

    // MARK: 顏色

    static let brand = Color(light: 0x1E40AF, dark: 0x60A5FA)
    static let positive = Color(light: 0x047857, dark: 0x34D399)
    static let warning = Color(light: 0xB45309, dark: 0xFBBF24)

    static let heroGradient = LinearGradient(
        colors: [Color(light: 0x1E3A8A, dark: 0x1E3A8A), Color(light: 0x1D4ED8, dark: 0x1E40AF)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    // MARK: 尺寸

    enum Radius {
        static let card: CGFloat = 20
        static let icon: CGFloat = 10
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 20
    }

    /// iOS 最小點擊範圍
    static let minTapTarget: CGFloat = 44
}

extension Color {
    /// 依淺色／深色模式自動切換的顏色
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// 分類圖示：彩色圖案配同色淡底（不再用白字壓在亮色上，深淺模式都清楚）
struct CategoryIcon: View {
    let category: SpendingCategory
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 36

    var body: some View {
        Image(systemName: category.symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(category.color)
            .frame(width: size, height: size)
            .background(category.color.opacity(0.14), in: RoundedRectangle(cornerRadius: Theme.Radius.icon, style: .continuous))
            .accessibilityHidden(true)
    }
}
