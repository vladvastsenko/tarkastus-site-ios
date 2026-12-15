import SwiftUI
import Network

enum SiteNetworkStatus: Equatable {
    case checking, online, offline
}

@MainActor
final class SiteNetwork: ObservableObject {
    @Published private(set) var status: SiteNetworkStatus = .checking
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "fi.vladi.tarkastussite.network")
    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let status: SiteNetworkStatus = path.status == .satisfied ? .online : .offline
            Task { @MainActor in self?.status = status }
        }
        monitor.start(queue: queue)
    }
    deinit { monitor.cancel() }
}


// Existing records remain readable. Network availability gates mutations,
// not timer reconciliation, and Premium is allowed to work offline.
enum SiteAccessPolicy {
    static func canEdit(premium: Bool, online: Bool) -> Bool { premium || online }
}
