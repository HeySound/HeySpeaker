import Foundation

// The two devices share characteristics and opcodes. Select the service first,
// then require a matching source group before enabling any changes.
enum EdifierProfile: String, CaseIterable {
    case m60 = "M60", m90 = "M90"

    static let receive = "48090001-1A48-11E9-AB14-D663BD873D93"
    static let transmit = "48090002-1A48-11E9-AB14-D663BD873D93"

    var service: String {
        switch self {
        case .m60: return "4809F601-1A48-11E9-AB14-D663BD873D93"
        case .m90: return "48094503-1A48-11E9-AB14-D663BD873D93"
        }
    }

    static func identify(services: [String]) -> Self? {
        let matches = services.compactMap { value in
            allCases.first { $0.service == value.uppercased() }
        }
        return matches.count == 1 ? matches[0] : nil
    }

    var group: UInt8 { self == .m60 ? 0x0f : 0x1d }

    var inputs: [String] {
        switch self {
        case .m60: return [tr("蓝牙", "Bluetooth"), "USB", "AUX"]
        case .m90: return [tr("蓝牙", "Bluetooth"), "USB", "HDMI", tr("光纤", "Optical"), "AUX"]
        }
    }
}

struct EdifierBacklight: Equatable {
    var timer: UInt8
    var sensitivity: UInt8

    var isValid: Bool { timer <= 3 && sensitivity <= 2 }
}

enum EdifierSetting: Equatable {
    case input(UInt8)
    case backlight(EdifierBacklight)

    enum Query: UInt8 {
        case input = 0x61
        case backlight = 0x84
        case firmware = 0xc6
        case decoder = 0x68
        case m60Preference = 0x48
        case m90Preference = 0x91
    }

    var query: Query {
        switch self {
        case .input: return .input
        case .backlight: return .backlight
        }
    }
}

/// One outstanding exchange per BLE connection. A setter never populates the
/// read state. Only a fresh query reply after the settling delay can do so.
struct EdifierSession {
    enum Result: Equatable {
        case read, confirmed, mismatch
    }

    let profile: EdifierProfile
    private(set) var input: UInt8?
    private(set) var light: EdifierBacklight?
    private(set) var firmware: String?
    private(set) var decoder: UInt8?
    private(set) var preference: UInt8?
    private(set) var waitingFor: EdifierSetting.Query?
    private(set) var target: EdifierSetting?

    init(profile: EdifierProfile) { self.profile = profile }

    var busy: Bool { waitingFor != nil || target != nil }

    var verifiedFirmware: Bool {
        firmware == (profile == .m60 ? "2.4.1" : "2.5.1")
    }

    var nextDetail: EdifierSetting.Query? {
        guard !busy, input != nil else { return nil }
        if firmware == nil { return .firmware }
        guard verifiedFirmware else { return nil }
        if decoder == nil { return .decoder }
        return preference == nil ? (profile == .m60 ? .m60Preference : .m90Preference) : nil
    }

    private func request(_ opcode: UInt8, payload: [UInt8] = []) -> Data {
        let frame: [UInt8] = [0xaa, 0xec, opcode, 0, UInt8(payload.count)] + payload
        return Data(frame + [frame.reduce(0, &+)])
    }

    mutating func read(_ query: EdifierSetting.Query) -> Data? {
        guard waitingFor == nil, target == nil || query == target?.query else { return nil }
        switch query {
        case .input:
            firmware = nil
            decoder = nil
            preference = nil
        case .backlight:
            guard profile == .m60, input != nil else { return nil }
        default:
            guard query == nextDetail else { return nil }
        }
        waitingFor = query
        return request(query.rawValue)
    }

    mutating func change(_ value: EdifierSetting) -> Data? {
        guard !busy, let input else { return nil }
        let command: Data
        switch value {
        case .input(let next):
            guard next != input, next > 0, next <= profile.inputs.count else { return nil }
            command = request(0x62, payload: [profile.group, next])
        case .backlight(let next):
            guard profile == .m60, let light, next != light, next.isValid else { return nil }
            command = request(0x85, payload: [3, next.timer, next.sensitivity])
        }
        target = value
        return command
    }

    mutating func receive(_ data: Data) -> Result? {
        let frame = [UInt8](data)
        guard let query = waitingFor,
              frame.count >= 6, frame[0] == 0xbb, frame[1] == 0xec,
              frame[2] == query.rawValue,
              Int(frame[3]) * 256 + Int(frame[4]) == frame.count - 6,
              frame.dropLast().reduce(0, &+) == frame.last else { return nil }

        let reply: EdifierSetting
        switch query {
        case .input:
            guard frame.count == 8, frame[5] == profile.group,
                  frame[6] > 0, frame[6] <= profile.inputs.count else { return nil }
            input = frame[6]
            reply = .input(frame[6])
        case .backlight:
            guard frame.count == 9, frame[5] == 3, profile == .m60 else { return nil }
            let reported = EdifierBacklight(timer: frame[6], sensitivity: frame[7])
            guard reported.isValid else { return nil }
            light = reported
            reply = .backlight(reported)
        case .firmware:
            guard frame.count == 9, !frame[5...7].contains(255) else { return nil }
            firmware = frame[5...7].map { String($0) }.joined(separator: ".")
            waitingFor = nil
            return .read
        case .decoder:
            guard frame.count == 7, [0, 4, 5, 9].contains(frame[5]) else { return nil }
            decoder = frame[5]
            waitingFor = nil
            return .read
        case .m60Preference, .m90Preference:
            if query == .m90Preference {
                guard frame.count == 8, frame[5] == 0x0e else { return nil }
            } else if frame.count != 7 { return nil }
            guard frame[frame.count - 2] <= 2 else { return nil }
            preference = frame[frame.count - 2]
            waitingFor = nil
            return .read
        }

        waitingFor = nil
        guard let expected = target else { return .read }
        target = nil
        return expected == reply ? .confirmed : .mismatch
    }

    mutating func stopDetails() {
        guard target == nil, waitingFor != .backlight else { return }
        waitingFor = nil
    }

    mutating func omitUnavailableLight() {
        guard waitingFor == .backlight, target == nil else { return }
        waitingFor = nil
        light = nil
    }
}

extension EdifierSession {
    var preferenceLabel: String? {
        switch preference {
        case 0: tr("已关闭", "Disabled")
        case 1: "44.1 / 48 kHz"
        case 2: "96 kHz"
        default: nil
        }
    }
    var decoderLabel: String? {
        guard let decoder, let input else { return nil }
        switch (profile, decoder, input) {
        case (_, 0, _): return tr("无高清标记", "No Hi-Res flag")
        case (.m60, 4, 1): return tr("无线 Hi-Res", "Wireless Hi-Res")
        case (.m60, 5, 2): return tr("有线 Hi-Res", "Wired Hi-Res")
        default: return tr("未确认", "Unconfirmed")
        }
    }
}
