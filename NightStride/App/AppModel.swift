import Foundation
import Observation
import NightStrideKit

@MainActor @Observable
final class AppModel {
    var status: SyncStatus
    var isSignedIn: Bool
    var interval: UploadInterval {
        didSet { services.state.interval = interval }
    }

    @ObservationIgnored private let services = AppServices.shared

    init() {
        status = services.state.status()
        isSignedIn = services.isSignedIn
        interval = services.state.interval
    }

    func syncNow() async {
        _ = await services.engine()?.run(force: true)
        refresh()
    }

    func syncIfDue() async {
        _ = await services.engine()?.run(force: false)
        refresh()
    }

    func refresh() {
        status = services.state.status()
        isSignedIn = services.isSignedIn
    }
}
