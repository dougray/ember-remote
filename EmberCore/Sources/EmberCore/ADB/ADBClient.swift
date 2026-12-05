import Foundation

public enum PairingState: Equatable, Sendable {
    case connected
    case needsAllowOnTV
    /// adb reports the TV but is still connecting or authorizing.
    case connecting
    case adbMissing
    case unreachable(String)

    /// States where waiting can still end in `.connected`.
    var isPending: Bool { self == .needsAllowOnTV || self == .connecting }
}

/// Every TV operation that goes through adb. One shared instance; it's an
/// actor so the app and live view can call it from anywhere.
public actor ADBClient {
    private let runner: ADBRunner
    private let commandTimeout: Double
    private let settlePoll: Double
    private let settleTimeout: Double
    /// Per TV: the keyboard device path, or nil once known to be unusable.
    private var keyDevices: [DeviceAddress: String?] = [:]
    private var keyStreams: [DeviceAddress: (pipe: ADBInputPipe, eventSize: Int)] = [:]

    public init(runner: ADBRunner, commandTimeout: Double = 5, settlePoll: Double = 0.25, settleTimeout: Double = 4) {
        self.runner = runner
        self.commandTimeout = commandTimeout
        self.settlePoll = settlePoll
        self.settleTimeout = settleTimeout
    }

    public func connect(_ a: DeviceAddress) async -> PairingState {
        do {
            let r = try await runner.run(["connect", a.serial], timeout: commandTimeout)
            let out = (r.text + r.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = out.lowercased()
            if lower.contains("failed to connect") || lower.contains("cannot connect")
                || lower.contains("unable to connect") {
                return .unreachable(out)
            }
        } catch ADBError.adbNotFound {
            return .adbMissing
        } catch let e as ADBError {
            return .unreachable(e.userMessage)
        } catch {
            return .unreachable(error.localizedDescription)
        }
        // Right after `adb connect` the TV can briefly report connecting,
        // authorizing or offline before it settles.
        let deadline = Date().addingTimeInterval(settleTimeout)
        var s = await state(of: a)
        while s == .connecting || s == .unreachable("offline"), Date() < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(settlePoll))
            s = await state(of: a)
        }
        return s == .connecting ? .unreachable("still connecting") : s
    }

    /// Polls until the user taps Allow on the TV. With no `giveUpAfter` it
    /// keeps going until the calling task is cancelled.
    public func waitForAuthorization(_ a: DeviceAddress, pollEvery: Double = 1,
                                     giveUpAfter: Double? = nil) async -> PairingState {
        let deadline = giveUpAfter.map { Date().addingTimeInterval($0) } ?? .distantFuture
        var last = await state(of: a)
        while last.isPending, Date() < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(pollEvery))
            last = await state(of: a)
        }
        return last
    }

    private func state(of a: DeviceAddress) async -> PairingState {
        let r: ADBResult
        do {
            r = try await runner.run(["devices"], timeout: commandTimeout)
        } catch ADBError.adbNotFound {
            return .adbMissing
        } catch {
            return .unreachable("adb didn't answer")
        }
        for line in r.text.split(whereSeparator: \.isNewline) {
            let cols = line.split(separator: "\t")
            guard cols.count == 2, cols[0] == a.serial else { continue }
            switch cols[1] {
            case "device": return .connected
            case "unauthorized": return .needsAllowOnTV
            case "connecting", "authorizing": return .connecting
            default: return .unreachable(String(cols[1]))
            }
        }
        return .unreachable("offline")
    }

    /// Runs `body`; if adb has forgotten the TV (it dropped off Wi-Fi or
    /// slept), reconnects once and tries again.
    private func reconnecting<T>(_ a: DeviceAddress, _ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch ADBError.unreachable(let why) {
            guard await connect(a) == .connected else { throw ADBError.unreachable(why) }
            return try await body()
        }
    }

    /// `adb shell <command>`; returns stdout. A non-zero exit throws.
    public func shell(_ a: DeviceAddress, _ command: String) async throws -> String {
        try await reconnecting(a) {
            let r = try await runner.run(["-s", a.serial, "shell", command], timeout: commandTimeout)
            try check(r)
            return r.text
        }
    }

    public func install(_ a: DeviceAddress, apk: URL) async throws {
        let r = try await runner.run(["-s", a.serial, "install", "-r", apk.path], timeout: 120)
        let all = r.text + "\n" + r.stderr
        if let start = all.range(of: "Failure ["), let end = all[start.upperBound...].firstIndex(of: "]") {
            throw ADBError.failed(String(all[start.lowerBound...end]))
        }
        guard r.exitCode == 0, all.contains("Success") else {
            try check(r)
            throw ADBError.failed("Install failed: \(all.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }

    /// The virtual keyboard device that takes fast key presses, if the TV
    /// has one. Looked up once per TV.
    func keyInputDevice(_ a: DeviceAddress) async -> String? {
        if let known = keyDevices[a] { return known }
        guard let out = try? await shell(a, InputDevices.command) else { return nil }
        let path = InputDevices.parse(out)[InputDevices.keyboard]
        keyDevices[a] = .some(path)
        return path
    }

    /// One long-lived `cat` into the keyboard device, so a press is a single
    /// write over an open connection: no new adb session, no process start.
    func keyStream(_ a: DeviceAddress) async -> (pipe: ADBInputPipe, eventSize: Int)? {
        if let open = keyStreams[a] { return open }
        guard let dev = await keyInputDevice(a),
              let abi = try? await shell(a, "getprop ro.product.cpu.abi"),
              let pipe = try? runner.openInput(["-s", a.serial, "exec-in", "cat > \(dev)"]) else { return nil }
        let open = (pipe: pipe, eventSize: InputEvent.size(forABI: abi))
        keyStreams[a] = open
        return open
    }

    /// Closes a broken stream; the next press opens a fresh one.
    func dropKeyStream(_ a: DeviceAddress) {
        keyStreams.removeValue(forKey: a)?.pipe.close()
    }

    func disableFastKeys(_ a: DeviceAddress) {
        keyDevices[a] = .some(nil)
    }

    /// Raw stdout of `adb exec-out <command>`, for binary output.
    public func execOut(_ a: DeviceAddress, _ command: String, timeout: Double = 20) async throws -> Data {
        try await reconnecting(a) {
            let r = try await runner.run(["-s", a.serial, "exec-out", command], timeout: timeout)
            try check(r)
            return r.stdout
        }
    }

    /// A PNG of the TV's screen.
    public func screencap(_ a: DeviceAddress) async throws -> Data {
        let r = try await reconnecting(a) {
            let r = try await runner.run(["-s", a.serial, "exec-out", "screencap", "-p"], timeout: 10)
            try check(r)
            return r
        }
        // Fire OS prints a debug line before the image; start at the PNG signature.
        guard let sig = r.stdout.range(of: Data([0x89, 0x50, 0x4E, 0x47])) else {
            throw ADBError.failed("The TV didn't send a screenshot.")
        }
        return Data(r.stdout[sig.lowerBound...])
    }

    /// The name the owner gave the TV (Settings › My Fire TV › About), or its
    /// model code when it has none.
    public func deviceName(_ a: DeviceAddress) async throws -> String {
        let name = try await shell(a, "settings get global device_name").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty || name == "null" ? try await deviceModel(a) : name
    }

    public func deviceModel(_ a: DeviceAddress) async throws -> String {
        try await shell(a, "getprop ro.product.model").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func check(_ r: ADBResult) throws {
        guard r.exitCode != 0 else { return }
        let err = r.stderr.lowercased()
        if err.contains("not found") || err.contains("offline") || err.contains("no devices")
            || err.contains("closed") {
            throw ADBError.unreachable(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if err.contains("unauthorized") { throw ADBError.unauthorized }
        let detail = (r.stderr.isEmpty ? r.text : r.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        throw ADBError.failed(detail.isEmpty ? "adb exited with \(r.exitCode)" : detail)
    }
}
