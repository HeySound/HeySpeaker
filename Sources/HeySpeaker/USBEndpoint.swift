import Foundation
import IOKit

/// Apple TN3190. The serial/location field is compared in memory only.
/// A Bluetooth nickname, a partial name or a single visible cable is never a match.
struct USBOutputKey {
    let maker: String
    let product: String
    private let instance: String
    let streams: Set<UInt8>

    init?(_ uid: String) {
        let parts = uid.components(separatedBy: ":")
        guard parts.count == 5, parts[0] == "AppleUSBAudioEngine",
              !parts.contains(""), uid.utf8.count < 2048 else { return nil }
        let raw = parts[4].components(separatedBy: ",")
        let ids = Set(raw.compactMap { UInt8($0) })
        guard !ids.isEmpty, ids.count == raw.count else { return nil }
        maker = parts[1]
        product = parts[2]
        instance = parts[3]
        streams = ids
    }

    func matches(maker: String?, product: String?, serial: String?, location: UInt32?) -> Bool {
        guard self.maker == (maker ?? "Unknown Manufacturer"),
              self.product == (product ?? "Unknown USB Audio Device") else { return false }
        if let serial, !serial.isEmpty { return instance == serial }
        guard let location, location != 0 else { return false }
        let value = instance.lowercased()
        guard value.hasPrefix("0x") else { return false }
        return UInt32(value.dropFirst(2), radix: 16) == location
    }
}

struct USBEndpoint: Equatable {
    let protocolName: String?
    let port: Int?
    let viaHub: Bool

    static func protocolLabel(_ code: Int) -> String? {
        switch code {
        case 0: "USB Audio Class 1"
        case 0x20: "USB Audio Class 2"
        case 0x30: "USB Audio Class 3"
        default: nil
        }
    }

    static func portNumber(_ value: Any?) -> Int? {
        let path = (value as? String) ?? (value as? Data).flatMap { String(data: $0, encoding: .utf8) }
        let prefix = "Port-USB-C@"
        guard let last = path?.trimmingCharacters(in: .controlCharacters).split(separator: "/").last,
              last.hasPrefix(prefix), let number = Int(last.dropFirst(prefix.count)),
              (1...255).contains(number) else { return nil }
        return number
    }

    private static func read(_ entry: io_registry_entry_t, _ property: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, property as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    static func lookup(_ uid: String) -> Self? {
        guard let key = USBOutputKey(uid) else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostInterface"),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var matched: Set<UInt8> = []
        var deviceID: UInt64?
        var protocols = Set<Int>()
        var connection: (port: Int?, hub: Bool)?
        while case let interface = IOIteratorNext(iterator), interface != 0 {
            defer { IOObjectRelease(interface) }
            guard read(interface, "bInterfaceClass") as? Int == 1,
                  read(interface, "bInterfaceSubClass") as? Int == 2,
                  let number = read(interface, "bInterfaceNumber") as? UInt8, key.streams.contains(number)
            else { continue }
            var device: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(interface, kIOServicePlane, &device) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(device) }
            guard IOObjectConformsTo(device, "IOUSBHostDevice") != 0,
                  key.matches(maker: read(device, "USB Vendor Name") as? String,
                              product: read(device, "USB Product Name") as? String,
                              serial: read(device, "USB Serial Number") as? String,
                              location: read(device, "locationID") as? UInt32) else { continue }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(device, &id) == KERN_SUCCESS,
                  deviceID == nil || deviceID == id else { return nil }
            deviceID = id
            matched.insert(number)
            protocols.insert(read(interface, "bInterfaceProtocol") as? Int ?? -1)
            if connection == nil { connection = upstream(of: device) }
        }
        guard matched == key.streams, let connection, IOIteratorIsValid(iterator) != 0 else { return nil }
        return USBEndpoint(protocolName: protocols.count == 1 ? protocols.first.flatMap(protocolLabel) : nil,
                           port: connection.port, viaHub: connection.hub)
    }

    private static func upstream(of device: io_registry_entry_t) -> (Int?, Bool) {
        var current = device
        IOObjectRetain(current)
        defer { IOObjectRelease(current) }
        var hub = false
        for _ in 0..<24 {
            if let port = portNumber(read(current, "UsbIOPort")) { return (port, hub) }
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS else { break }
            IOObjectRelease(current)
            current = parent
            if IOObjectConformsTo(current, "IOUSBHostDevice") != 0 { hub = true }
        }
        return (nil, hub)
    }
}
