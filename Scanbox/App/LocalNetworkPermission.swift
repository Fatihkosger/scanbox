import Foundation
import Network

/// Triggers macOS' Local Network privacy prompt at launch (macOS 15+) so the first scan isn't blocked.
enum LocalNetworkPermission {
    nonisolated(unsafe) private static var browser: NWBrowser?

    static func requestEarly() {
        let parameters = NWParameters()
        parameters.includePeerToPeer = false
        let browser = NWBrowser(for: .bonjour(type: "_http._tcp", domain: "local."), using: parameters)
        browser.stateUpdateHandler = { state in
            switch state {
            case .ready, .failed, .cancelled:
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { LocalNetworkPermission.browser?.cancel() }
            default:
                break
            }
        }
        browser.browseResultsChangedHandler = { _, _ in }
        browser.start(queue: .main)
        self.browser = browser
    }
}
