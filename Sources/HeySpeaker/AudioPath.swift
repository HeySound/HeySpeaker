import CoreAudio
import Foundation

/// Formats here describe the output driver. PCM in HAL alone says nothing
/// about the source track, a Bluetooth encoder, or the far end of a cable.
struct SignalFormat: Equatable {
    let formatID: UInt32
    let rate: Double
    let channels: UInt32
    let bitDepth: UInt32?
    let floatingPoint: Bool

    init?(_ raw: AudioStreamBasicDescription) {
        guard raw.mFormatID != 0, Self.valid(rate: raw.mSampleRate),
              (1...4096).contains(raw.mChannelsPerFrame) else { return nil }
        formatID = raw.mFormatID
        rate = raw.mSampleRate
        channels = raw.mChannelsPerFrame
        let pcm = raw.mFormatID == kAudioFormatLinearPCM
        bitDepth = pcm && (1...64).contains(raw.mBitsPerChannel) ? raw.mBitsPerChannel : nil
        floatingPoint = pcm && raw.mFormatFlags & kAudioFormatFlagIsFloat != 0
    }

    static func valid(rate: Double) -> Bool { rate.isFinite && (1...100_000_000).contains(rate) }

    static func rateText(_ hz: Double) -> String {
        let value = (hz / 1000).formatted(.number.locale(Locale(identifier: "en_US_POSIX"))
            .grouping(.never).precision(.fractionLength(0...4)))
        return value + " kHz"
    }

    var name: String {
        switch formatID {
        case kAudioFormatLinearPCM: return floatingPoint ? tr("浮点 PCM", "Float PCM") : "PCM"
        case kAudioFormatMPEG4AAC: return "AAC"
        case kAudioFormatMPEG4AAC_HE: return "HE-AAC"
        case kAudioFormatAppleLossless: return "ALAC"
        case kAudioFormatAC3: return "AC-3"
        case kAudioFormat60958AC3: return "IEC 60958 · AC-3"
        case kAudioFormatEnhancedAC3: return "E-AC-3"
        case kAudioFormatFLAC: return "FLAC"
        default:
            let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: formatID >> $0) }
            guard bytes.allSatisfy({ (32...126).contains($0) }) else { return String(format: "0x%08X", formatID) }
            let label = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
            return label.isEmpty ? String(format: "0x%08X", formatID) : label
        }
    }

    var channelText: String {
        switch channels {
        case 1: tr("单声道", "Mono")
        case 2: tr("双声道", "2 channels")
        default: tr("\(channels) 声道", "\(channels) channels")
        }
    }

    var summary: String {
        ([name] + (bitDepth.map { ["\($0) bit"] } ?? []) + [Self.rateText(rate)]).joined(separator: " · ")
    }

    // The link codec is unknown for PCM, even if a speaker advertises LDAC.
    var bluetoothCodec: String? {
        switch formatID {
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE: name
        case 0x73626320, 0x53424320: "SBC"
        case 0x6c646163, 0x4c444143: "LDAC"
        case 0x61707458: "aptX"
        case 0x6c633320, 0x4C433320: "LC3"
        default: nil
        }
    }
}

struct OutputStream: Equatable {
    let physical: SignalFormat?
    let virtual: SignalFormat?
    var available: [String] = []
    var terminal: UInt32?

    var connector: String? {
        switch terminal {
        case kAudioStreamTerminalTypeLine: tr("线路输出", "Line out")
        case kAudioStreamTerminalTypeDigitalAudioInterface: "IEC 60958 · S/PDIF / AES3"
        case kAudioStreamTerminalTypeHeadphones: tr("耳机输出", "Headphone output")
        case kAudioStreamTerminalTypeHDMI: "HDMI"
        case kAudioStreamTerminalTypeDisplayPort: "DisplayPort"
        default: nil
        }
    }

    // Keep each advertised ASBD paired with its own rate interval.
    static func modes(_ ranges: [AudioStreamRangedDescription]) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for range in ranges {
            let bounds = range.mSampleRateRange
            guard let rates = OutputDetails.rates([bounds]).first else { continue }
            var description = range.mFormat
            description.mSampleRate = bounds.mMinimum
            guard let format = SignalFormat(description) else { continue }
            var fields = [format.name, format.channelText]
            if let bits = format.bitDepth { fields.append("\(bits) bit") }
            let label = fields.joined(separator: " · ") + " · " + rates
            if seen.insert(label).inserted { result.append(label) }
        }
        return result
    }
}

struct OutputDetails: Equatable {
    let transport: UInt32?
    let running: Bool?
    let nominalRate: Double?
    let streams: [OutputStream]
    let supportedRates: [String]
    let bufferFrames: UInt32?
    let latencyFrames: UInt32?

    var bluetooth: Bool {
        transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }
    var wired: Bool {
        [kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt,
         kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeHDMI].contains { $0 == transport }
    }
    var codec: String? {
        guard bluetooth, running == true, streams.count == 1 else { return nil }
        return streams.first?.physical?.bluetoothCodec
    }
    static func rates(_ ranges: [AudioValueRange]) -> [String] {
        var seen = Set<String>()
        return ranges.filter {
            SignalFormat.valid(rate: $0.mMinimum) && SignalFormat.valid(rate: $0.mMaximum)
                && $0.mMaximum >= $0.mMinimum
        }.sorted { $0.mMinimum < $1.mMinimum }.compactMap {
            let a = SignalFormat.rateText($0.mMinimum)
            let text = $0.mMinimum == $0.mMaximum ? a : a + " – " + SignalFormat.rateText($0.mMaximum)
            return seen.insert(text).inserted ? text : nil
        }
    }
}

/// Compare only explicit transports. A USB DAC feeding an analog input,
/// AirPlay and virtual or aggregate routes have no one-to-one mapping.
enum SpeakerInput {
    case usb, bluetooth, hdmi, analog, optical

    func isDifferent(from transport: UInt32) -> Bool {
        switch transport {
        case kAudioDeviceTransportTypeUSB: self == .bluetooth || self == .hdmi
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: self != .bluetooth
        case kAudioDeviceTransportTypeHDMI: self == .bluetooth || self == .usb
        default: false
        }
    }
}

extension EdifierSession {
    var reportedInput: SpeakerInput? {
        switch (profile, input) {
        case (_, 1): .bluetooth
        case (_, 2): .usb
        case (.m90, 3): .hdmi
        case (.m90, 4): .optical
        case (.m60, 3), (.m90, 5): .analog
        default: nil
        }
    }
}

extension LuminaInput {
    var reportedInput: SpeakerInput {
        switch self {
        case .bluetooth: .bluetooth
        case .analog: .analog
        case .pc, .usb: .usb
        }
    }
}

private extension AudioProperty {
    func value<T: BitwiseCopyable>(_ zero: T) -> T? {
        var key = address, result = zero
        let length = UInt32(MemoryLayout<T>.size)
        var size = length
        guard AudioObjectGetPropertyData(id, &key, 0, nil, &size, &result) == noErr, size == length else { return nil }
        return result
    }
    var signal: SignalFormat? { value(AudioStreamBasicDescription()).flatMap(SignalFormat.init) }

    func array<T: BitwiseCopyable>(_ zero: T) -> [T] {
        let stride = UInt32(MemoryLayout<T>.stride)
        var key = address, size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &key, 0, nil, &size) == noErr,
              size > 0, size.isMultiple(of: stride), size / stride <= 1024 else { return [] }
        var data = Array(repeating: zero, count: Int(size / stride))
        let status = data.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(id, &key, 0, nil, &size, $0.baseAddress!)
        }
        guard status == noErr, size.isMultiple(of: stride) else { return [] }
        return Array(data.prefix(Int(size / stride)))
    }
}

/// Installs listeners only for the open details page. On stream changes the
/// listener set is replaced, so disconnected device IDs cannot leak into a new route.
@MainActor final class PathReader {
    private var watched: [AudioProperty] = []
    private var observations: [AudioObservation] = []

    func read(_ output: AudioOutput, onChange: @escaping @MainActor () -> Void) -> OutputDetails? {
        let id = output.id
        func current() -> Bool {
            AudioProperty(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice).uint == id &&
            AudioProperty(id, kAudioDevicePropertyDeviceUID).string == output.uid &&
            AudioProperty(id, kAudioDevicePropertyDeviceIsAlive).uint == 1
        }
        guard current() else { return nil }
        let streams = AudioProperty(id, kAudioDevicePropertyStreams, outputScope)
        let rate = AudioProperty(id, kAudioDevicePropertyNominalSampleRate)
        let running = AudioProperty(id, kAudioDevicePropertyDeviceIsRunningSomewhere)
        let buffer = AudioProperty(id, kAudioDevicePropertyBufferFrameSize)
        let latency = AudioProperty(id, kAudioDevicePropertyLatency, outputScope)
        let rates = AudioProperty(id, kAudioDevicePropertyAvailableNominalSampleRates)
        var properties = [streams, rate, running, buffer, latency, rates]
        let formats = (streams.ids ?? []).map { stream -> OutputStream in
            let physical = AudioProperty(stream, kAudioStreamPropertyPhysicalFormat)
            let virtual = AudioProperty(stream, kAudioStreamPropertyVirtualFormat)
            let modes = AudioProperty(stream, kAudioStreamPropertyAvailablePhysicalFormats)
            let terminal = AudioProperty(stream, kAudioStreamPropertyTerminalType)
            properties += [physical, virtual, modes, terminal]
            return OutputStream(physical: physical.signal, virtual: virtual.signal,
                                available: OutputStream.modes(modes.array(AudioStreamRangedDescription())),
                                terminal: terminal.uint)
        }
        if properties != watched {
            watched = properties
            observations = properties.compactMap { AudioObservation($0, update: onChange) }
        }
        let result = OutputDetails(transport: AudioProperty(id, kAudioDevicePropertyTransportType).uint,
                                   running: running.uint.map { $0 != 0 },
                                   nominalRate: rate.value(0.0).flatMap { SignalFormat.valid(rate: $0) ? $0 : nil },
                                   streams: formats, supportedRates: OutputDetails.rates(rates.array(AudioValueRange())),
                                   bufferFrames: buffer.uint, latencyFrames: latency.uint)
        return current() ? result : nil
    }
}
