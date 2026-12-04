import CoreGraphics
import CoreImage
import EmberCore

/// App names and pictures, read from the TV once and cached on disk. A
/// cached entry is reused until the app's APK path changes (an update).
@Observable @MainActor
final class AppArtStore {
    private(set) var art: [String: AppArt] = [:]
    /// Recoloured pictures, as CGImages so the Mac and iPhone views can both draw them.
    private(set) var images: [String: CGImage] = [:]
    @ObservationIgnored private var loading = false

    static let folder: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appending(path: "org.ember-tv.Ember/art")
    }()

    init() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file), let a = try? JSONDecoder().decode(AppArt.self, from: data) {
                store(a)
            }
        }
    }

    func label(for app: TVApp) -> String {
        // Hand-picked names win (the real label of Fire TV Settings is "AmazonSettings").
        AppCatalog.knownLabels[app.id] ?? art[app.id]?.label ?? app.label
    }

    /// Fetches what's missing or out of date, four apps at a time.
    func refresh(_ apps: [TVApp], loader: AppArtLoader) async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        let cached = art
        await withTaskGroup(of: AppArt?.self) { group in
            var queue = apps.map(\.id)[...]
            func next() {
                guard let pkg = queue.popFirst() else { return }
                let old = cached[pkg]
                group.addTask {
                    if let old, let path = try? await loader.apkPath(for: pkg), path == old.apkPath { return nil }
                    return try? await loader.load(pkg)
                }
            }
            for _ in 0..<4 { next() }
            for await result in group {
                if let result {
                    store(result)
                    save(result)
                }
                next()
            }
        }
    }

    private func store(_ a: AppArt) {
        art[a.package] = a
        if let data = a.image, let image = ArtTint.redAndBlack(data) { images[a.package] = image }
    }

    private func save(_ a: AppArt) {
        let url = Self.folder.appending(path: "\(a.package).json")
        try? JSONEncoder().encode(a).write(to: url)
    }
}

/// Recolours an app picture into Ember's palette: dark areas go black,
/// bright areas go red, transparency is kept.
enum ArtTint {
    static let context = CIContext()

    static func redAndBlack(_ data: Data) -> CGImage? {
        guard let input = CIImage(data: data),
              let mono = CIFilter(name: "CIColorControls", parameters: [
                  kCIInputImageKey: input, kCIInputSaturationKey: 0, kCIInputContrastKey: 1.15,
              ])?.outputImage,
              let toned = CIFilter(name: "CIFalseColor", parameters: [
                  kCIInputImageKey: mono,
                  "inputColor0": CIColor(red: 0, green: 0, blue: 0),
                  "inputColor1": CIColor(red: 1, green: 0.27, blue: 0.27),
              ])?.outputImage,
              let cg = context.createCGImage(toned, from: input.extent) else { return nil }
        return cg
    }
}
