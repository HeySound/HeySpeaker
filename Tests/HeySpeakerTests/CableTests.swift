import Foundation
import Testing
@testable import HeySpeaker

struct CableTests {
    private func words(_ values: [UInt32]) -> [Data] {
        values.map { value in withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    }

    @Test func passiveAppleCableAndUnknownProduct() throws {
        let raw = words([0x180005ac, 0, 0x720a0101, 0x110a2644])
        let cable = try #require(CableMarker(port: 1, words: raw, expectedVendor: 0x5ac, expectedProduct: 0x720a))
        #expect(cable.identity == "05AC:720A")
        #expect(cable.amps == 5)
        #expect(cable.speed?.contains("80 Gbps") == true)
        #expect(!cable.active)
        #expect(cable.candidates == ["Apple Thunderbolt 5 A3189 · 1 m"])
        #expect(CableMarker(port: 1, words: raw, expectedVendor: 5) == nil)
        #expect(CableMarker(port: 1, words: raw, expectedProduct: 0x7205) == nil)
        let unknown = try #require(CableMarker(port: 1, words: words([0x180005ac, 0, 0x720a0000, 0x110a2621])))
        #expect(unknown.candidates.isEmpty)
        #expect(unknown.amps == 3)
        #expect(unknown.speed == "USB 3.2 Gen 1 · 5 Gbps")
    }

    @Test func activeCableUsesVDOOneEvenWithExtraWords() throws {
        let raw = words([0x200005ac, 0, 0x72050000, 0x4368f8db, 0xff00abcd])
        let cable = try #require(CableMarker(port: 2, words: raw))
        #expect(cable.active)
        #expect(cable.descriptor == 0x4368f8db)
        #expect(cable.candidates == ["Apple Thunderbolt 4 Pro · 1.8 m"])
        #expect(cable.speed?.contains("20/40") == true)
    }

    @Test func sharedIdentityIsNotProofOfOneBrand() throws {
        let raw = words([0x18000522, 0x943, 0x0a330000, 0x110a2644])
        let cable = try #require(CableMarker(port: 2, words: raw))
        #expect(cable.candidates.count == 2)
        #expect(cable.candidates.first?.hasPrefix("Anker") == true)
        #expect(cable.candidates.last?.hasPrefix("UGREEN") == true)
        var wrong = raw
        wrong[1] = Data(repeating: 0, count: 4)
        #expect(CableMarker(port: 2, words: wrong)?.candidates.isEmpty == true)
    }

    @Test func noBogusSpeedOrCurrentFromBadMarker() throws {
        let raw = words([0x18000000, 0, 0, 0x11000067])
        let unknown = try #require(CableMarker(port: 1, words: raw))
        #expect(unknown.candidates.isEmpty)
        #expect(unknown.amps == nil)
        #expect(unknown.speed == nil)
        #expect(CableMarker(port: 0, words: raw) == nil)
        #expect(CableMarker(port: 1, words: words([0x300005ac, 0, 0, 0x110a2644])) == nil)
        #expect(CableMarker(port: 1, words: words([0x100005ac, 0, 0, 0x110a2644])) == nil)
        for i in 0..<4 {
            #expect(CableMarker(port: 1, words: Array(raw.prefix(i))) == nil)
            var bad = raw
            bad[i] = Data([1, 2, 3])
            #expect(CableMarker(port: 1, words: bad) == nil)
        }
    }

    @Test func catalogRoundTripsWithFullIdentity() throws {
        for (key, expected) in CableCatalog.reports {
            let cols = key.split(separator: ":")
            try #require(cols.count == 5)
            let vendor = try #require(UInt32(cols[0], radix: 16))
            let product = try #require(UInt32(cols[1], radix: 16))
            let vdo = try #require(UInt32(cols[2], radix: 16))
            let xid = try #require(UInt32(cols[4]))
            let header = (cols[3] == "P" ? 0x18000000 : 0x20000000) | vendor
            let marker = try #require(CableMarker(port: 1, words: words([header, xid, product << 16, vdo])))
            #expect(vendor > 0 && product > 0)
            #expect(marker.candidates == expected)
            #expect(Set(expected).count == expected.count)
        }
    }

    @Test func usbOutputIdentityRequiresInstanceAndStreamNumbers() throws {
        let key = try #require(USBOutputKey("AppleUSBAudioEngine:Maker:Audio:S123:2,4"))
        #expect(key.streams == [2, 4])
        #expect(key.matches(maker: "Maker", product: "Audio", serial: "S123", location: 0))
        #expect(!key.matches(maker: "Maker", product: "Audio", serial: "S456", location: 0))
        #expect(!key.matches(maker: "Other", product: "Audio", serial: "S123", location: 0))
        let port = try #require(USBOutputKey("AppleUSBAudioEngine:Maker:Audio:0x01200000:5"))
        #expect(port.matches(maker: "Maker", product: "Audio", serial: nil, location: 0x01200000))
        #expect(!port.matches(maker: "Maker", product: "Audio", serial: "one", location: 0x01200000))
        for uid in ["Audio", "AppleUSBAudioEngine:A:B:C:2,2", "AppleUSBAudioEngine:A:B:C:2,x",
                    "AppleUSBAudioEngine:A:B:C:2:3", "AppleUSBAudioEngine:A:B::2"] {
            #expect(USBOutputKey(uid) == nil)
        }
    }

    @Test func portIsNeverInferredFromUsbBusOrAmbiguousText() {
        #expect(USBEndpoint.portNumber("IOService:/test/Port-USB-C@2") == 2)
        #expect(USBEndpoint.portNumber(Data("Port-USB-C@3\0".utf8)) == 3)
        for path in ["Port-MagSafe@1", "Port-USB-A@1", "Port-USB-C@1/hub", "Port-USB-C@0", "XPort-USB-C@3"] {
            #expect(USBEndpoint.portNumber(path) == nil)
        }
        #expect(USBEndpoint.protocolLabel(0) == "USB Audio Class 1")
        #expect(USBEndpoint.protocolLabel(0x20) == "USB Audio Class 2")
        #expect(USBEndpoint.protocolLabel(0x30) == "USB Audio Class 3")
        #expect(USBEndpoint.protocolLabel(1) == nil)
    }
}
