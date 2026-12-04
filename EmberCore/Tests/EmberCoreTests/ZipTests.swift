import Foundation
import Testing
@testable import EmberCore

/// Reads a local file in ranges, like the TV reader does with dd.
struct LocalRangeReader: RemoteFileReader {
    let url: URL
    var reads: Int { 0 }
    func size(of path: String) async throws -> Int {
        try FileManager.default.attributesOfItem(atPath: url.path)[.size] as! Int
    }
    func read(_ path: String, offset: Int, length: Int) async throws -> Data {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        try h.seek(toOffset: UInt64(offset))
        return h.readData(ofLength: length)
    }
}

func makeZip(_ files: [String: Data], args: [String] = []) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: "ember-zip-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for (name, data) in files {
        let url = dir.appending(path: name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    p.currentDirectoryURL = dir
    p.arguments = ["-q", "-r"] + args + ["out.zip"] + files.keys.sorted()
    try p.run()
    p.waitUntilExit()
    return dir.appending(path: "out.zip")
}

@Suite struct ZipReaderTests {
    let text = Data(String(repeating: "ember glow ", count: 500).utf8)
    let bytes = Data((0..<3000).map { UInt8($0 % 251) })

    @Test func listsEntries() async throws {
        let zip = try makeZip(["a.txt": text, "res/x/icon.png": bytes])
        let entries = try await ZipReader(reader: LocalRangeReader(url: zip), path: "x").entries()
        #expect(Set(entries.map(\.name)) == ["a.txt", "res/x/icon.png"])
    }

    @Test func extractsDeflatedAndStored() async throws {
        let deflated = try makeZip(["a.txt": text, "b.bin": bytes])
        let stored = try makeZip(["a.txt": text, "b.bin": bytes], args: ["-0"])
        for zip in [deflated, stored] {
            let r = ZipReader(reader: LocalRangeReader(url: zip), path: "x")
            let entries = try await r.entries()
            #expect(try await r.extract(entries.first { $0.name == "a.txt" }!) == text)
            #expect(try await r.extract(entries.first { $0.name == "b.bin" }!) == bytes)
        }
    }

    @Test func rejectsNonZip() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "notzip-\(UUID().uuidString)")
        try Data(repeating: 7, count: 500).write(to: url)
        await #expect(throws: ZipError.self) {
            _ = try await ZipReader(reader: LocalRangeReader(url: url), path: "x").entries()
        }
    }

    @Test func writerOutputUnzipsCleanly() async throws {
        let out = FileManager.default.temporaryDirectory.appending(path: "mini-\(UUID().uuidString).zip")
        try ZipWriter.writeStored(["AndroidManifest.xml": text, "resources.arsc": bytes], to: out)
        let r = ZipReader(reader: LocalRangeReader(url: out), path: "x")
        let entries = try await r.entries()
        #expect(try await r.extract(entries.first { $0.name == "resources.arsc" }!) == bytes)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-tq", out.path]
        p.standardOutput = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        #expect(p.terminationStatus == 0)
    }
}

@Suite struct ADBFileReaderTests {
    @Test func readsAlignedBlocksAndSlices() async throws {
        let fake = FakeADBRunner()
        let block = Data((0..<8192).map { UInt8($0 % 256) })
        fake.always(["-s", "192.0.2.10:5555", "exec-out", "dd if='/data/app/x==/base.apk' bs=4096 skip=1 count=2 2>/dev/null"], data: block)
        let reader = ADBFileReader(client: ADBClient(runner: fake), address: DeviceAddress(host: "192.0.2.10"))
        let d = try await reader.read("/data/app/x==/base.apk", offset: 4096 + 4000, length: 200)
        #expect(d == block[4000..<4200])
    }
}
