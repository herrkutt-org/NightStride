import SwiftUI

/// Teal rounded-square icon, the NIGHTSTRIDE wordmark and, when given, a connection badge.
struct HeaderView: View {
    /// nil hides the badge.
    let connected: Bool?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Theme.brand, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
                .accessibilityHidden(true)
            Text("NightStride")
                .font(ThemeFont.eyebrow())
                .textCase(.uppercase)
                .tracking(0.14 * 12)
                .foregroundStyle(Theme.foreground)
            Spacer(minLength: 8)
            if let connected {
                if connected {
                    StatusBadge(title: "Connected", systemImage: "checkmark.circle", tone: Theme.success)
                } else {
                    StatusBadge(title: "Reconnect", systemImage: "exclamationmark.triangle", tone: Theme.warning)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
