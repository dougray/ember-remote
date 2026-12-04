import Foundation

/// The parts of `aapt dump badging` Ember uses (label, icon, banner), read
/// straight from the manifest and resource table, for devices without aapt.
public struct NativeBadging: BadgingTool {
    public init() {}

    public func badging(apk: URL) async throws -> String {
        let zip = ZipReader(reader: LocalFileReader(), path: apk.path)
        let entries = try await zip.entries()
        guard let m = entries.first(where: { $0.name == "AndroidManifest.xml" }),
              let r = entries.first(where: { $0.name == "resources.arsc" }) else { throw ZipError.unreadable(apk.lastPathComponent) }
        return try Self.badging(manifest: try await zip.extract(m), arsc: try await zip.extract(r))
    }

    static func badging(manifest: Data, arsc: Data) throws -> String {
        let app = try AXML(manifest)
        let table = try ARSC(arsc)
        func resolve(_ attr: UInt32, pick: ([ARSC.Entry]) -> ARSC.Entry?) -> String? {
            var value = app.applicationAttribute(attr)
            for _ in 0..<5 {                                  // follow @string/… → @string/… chains
                switch value {
                case .string(let s): return s
                case .reference(let id): value = pick(table.values(for: id))?.value
                default: return nil
                }
            }
            return nil
        }
        // Label: the default language, as aapt reports it.
        let label = resolve(AXML.labelAttr) { $0.first { $0.language.isEmpty } ?? $0.first }
        return format(label: label, icon: bestFile(app.applicationAttribute(AXML.iconAttr), table),
                      banner: bestFile(app.applicationAttribute(AXML.bannerAttr), table))
    }

    /// The sharpest bitmap among every configuration's file (following
    /// references); without any bitmap, the mdpi one, as aapt picks. Apps that
    /// rename their files can't be matched up by name afterwards, and their
    /// default is often an XML vector, so the choice has to be made here.
    static func bestFile(_ value: ResValue?, _ table: ARSC) -> String? {
        var files: [(density: Int, path: String)] = []
        func collect(_ v: ResValue?, density: Int, depth: Int) {
            switch v {
            case .string(let s): files.append((density, s))
            case .reference(let id) where depth < 5:
                for e in table.values(for: id) { collect(e.value, density: e.density, depth: depth + 1) }
            default: break
            }
        }
        collect(value, density: 0, depth: 0)
        // 0 = default, 0xFFFF = nodpi: both count as mdpi; 0xFFFE = anydpi (vectors).
        func dpi(_ d: Int) -> Int { d == 0 || d == 0xFFFF ? 160 : d == 0xFFFE ? 0 : d }
        if let best = files.filter({ ArtPicker.isBitmap($0.path) }).max(by: { dpi($0.density) < dpi($1.density) }) {
            return best.path
        }
        return files.min { abs(dpi($0.density) - 160) < abs(dpi($1.density) - 160) }?.path
    }

    /// aapt's two lines, with ' escaped as \'.
    static func format(label: String?, icon: String?, banner: String?) -> String {
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "\\'") + "'" }
        var fields: [String] = []
        if let label { fields.append("label=\(q(label))") }
        if let icon { fields.append("icon=\(q(icon))") }
        if let banner { fields.append("banner=\(q(banner))") }
        return (label.map { "application-label:\(q($0))\n" } ?? "") + "application: " + fields.joined(separator: " ") + "\n"
    }
}

/// Reads a file on this device, for ZipReader.
struct LocalFileReader: RemoteFileReader {
    func size(of path: String) async throws -> Int {
        (try FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
    }

    func read(_ path: String, offset: Int, length: Int) async throws -> Data {
        guard let h = FileHandle(forReadingAtPath: path) else { throw ZipError.unreadable(path) }
        defer { try? h.close() }
        try h.seek(toOffset: UInt64(offset))
        return try h.read(upToCount: length) ?? Data()
    }
}
