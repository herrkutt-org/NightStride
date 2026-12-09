import NightStrideKit
import SwiftUI

struct SyncCardView: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Last upload").eyebrow()

            VStack(spacing: 0) {
                row("When", whenText)
                Theme.border.frame(height: 1)
                row("Sent", sentText)
                Theme.border.frame(height: 1)
                row("Next", nextText)
            }

            if let error = model.status.lastError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .accessibilityHidden(true)
                    Text(error)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(ThemeFont.cabin(14))
                .foregroundStyle(Theme.destructive)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.destructive.opacity(0.15), in: RoundedRectangle(cornerRadius: Theme.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius)
                    .strokeBorder(Theme.destructive.opacity(0.3), lineWidth: 1))
            }

            Button {
                Task { await model.syncNow() }
            } label: {
                HStack(spacing: 8) {
                    if model.isSyncing { ProgressView() }
                    Text(model.isSyncing ? "Uploading" : "Upload now")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.isSyncing)
        }
        .card()
    }

    private var whenText: String {
        model.status.lastSuccess?.formatted(date: .abbreviated, time: .shortened) ?? "Never"
    }

    private var sentText: String {
        guard model.status.lastSuccess != nil else { return "Nothing yet" }
        return "\(model.status.sentSteps.formatted()) steps · \(model.status.sentHeartRates.formatted()) heart rate"
    }

    private var nextText: String {
        let now = Date()
        let next = SchedulePolicy.nextRun(lastSuccess: model.status.lastSuccess,
                                          interval: model.interval, now: now)
        return next <= now ? "Due now" : next.formatted(date: .abbreviated, time: .shortened)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(ThemeFont.cabin(14))
                .foregroundStyle(Theme.mutedForeground)
            Spacer(minLength: 8)
            Text(value)
                .font(ThemeFont.cabin(14, .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.foreground)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}
