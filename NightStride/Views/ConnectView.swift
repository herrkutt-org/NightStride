import NightStrideKit
import SwiftUI

struct ConnectView: View {
    @Bindable var model: AppModel
    @State private var serverInput = ""
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch model.connectState {
            case .waiting(let userCode, let url, _):
                waitingCard(userCode: userCode, url: url)
            case .idle, .failed:
                formCard
            }
        }
        .onAppear {
            if serverInput.isEmpty, let saved = model.server {
                serverInput = saved.baseURL.absoluteString
            }
        }
        .onChange(of: model.connectState) { _, state in
            if case .waiting(_, let url, _) = state { openURL(url) }
        }
    }

    private var formCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Connect to Nocturne")
                .font(ThemeFont.cabin(20, .semibold))
                .foregroundStyle(Theme.foreground)
            Text("Enter your Nocturne address, then approve NightStride in your browser.")
                .font(ThemeFont.cabin(14))
                .foregroundStyle(Theme.mutedForeground)

            VStack(alignment: .leading, spacing: 6) {
                Text("Server")
                    .font(ThemeFont.cabin(12))
                    .foregroundStyle(Theme.mutedForeground)
                FieldBox {
                    TextField("nocturne.example.com", text: $serverInput)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { connect() }
                }
                if case .failed(let message) = model.connectState {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(ThemeFont.cabin(13))
                        .foregroundStyle(Theme.destructive)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button { connect() } label: {
                HStack(spacing: 8) {
                    if model.isConnecting { ProgressView() }
                    Text(model.isConnecting ? "Connecting" : "Connect")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.isConnecting || serverInput.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .card()
    }

    private func waitingCard(userCode: String, url: URL) -> some View {
        VStack(alignment: .center, spacing: 16) {
            Text("Your code").eyebrow()
            Text(userCode)
                .font(ThemeFont.cabin(34, .semibold))
                .textCase(.uppercase)
                .tracking(4)
                .monospacedDigit()
                .foregroundStyle(Theme.foreground)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 72)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: Theme.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.border, lineWidth: 1))
                .accessibilityLabel("Your code")
                .accessibilityValue(userCode.map { String($0) }.joined(separator: " "))
            Text("Check this code matches the one Nocturne shows, then approve NightStride.")
                .font(ThemeFont.cabin(14))
                .foregroundStyle(Theme.mutedForeground)
                .multilineTextAlignment(.center)
            Button("Open Nocturne") { openURL(url) }
                .buttonStyle(PrimaryButtonStyle())
            PulsingText(text: "Waiting for approval…")
            Button("Cancel") { model.cancelConnect() }
                .buttonStyle(OutlineButtonStyle())
        }
        .card()
    }

    private func connect() {
        guard !model.isConnecting else { return }
        Task { await model.connect(serverInput: serverInput) }
    }
}
