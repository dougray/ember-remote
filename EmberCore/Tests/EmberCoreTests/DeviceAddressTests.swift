import Testing
@testable import EmberCore

@Suite struct DeviceAddressTests {
    @Test func bareHostDefaultsToPort5555() throws {
        let a = try #require(DeviceAddress(parsing: "192.0.2.10"))
        #expect(a.host == "192.0.2.10")
        #expect(a.port == 5555)
        #expect(a.serial == "192.0.2.10:5555")
    }

    @Test func hostWithPort() throws {
        let a = try #require(DeviceAddress(parsing: "tv.example:5556"))
        #expect(a.host == "tv.example")
        #expect(a.port == 5556)
    }

    @Test func bracketedIPv6WithPort() throws {
        let a = try #require(DeviceAddress(parsing: "[2001:db8::1]:5555"))
        #expect(a.host == "2001:db8::1")
        #expect(a.serial == "[2001:db8::1]:5555")
    }

    @Test func trimsWhitespace() {
        #expect(DeviceAddress(parsing: "  tv.example \n")?.host == "tv.example")
    }

    @Test(arguments: ["", "   ", "host:0", "host:99999", "host:abc", ":5555", "bad host"])
    func rejectsInvalid(_ s: String) {
        #expect(DeviceAddress(parsing: s) == nil)
    }
}
