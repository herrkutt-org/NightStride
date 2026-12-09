import NightStrideKit
import SwiftUI

struct SettingsCardView: View {
    @Bindable var model: AppModel
    @State private var confirmingSignOut = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Settings").eyebrow()

            VStack(alignment: .leading, spacing: 6) {
                Text("Server")
                    .font(ThemeFont.cabin(12))
                    .foregroundStyle(Theme.mutedForeground)
                FieldBox {
                    Text(model.server?.baseURL.absoluteString ?? "Not set")
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Upload every")
                    .font(ThemeFont.cabin(12))
                    .foregroundStyle(Theme.mutedForeground)
                Picker("Upload every", selection: $model.interval) {
                    ForEach(UploadInterval.allCases, id: \.self) { interval in
                        Text(interval.label).tag(interval)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Button("Sign out") { confirmingSignOut = true }
                .buttonStyle(OutlineButtonStyle(tone: Theme.destructive))
        }
        .card()
        .confirmationDialog("Sign out of Nocturne?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) {
                Task { await model.signOut() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("NightStride stops uploading until you connect again.")
        }
    }
}
