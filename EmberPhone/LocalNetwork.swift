import Network

/// iOS asks "Allow Ember to find devices on your local network?" the first
/// time the app touches the LAN. Asking at launch, with a short browse, means
/// the prompt is answered before the first connect or scan needs it.
enum LocalNetworkPermission {
    @MainActor static func ask() {
        let browser = NWBrowser(for: .bonjour(type: "_ember._tcp", domain: nil), using: .tcp)
        browser.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { browser.cancel() }
    }
}
