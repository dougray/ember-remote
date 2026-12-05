import Combine
import Foundation
import os

private let log = Logger(subsystem: "org.embertv.watch", category: "model")

/// The watch app's state: its TVs, the one it's driving, and one plain error line.
@MainActor
public final class WatchModel: ObservableObject {
    @Published public private(set) var tvs: [RelayTV] = []
    @Published public private(set) var currentTV: RelayTV?
    @Published public private(set) var errorLine: String?
    /// Tile pictures by package, when the iPhone has them.
    @Published public private(set) var art: [String: Data] = [:]

    /// Crown volume: at most this many steps wait behind the one in flight.
    static let maxQueuedSteps = 5

    private var calls: RelayCalls?
    private let defaults: UserDefaults
    private var crownTotal = 0.0
    private var queued: [RelayCommand] = []
    private var pump: Task<Void, Never>?
    private var clearError: Task<Void, Never>?

    public init(calls: RelayCalls?, defaults: UserDefaults = .standard) {
        self.calls = calls
        self.defaults = defaults
    }

    public var isPaired: Bool { calls != nil }

    /// The ▾ picker only appears once a second TV is paired.
    public var showsPicker: Bool { tvs.count > 1 }

    public func paired(with calls: RelayCalls) {
        self.calls = calls
    }

    public func refresh() async {
        guard let calls else { return }
        do {
            tvs = try await calls.tvs()
            if tvs.isEmpty {
                // Stays up until a TV appears: there's nothing to press meanwhile.
                clearError?.cancel()
                errorLine = RelayError.noTV.message
                currentTV = nil
                return
            } else if errorLine == RelayError.noTV.message {
                errorLine = nil
            }
            let saved = defaults.string(forKey: "watch.currentTV")
            currentTV = tvs.first { $0.id == saved } ?? tvs.first
        } catch {
            show(error)
        }
    }

    /// Fetches tile pictures for the current TV's apps, one at a time, skipping ones already here.
    public func loadArt() async {
        guard let calls, let apps = currentTV?.apps else { return }
        for app in apps where art[app.package] == nil {
            if let data = await calls.art(package: app.package) { art[app.package] = data }
        }
    }

    public func select(_ tv: RelayTV) {
        currentTV = tv
        defaults.set(tv.id, forKey: "watch.currentTV")
    }

    public func press(_ command: RelayCommand) async {
        log.notice("press \(command.rawValue, privacy: .public)")
        await run(command, package: nil)
    }

    public func open(_ app: RelayApp) async {
        await run(.openApp, package: app.package)
    }

    /// Each whole detent of the Digital Crown is one volume step, clockwise up.
    public func crown(delta: Double) {
        // Turning back starts counting afresh, so one detent back is one step down.
        if (delta < 0 && crownTotal > 0) || (delta > 0 && crownTotal < 0) { crownTotal = 0 }
        crownTotal += delta
        while crownTotal >= 1 {
            crownTotal -= 1
            enqueue(.volumeUp)
        }
        while crownTotal <= -1 {
            crownTotal += 1
            enqueue(.volumeDown)
        }
    }

    /// Waits until every queued volume step has gone out (for tests).
    func waitForVolume() async {
        while let p = pump {
            await p.value
            if pump == p { pump = nil }
        }
    }

    private func enqueue(_ step: RelayCommand) {
        if let last = queued.last, last != step { queued.removeAll() }   // direction changed
        if pump == nil {
            queued.append(step)
            pump = Task { await drain() }
        } else if queued.count < Self.maxQueuedSteps {
            queued.append(step)
        }
    }

    private func drain() async {
        while !queued.isEmpty {
            let step = queued.removeFirst()
            if await !run(step, package: nil) {
                queued.removeAll()   // the TV didn't take it: don't send the rest once it wakes
            }
        }
        pump = nil
    }

    /// False when the command didn't go through (the error line is showing).
    @discardableResult
    private func run(_ command: RelayCommand, package: String?) async -> Bool {
        guard let calls else { return false }
        if currentTV == nil { await refresh() }   // the first refresh may have failed: try again, never a silent no-op
        guard let tv = currentTV else {
            if errorLine == nil { show(RelayError.noTV) }
            return false
        }
        do {
            try await calls.send(command, tv: tv.id, package: package)
            return true
        } catch {
            show(error)
            return false
        }
    }

    private func show(_ error: Error) {
        log.notice("error \(String(describing: error), privacy: .public)")
        errorLine = (error as? RelayError)?.message ?? RelayError.unreachableRelay.message
        clearError?.cancel()
        clearError = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.errorLine = nil
        }
    }
}

/// Where a paired watch keeps its relay credentials: the Keychain.
public enum WatchCredentials {
    static let item = KeychainItem(service: "org.embertv.watch.relay", account: "credentials")

    public static func load() -> RelayCredentials? {
        item.read().flatMap { try? JSONDecoder().decode(RelayCredentials.self, from: $0) }
    }

    public static func save(_ c: RelayCredentials?) throws {
        try item.write(c.map { try JSONEncoder().encode($0) })
    }
}
