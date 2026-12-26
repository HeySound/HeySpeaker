import Foundation
import IOKit

struct CableMarker: Equatable {
    let port: Int
    let vendor: UInt16
    let product: UInt16
    let xid: UInt32
    let descriptor: UInt32
    let active: Bool

    // PD Discover Identity, SOP' only. Active cables can have VDO2 after VDO1.
    // Never use the last element as VDO1 or treat the port partner (SOP) as a cable.
    init?(port: Int, words: [Data], expectedVendor: Int? = nil, expectedProduct: Int? = nil) {
        guard (1...255).contains(port), (4...7).contains(words.count),
              words.allSatisfy({ $0.count == 4 }) else { return nil }
        let fields = words.map { word in
            word.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)) }
        }
        let type = (fields[0] >> 27) & 7
        guard type == 3 || type == 4 else { return nil }
        self.port = port
        vendor = UInt16(truncatingIfNeeded: fields[0])
        product = UInt16(fields[2] >> 16)
        xid = fields[1]
        descriptor = fields[3]
        active = type == 4
        guard descriptor != 0, descriptor != .max,
              expectedVendor == nil || expectedVendor == Int(vendor),
              expectedProduct == nil || expectedProduct == Int(product) else { return nil }
    }

    var identity: String { String(format: "%04X:%04X", vendor, product) }
    var candidates: [String] {
        let key = identity + String(format: ":%08X:", descriptor) + (active ? "A" : "P") + ":\(xid)"
        return CableCatalog.reports[key] ?? []
    }
    var speed: String? {
        switch descriptor & 7 {
        case 0: "USB 2.0 · 480 Mbps"
        case 1: "USB 3.2 Gen 1 · 5 Gbps"
        case 2: "USB 3.2 Gen 2 · 10 Gbps"
        case 3: "USB4 · 20/40 Gbps"
        case 4: "USB4 Gen 4 · 80 Gbps"
        default: nil
        }
    }
    var amps: Int? {
        switch (descriptor >> 5) & 3 {
        case 1: 3
        case 2: 5
        default: nil
        }
    }

    static let service = "IOPortTransportComponentCCUSBPDSOPp"

    static func connected() -> [CableMarker] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(service), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var markers: [CableMarker] = []
        while case let node = IOIteratorNext(iterator), node != 0 {
            defer { IOObjectRelease(node) }
            func read(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(node, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            let label = read("ComponentName") ?? read("AddressDescription") ?? read("Address Description")
            guard let kind = IOObjectCopyClass(node)?.takeRetainedValue() as String?, kind == service,
                  label == nil || label as? String == "SOP'",
                  (read("ParentBuiltInPortType") ?? read("ParentPortType")) as? Int == 2,
                  let port = (read("ParentBuiltInPortNumber") ?? read("ParentPortNumber")) as? Int,
                  let metadata = read("Metadata") as? [String: Any],
                  let words = metadata["VDOs"] as? [Data],
                  (metadata["VDO Count"] as? Int ?? words.count) == words.count,
                  let marker = CableMarker(port: port, words: words,
                      expectedVendor: (read("Vendor ID") ?? metadata["Vendor ID"]) as? Int,
                      expectedProduct: (read("Product ID") ?? metadata["Product ID"]) as? Int)
            else { continue }
            markers.append(marker)
        }
        guard IOIteratorIsValid(iterator) != 0 else { return [] }
        return markers.sorted { $0.port < $1.port }
    }
}

// Listen for hot plug only while the user is viewing wired outputs.
@MainActor final class CableEvents {
    private let port: IONotificationPortRef
    private var iterators: [io_iterator_t] = []
    private let changed: () -> Void

    init?(changed: @escaping () -> Void) {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return nil }
        self.port = port
        self.changed = changed
        IONotificationPortSetDispatchQueue(port, .main)
        for event in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(port, event, IOServiceMatching(CableMarker.service),
                { context, iterator in
                    guard let context else { return }
                    MainActor.assumeIsolated {
                        let listener = Unmanaged<CableEvents>.fromOpaque(context).takeUnretainedValue()
                        if listener.drain(iterator) { listener.changed() }
                    }
                }, Unmanaged.passUnretained(self).toOpaque(), &iterator)
            if result == KERN_SUCCESS {
                iterators.append(iterator)
                _ = drain(iterator)
            }
        }
    }

    private func drain(_ iterator: io_iterator_t) -> Bool {
        var found = false
        while case let node = IOIteratorNext(iterator), node != 0 {
            IOObjectRelease(node)
            found = true
        }
        return found
    }

    deinit {
        IONotificationPortSetDispatchQueue(port, nil)
        iterators.forEach { IOObjectRelease($0) }
        IONotificationPortDestroy(port)
    }
}
