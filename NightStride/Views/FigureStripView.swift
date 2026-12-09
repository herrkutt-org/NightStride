import NightStrideKit
import SwiftUI

/// Two ruled cells: steps today and latest heart rate, each with a 24 h sparkline.
struct FigureStripView: View {
    let model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 0))
                : AnyLayout(HStackLayout(spacing: 0))
            layout {
                cell(label: "Steps today",
                     value: model.figuresLoaded ? model.todaySteps.formatted() : "–",
                     unit: "steps") {
                    StepsSparkline(buckets: model.stepsSparkline)
                }
                if typeSize.isAccessibilitySize {
                    Theme.border.frame(height: 1)
                } else {
                    Theme.border.frame(width: 1)
                }
                cell(label: "Heart rate",
                     value: model.latestHeartRate.map { String($0) } ?? "–",
                     unit: "bpm") {
                    HeartRateSparkline(buckets: model.heartRateSparkline)
                }
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.border, lineWidth: 1))

            if model.figuresLoaded && model.stepsSparkline.isEmpty && model.heartRateSparkline.isEmpty {
                Text("No data yet. Check Settings › Health › Data Access › NightStride.")
                    .font(ThemeFont.cabin(13))
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func cell<Spark: View>(label: String, value: String, unit: String,
                                   @ViewBuilder spark: () -> Spark) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(ThemeFont.cabin(12))
                .foregroundStyle(Theme.mutedForeground)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(ThemeFont.cabin(20, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.foreground)
                Text(unit)
                    .font(ThemeFont.cabin(12))
                    .foregroundStyle(Theme.mutedForeground)
            }
            spark()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
