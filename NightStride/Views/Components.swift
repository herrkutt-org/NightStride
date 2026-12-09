import Charts
import NightStrideKit
import SwiftUI

// MARK: Card

extension View {
    /// Flat navy card: 14 pt radius, 1 pt hairline border, no shadow.
    func card(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.border, lineWidth: 1))
    }

    /// Small uppercase tracked label (Montserrat 700, 0.14 em).
    func eyebrow() -> some View {
        self
            .font(ThemeFont.eyebrow())
            .textCase(.uppercase)
            .tracking(0.14 * 12)
            .foregroundStyle(Theme.mutedForeground)
    }
}

// MARK: Buttons

/// Full-width light primary button, 44 pt tall.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(ThemeFont.cabin(16, .semibold))
            .foregroundStyle(Theme.primaryForeground)
            .frame(maxWidth: .infinity, minHeight: Theme.controlHeight)
            .background(Theme.primary, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.5)
    }
}

/// Outline button; `tone` is the border and label colour.
struct OutlineButtonStyle: ButtonStyle {
    var tone: Color = Theme.foreground
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(ThemeFont.cabin(16, .semibold))
            .foregroundStyle(tone)
            .frame(maxWidth: .infinity, minHeight: Theme.controlHeight)
            .background(configuration.isPressed ? tone.opacity(0.12) : Color.clear,
                        in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(tone.opacity(0.5), lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.5)
    }
}

// MARK: Badge

/// Icon plus label on a 15% tint of the tone, so meaning never rests on colour alone.
struct StatusBadge: View {
    let title: String
    let systemImage: String
    let tone: Color

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(ThemeFont.cabin(13, .semibold))
            .foregroundStyle(tone)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(tone.opacity(0.15), in: RoundedRectangle(cornerRadius: Theme.badgeRadius))
    }
}

// MARK: Text field

struct FieldBox<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .font(ThemeFont.cabin(16))
            .foregroundStyle(Theme.foreground)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: Theme.controlHeight, alignment: .leading)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.border, lineWidth: 1))
    }
}

// MARK: Sparklines

/// Sums 5-minute buckets into hourly buckets so a 24 h bar chart stays legible at 28 pt.
func hourlyTotals(_ buckets: [Bucket]) -> [Bucket] {
    let calendar = Calendar.current
    var totals: [Date: Double] = [:]
    for bucket in buckets {
        let hour = calendar.dateInterval(of: .hour, for: bucket.start)?.start ?? bucket.start
        totals[hour, default: 0] += bucket.value
    }
    return totals.map { Bucket(start: $0.key, value: $0.value) }.sorted { $0.start < $1.start }
}

private let sparklineHeight: CGFloat = 28

struct StepsSparkline: View {
    let buckets: [Bucket]

    var body: some View {
        let end = Date()
        Chart(hourlyTotals(buckets), id: \.start) { bucket in
            BarMark(x: .value("Hour", bucket.start, unit: .hour),
                    y: .value("Steps", bucket.value))
                .foregroundStyle(Theme.steps)
                .cornerRadius(1)
        }
        .chartXScale(domain: end.addingTimeInterval(-86_400)...end)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: sparklineHeight)
        .accessibilityHidden(true)
    }
}

struct HeartRateSparkline: View {
    let buckets: [Bucket]

    var body: some View {
        let end = Date()
        Chart(buckets, id: \.start) { bucket in
            LineMark(x: .value("Time", bucket.start),
                     y: .value("Heart rate", bucket.value))
                .foregroundStyle(Theme.heartRate)
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.monotone)
        }
        .chartXScale(domain: end.addingTimeInterval(-86_400)...end)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: sparklineHeight)
        .accessibilityHidden(true)
    }
}

// MARK: Pulse

/// Text that fades in and out; stays still when Reduce Motion is on.
struct PulsingText: View {
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        Text(text)
            .font(ThemeFont.cabin(14))
            .foregroundStyle(Theme.mutedForeground)
            .opacity(dim ? 0.45 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}
