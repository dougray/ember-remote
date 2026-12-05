#if DEBUG
import Foundation
import RelayKit

/// Debug builds only: a pretend TV with generic free apps, for App Store
/// screenshots in the simulator (simulator watches can't reach the iPhone).
/// Launch with `-EmberDemo YES`; tile pictures are read from
/// Documents/demo-art/<package>.jpg if present. Presses do nothing.
struct DemoCalls: RelayCalls {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "EmberDemo") }

    func tvs() async throws -> [RelayTV] {
        [RelayTV(id: "demo", name: "Living Room", accent: "red", reachable: true, apps: [
            RelayApp(label: "Plex", package: "com.plexapp.android"),
            RelayApp(label: "YouTube", package: "com.amazon.firetv.youtube"),
            RelayApp(label: "Tubi", package: "com.tubitv.ott"),
            RelayApp(label: "Pluto TV", package: "tv.pluto.android"),
            RelayApp(label: "The Roku Channel", package: "com.roku.web.trc"),
            RelayApp(label: "PBS", package: "com.pbs.video"),
            RelayApp(label: "Xumo Play", package: "com.xumo.xumo.tv"),
        ])]
    }

    func send(_ command: RelayCommand, tv: String, package: String?) async throws {}

    func art(package: String) async -> Data? {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return try? Data(contentsOf: docs.appending(path: "demo-art/\(package).jpg"))
    }
}
#endif
