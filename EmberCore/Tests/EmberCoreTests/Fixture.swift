import Foundation

enum Fixture {
    static func url(_ name: String) -> URL {
        Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appending(path: name)
    }

    static func text(_ name: String) -> String {
        try! String(contentsOf: url(name), encoding: .utf8)
    }

    static func data(_ name: String) -> Data {
        try! Data(contentsOf: url(name))
    }
}
