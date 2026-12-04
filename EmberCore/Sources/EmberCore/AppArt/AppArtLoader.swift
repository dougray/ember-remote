import Foundation

/// Runs `aapt dump badging` on an APK.
public protocol BadgingTool: Sendable {
    func badging(apk: URL) async throws -> String
}

#if os(macOS)
public struct AaptBadgingTool: BadgingTool {
    static let sdk = "/opt/homebrew/share/android-commandlinetools/build-tools"
    let path: String?

    public init(env: [String: String] = ProcessInfo.processInfo.environment) {
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: Self.sdk)) ?? []
        path = Self.locate(env: env, buildTools: versions, fileExists: { FileManager.default.isExecutableFile(atPath: $0) })
    }

    public var isAvailable: Bool { path != nil }

    /// `$EMBER_AAPT`, else the newest Homebrew Android build-tools that has aapt.
    static func locate(env: [String: String], buildTools: [String], fileExists: (String) -> Bool) -> String? {
        if let custom = env["EMBER_AAPT"], fileExists(custom) { return custom }
        let newestFirst = buildTools.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        return newestFirst.map { "\(sdk)/\($0)/aapt" }.first(where: fileExists)
    }

    public func badging(apk: URL) async throws -> String {
        guard let path else { throw ADBError.failed("aapt not found") }
        let r = try await ProcessADBRunner(adbPath: path).run(["dump", "badging", apk.path], timeout: 15)
        return r.text
    }
}
#endif

public struct AppArt: Codable, Equatable, Sendable {
    public let package: String
    public let apkPath: String
    public let label: String?
    /// PNG or WebP bytes, or nil when the app has no bitmap icon.
    public let image: Data?
    public let isBanner: Bool
}

/// Ember's own reader first: it picks the sharpest real image even for apps
/// that rename their files, where aapt reports an XML vector. On the Mac,
/// aapt (if installed) steps in for an APK the reader can't parse.
public func defaultBadgingTool() -> BadgingTool {
    #if os(macOS)
    let aapt = AaptBadgingTool()
    return FallbackBadging(primary: NativeBadging(), fallback: aapt.path != nil ? aapt : nil)
    #else
    return NativeBadging()
    #endif
}

/// Tries `primary`, then `fallback` if the first throws.
public struct FallbackBadging: BadgingTool {
    let primary: BadgingTool
    let fallback: BadgingTool?

    public init(primary: BadgingTool, fallback: BadgingTool?) {
        self.primary = primary
        self.fallback = fallback
    }

    public func badging(apk: URL) async throws -> String {
        do { return try await primary.badging(apk: apk) } catch {
            guard let fallback else { throw error }
            return try await fallback.badging(apk: apk)
        }
    }
}

/// Reads an app's real name and picture straight off the TV. Only the
/// manifest, the resource table and one image are transferred, not the APK.
public struct AppArtLoader: Sendable {
    let client: ADBClient
    let address: DeviceAddress
    let reader: RemoteFileReader
    let badging: BadgingTool

    public init(client: ADBClient, address: DeviceAddress, reader: RemoteFileReader? = nil,
                badging: BadgingTool = defaultBadgingTool()) {
        self.client = client
        self.address = address
        self.reader = reader ?? ADBFileReader(client: client, address: address)
        self.badging = badging
    }

    /// Where the app's APK lives; changes whenever the app updates, so it
    /// doubles as a cache key.
    public func apkPath(for package: String) async throws -> String {
        let out = try await client.shell(address, "pm path \(package)")
        guard let line = out.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("package:") }) else {
            throw ZipError.unreadable(package)
        }
        return String(line.dropFirst("package:".count)).trimmingCharacters(in: .whitespaces)
    }

    public func load(_ package: String) async throws -> AppArt {
        let apk = try await apkPath(for: package)
        let zip = ZipReader(reader: reader, path: apk)
        let entries = try await zip.entries()
        let byName = Dictionary(entries.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        guard let manifest = byName["AndroidManifest.xml"], let arsc = byName["resources.arsc"] else {
            throw ZipError.unreadable(package)
        }
        let standIn = FileManager.default.temporaryDirectory.appending(path: "ember-\(UUID().uuidString).apk")
        defer { try? FileManager.default.removeItem(at: standIn) }
        try ZipWriter.writeStored(["AndroidManifest.xml": try await zip.extract(manifest),
                                   "resources.arsc": try await zip.extract(arsc)], to: standIn)
        let info = Badging.parse(try await badging.badging(apk: standIn))
        var image: Data?
        var isBanner = false
        if let choice = ArtPicker.pick(info, entries: entries.map(\.name)), let entry = byName[choice.path] {
            image = try await zip.extract(entry)
            isBanner = choice.isBanner
        }
        return AppArt(package: package, apkPath: apk, label: info.label, image: image, isBanner: isBanner)
    }
}
