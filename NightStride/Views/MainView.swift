import NightStrideKit
import SwiftUI

struct MainView: View {
    let model: AppModel

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if model.isSignedIn {
                    HeaderView(connected: true)
                    FigureStripView(model: model)
                    SyncCardView(model: model)
                    SettingsCardView(model: model)
                } else {
                    // A previous successful upload means this is a reconnect, not a first run.
                    HeaderView(connected: model.status.lastSuccess == nil ? nil : false)
                    ConnectView(model: model)
                }
            }
            .padding(16)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
        .font(ThemeFont.cabin(16))
        .foregroundStyle(Theme.foreground)
        .refreshable { await model.refreshFigures() }
        .task { await model.refreshFigures() }
    }
}

#if DEBUG
@MainActor
private func sampleModel(signedIn: Bool) -> AppModel {
    let now = Date()
    let model = AppModel(previewSignedIn: signedIn,
                         status: SyncStatus(lastAttempt: now.addingTimeInterval(-3_600),
                                            lastSuccess: now.addingTimeInterval(-3_600),
                                            sentSteps: 288, sentHeartRates: 271))
    let start = BucketMath.floor(now.addingTimeInterval(-86_400))
    model.stepsSparkline = (0..<288).map { i in
        Bucket(start: start.addingTimeInterval(Double(i) * 300), value: Double((i * 37) % 60))
    }
    model.heartRateSparkline = (0..<288).map { i in
        Bucket(start: start.addingTimeInterval(Double(i) * 300), value: 65 + Double((i * 13) % 20))
    }
    model.todaySteps = 8_412
    model.latestHeartRate = 72
    model.figuresLoaded = true
    return model
}

#Preview("Connected, dark") {
    MainView(model: sampleModel(signedIn: true)).preferredColorScheme(.dark)
}

#Preview("Connected, light") {
    MainView(model: sampleModel(signedIn: true)).preferredColorScheme(.light)
}

#Preview("Error") {
    let model = sampleModel(signedIn: true)
    model.status.lastError = "Couldn't reach Nocturne. Check your connection."
    return MainView(model: model).preferredColorScheme(.dark)
}

#Preview("Connect") {
    MainView(model: sampleModel(signedIn: false)).preferredColorScheme(.dark)
}

#Preview("Waiting for approval") {
    let model = sampleModel(signedIn: false)
    model.connectState = .waiting(userCode: "WDJB-MJHT",
                                  url: URL(string: "https://nocturne.example.com/device")!,
                                  expiresAt: Date().addingTimeInterval(600))
    return MainView(model: model).preferredColorScheme(.dark)
}
#endif
