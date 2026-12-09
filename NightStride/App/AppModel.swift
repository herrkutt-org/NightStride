import Foundation
import Observation
import NightStrideKit

enum ConnectState: Equatable {
    case idle
    case waiting(userCode: String, url: URL, expiresAt: Date)
    case failed(String)
}

@MainActor @Observable
final class AppModel {
    var status: SyncStatus
    var isSignedIn: Bool
    var interval: UploadInterval {
        didSet { if !isPreview { services.state.interval = interval } }
    }

    /// The Nocturne server in use, or the last one used while signed out (non-secret).
    var server: NocturneServer?
    var connectState: ConnectState = .idle
    /// True from the moment Connect is pressed until approval, failure or cancellation.
    var isConnecting = false
    var isSyncing = false

    var todaySteps = 0
    var latestHeartRate: Int?
    var stepsSparkline: [Bucket] = []
    var heartRateSparkline: [Bucket] = []
    /// True once a figures query has completed, so "no data" can be told from "not asked yet".
    var figuresLoaded = false

    @ObservationIgnored private let isPreview: Bool
    @ObservationIgnored private var connectTask: Task<Void, Never>?
    /// Bumped by every connect and cancel. A connect attempt only writes state while its
    /// generation is current, so a cancelled one that finishes late can't overwrite a newer one.
    @ObservationIgnored private var connectGeneration = 0
    @ObservationIgnored private var services: AppServices { AppServices.shared }

    private static let serverKey = "nightstride.server"

    init() {
        isPreview = false
        let services = AppServices.shared
        status = services.state.status()
        isSignedIn = services.isSignedIn
        interval = services.state.interval
        if let credentials = (try? services.credentialStore.load()) ?? nil {
            server = credentials.server
        } else if let saved = UserDefaults.standard.string(forKey: Self.serverKey) {
            server = try? NocturneServer(userInput: saved)
        }
    }

    /// For `#Preview` only: touches no Keychain, HealthKit or UserDefaults state.
    init(previewSignedIn: Bool, status: SyncStatus = SyncStatus(), server: String? = "https://nocturne.example.com") {
        isPreview = true
        self.status = status
        isSignedIn = previewSignedIn
        interval = .daily
        self.server = server.flatMap { try? NocturneServer(userInput: $0) }
    }

    // MARK: Sync

    func syncNow() async {
        guard !isPreview else { return }
        isSyncing = true
        _ = await services.engine()?.run(force: true)
        isSyncing = false
        refresh()
        await refreshFigures()
    }

    func syncIfDue() async {
        guard !isPreview else { return }
        _ = await services.engine()?.run(force: false)
        refresh()
    }

    func refresh() {
        guard !isPreview else { return }
        status = services.state.status()
        isSignedIn = services.isSignedIn
    }

    // MARK: Figures

    /// Last 24 hours from Apple Health. Local only, no network. A failed query
    /// (for example while the device is locked) leaves the previous values.
    func refreshFigures() async {
        guard !isPreview, isSignedIn else { return }
        let end = Date()
        let window = DateInterval(start: end.addingTimeInterval(-86_400), end: end)
        let midnight = Calendar.current.startOfDay(for: end)
        var loaded = false

        if let steps = try? await services.health.buckets(.steps, in: window) {
            let sorted = steps.sorted { $0.start < $1.start }
            stepsSparkline = sorted
            todaySteps = Int(sorted.filter { $0.start >= midnight }.reduce(0) { $0 + $1.value }.rounded())
            loaded = true
        }
        if let heart = try? await services.health.buckets(.heartRate, in: window) {
            let sorted = heart.sorted { $0.start < $1.start }
            heartRateSparkline = sorted
            latestHeartRate = sorted.last.map { Int($0.value.rounded()) }
            loaded = true
        }
        if loaded { figuresLoaded = true }
    }

    // MARK: Connect

    func connect(serverInput: String) async {
        guard !isPreview, !isConnecting else { return }
        let server: NocturneServer
        do {
            server = try NocturneServer(userInput: serverInput)
        } catch {
            connectState = .failed(Self.message(for: error))
            return
        }
        isConnecting = true
        connectState = .idle
        connectGeneration += 1
        let generation = connectGeneration
        let task = Task { await self.runConnect(to: server, generation: generation) }
        connectTask = task
        await task.value
        if connectTask == task {
            connectTask = nil
            isConnecting = false
        }
    }

    func cancelConnect() {
        connectTask?.cancel()
        connectTask = nil
        connectGeneration += 1
        isConnecting = false
        connectState = .idle
    }

    func signOut() async {
        guard !isPreview else { return }
        // Stop a running sync first so it can't write marks or status after the reset.
        let engine = services.currentEngine
        await engine?.stop()
        // signOut clears the Keychain before its first suspension, so from here on `engine()`
        // only hands out the cached engine until it is reset below.
        await services.tokens.signOut()
        // An observer or refresh wake may have created a new engine while signOut was suspended.
        let late = services.currentEngine
        services.resetEngine()
        // Now `engine()` returns nil; stop anything that started on either engine meanwhile.
        await engine?.stop()
        if late !== engine { await late?.stop() }
        services.state.reset()
        stepsSparkline = []
        heartRateSparkline = []
        todaySteps = 0
        latestHeartRate = nil
        figuresLoaded = false
        connectState = .idle
        refresh()
    }

    /// Writes `connectState` only while `generation` is the current connect attempt.
    private func setConnectState(_ state: ConnectState, generation: Int) {
        guard generation == connectGeneration else { return }
        connectState = state
    }

    private func runConnect(to server: NocturneServer, generation: Int) async {
        let client = OAuthClient(server: server, transport: services.transport)
        do {
            let clientID = try await client.register()
            let auth = try await client.startDeviceAuthorization(clientID: clientID)
            // Only open or show a link that stays on the user's own server, over https.
            let link = [auth.verificationURIComplete, auth.verificationURI]
                .compactMap { $0 }
                .first { server.isTrustedLink($0) }
            guard let link else {
                setConnectState(.failed("Nocturne sent an unexpected sign-in link. Try again."), generation: generation)
                return
            }
            setConnectState(.waiting(userCode: auth.userCode, url: link, expiresAt: auth.expiresAt),
                            generation: generation)
            guard let tokens = try await pollForApproval(client: client, clientID: clientID, auth: auth,
                                                         generation: generation) else {
                return
            }
            // A cancelled or superseded attempt must not save its connection.
            guard generation == connectGeneration, !Task.isCancelled else { return }
            do {
                try services.credentialStore.save(Credentials(server: server, clientID: clientID, tokens: tokens))
            } catch {
                setConnectState(.failed("Couldn't save the connection. Try again."), generation: generation)
                return
            }
            await finishConnect(server: server)
        } catch is CancellationError {
            setConnectState(.idle, generation: generation)
        } catch {
            setConnectState(.failed("Couldn't reach Nocturne. Check the address and try again."),
                            generation: generation)
        }
    }

    /// Returns tokens on approval, or nil after setting `.failed` / on cancellation.
    private func pollForApproval(client: OAuthClient, clientID: String,
                                 auth: DeviceAuthorization, generation: Int) async throws -> TokenSet? {
        var wait = max(auth.interval, 1)
        var consecutiveErrors = 0
        while true {
            try await Task.sleep(for: .seconds(wait))
            try Task.checkCancellation()
            if Date() >= auth.expiresAt {
                setConnectState(.failed("The code expired. Try again."), generation: generation)
                return nil
            }
            let result: PollResult
            do {
                result = try await client.poll(clientID: clientID, deviceCode: auth.deviceCode)
                consecutiveErrors = 0
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                consecutiveErrors += 1
                if consecutiveErrors >= 3 { throw error }
                continue
            }
            switch result {
            case .pending:
                break
            case .slowDown:
                wait += 5
            case .approved(let tokens):
                return tokens
            case .denied:
                setConnectState(.failed("Nocturne didn't approve the request. Try again."), generation: generation)
                return nil
            case .expired:
                setConnectState(.failed("The code expired. Try again."), generation: generation)
                return nil
            }
        }
    }

    private func finishConnect(server: NocturneServer) async {
        UserDefaults.standard.set(server.baseURL.absoluteString, forKey: Self.serverKey)
        self.server = server
        services.resetEngine()
        connectState = .idle
        refresh()
        // Health access is optional for the connection itself; a refusal just means no data.
        try? await services.health.requestAuthorization()
        await BackgroundCoordinator.shared.enableBackgroundDelivery()
        await syncNow()
    }

    private static func message(for error: Error) -> String {
        switch error as? ServerURLError {
        case .empty: "Enter your Nocturne address."
        case .notHTTPS: "Your Nocturne address must start with https://"
        case .invalid, .none: "That doesn't look like a web address."
        }
    }
}
