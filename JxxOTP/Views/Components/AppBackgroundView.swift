import SwiftUI
import UIKit

/// 极简玻璃风背景：系统分组背景 + 低饱和蓝 / 青光斑。
/// 开启“降低透明度”时退化为纯色不透明背景。
struct AppBackgroundView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)
            if !reduceTransparency {
                glowLayer
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 两个大尺寸、低透明度的模糊光斑，浅色 / 深色分别调整浓度。
    private var glowLayer: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height

            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(colorScheme == .dark ? 0.22 : 0.15))
                    .frame(width: width * 0.95, height: width * 0.95)
                    .blur(radius: 90)
                    .offset(x: -width * 0.32, y: -height * 0.24)

                Circle()
                    .fill(Color(red: 0.16, green: 0.70, blue: 0.72).opacity(colorScheme == .dark ? 0.16 : 0.10))
                    .frame(width: width * 0.85, height: width * 0.85)
                    .blur(radius: 100)
                    .offset(x: width * 0.36, y: height * 0.30)
            }
            .frame(width: width, height: height)
        }
    }
}
