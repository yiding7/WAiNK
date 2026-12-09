import SwiftUI

struct VehicleResultCard: View {
    let result: ScanResult
    @ScaledMetric(relativeTo: .caption) private var labelWidth: CGFloat = 52
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(localized(result.source), systemImage: result.identified ? "checkmark.viewfinder" : "viewfinder")
                .font(.caption2.weight(.semibold)).foregroundStyle(ScannerTheme.rose)
            Text(result.displayTitle)
                .font(.system(.title3, design: .rounded).weight(.heavy)).fixedSize(horizontal: false, vertical: true)
            if !result.displayDetail.isEmpty {
                Text(result.displayDetail).font(.caption).foregroundStyle(ScannerTheme.mist)
            }
            if let color = result.color { Text("车色估计 · \(localized(color))").font(.caption).foregroundStyle(ScannerTheme.mist) }
            if let scores = result.performance {
                Divider().overlay(.white.opacity(0.25))
                HStack(alignment: .firstTextBaseline) {
                    Text("游戏性能").font(.caption.weight(.bold))
                    Spacer()
                    Text("综合 \(scores.overall)/100").font(.caption.monospacedDigit().weight(.bold))
                }
                meter("速度", scores.speed)
                meter("加速", scores.acceleration)
                meter("公路操控", scores.road)
                meter("越野操控", scores.offRoad)
                meter("车体强度", scores.strength)
                Text("\(localized(scores.basis.label)) · 各项满分 10")
                    .font(.caption2).foregroundStyle(ScannerTheme.mist).padding(.top, 2)
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 11)
        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 252, alignment: .leading)
        .foregroundStyle(.white)
        .background(
            LinearGradient(colors: [ScannerTheme.plum.opacity(0.97), ScannerTheme.midnight.opacity(0.96)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 15)
        )
        .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.27)) }
        .accessibilityElement(children: .combine)
    }

    private func meter(_ label: String, _ tenths: Int) -> some View {
        let text = (Double(tenths) / 10).formatted(.number.precision(.fractionLength(1)))
        return HStack(spacing: 8) {
            Text(localized(label)).font(.caption).frame(minWidth: labelWidth, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.14))
                    Capsule().fill(ScannerTheme.signal).frame(width: g.size.width * CGFloat(tenths) / 100)
                }
            }.frame(height: 5).accessibilityHidden(true)
            Text(text).font(.system(.caption, design: .monospaced).weight(.bold))
                .foregroundStyle(ScannerTheme.rose)
        }
    }
}
