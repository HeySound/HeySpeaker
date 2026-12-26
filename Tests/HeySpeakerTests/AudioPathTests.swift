import Foundation
import CoreAudio
import Testing
@testable import HeySpeaker

struct AudioPathTests {
    private func format(_ codec: UInt32 = kAudioFormatLinearPCM, bits: UInt32 = 24,
                        rate: Double = 44100, channels: UInt32 = 2, flags: UInt32 = 0) -> SignalFormat? {
        SignalFormat(AudioStreamBasicDescription(mSampleRate: rate, mFormatID: codec, mFormatFlags: flags,
            mBytesPerPacket: 0, mFramesPerPacket: 0, mBytesPerFrame: 0,
            mChannelsPerFrame: channels, mBitsPerChannel: bits, mReserved: 0))
    }

    private func details(_ physical: SignalFormat?, transport: UInt32 = kAudioDeviceTransportTypeBluetooth,
                         running: Bool = true, streams: Int = 1) -> OutputDetails {
        let stream = OutputStream(physical: physical, virtual: format(kAudioFormatMPEG4AAC))
        return OutputDetails(transport: transport, running: running, nominalRate: 48000,
                             streams: Array(repeating: stream, count: streams),
                             supportedRates: [], bufferFrames: nil, latencyFrames: nil)
    }

    @Test func pcmAndFloatDoNotInventSourceDepth() {
        #expect(format()?.summary == "PCM · 24 bit · 44.1 kHz")
        #expect(format(bits: 32, flags: kAudioFormatFlagIsFloat)?.floatingPoint == true)
        #expect(format(bits: 0)?.bitDepth == nil)
        #expect(format(kAudioFormatFLAC)?.bitDepth == nil)
        #expect(format(0x55534220)?.name == "USB")
        #expect(format(0xf2ff0000)?.name == "0xF2FF0000")
        #expect(format(kAudioFormatEnhancedAC3)?.name == "E-AC-3")
    }

    @Test func rejectInvalidDescriptionsAndRanges() {
        #expect(format(0) == nil)
        #expect(format(channels: 0) == nil)
        for n in [Double.infinity, .nan, -1, 0] { #expect(format(rate: n) == nil) }
        let rates = OutputDetails.rates([.init(mMinimum: 48000, mMaximum: 96000),
                                         .init(mMinimum: 44100, mMaximum: 44100),
                                         .init(mMinimum: 44100, mMaximum: 44100),
                                         .init(mMinimum: 96000, mMaximum: 0),
                                         .init(mMinimum: 48000, mMaximum: .infinity)])
        #expect(rates == ["44.1 kHz", "48 kHz – 96 kHz"])
    }

    @Test func driverModesStayPairedWithTheirActualSampleRateRange() {
        func range(_ bits: UInt32, _ rate: Double) -> AudioStreamRangedDescription {
            var asbd = AudioStreamBasicDescription()
            asbd.mFormatID = kAudioFormatLinearPCM
            asbd.mBitsPerChannel = bits
            asbd.mChannelsPerFrame = 2
            return .init(mFormat: asbd, mSampleRateRange: .init(mMinimum: rate, mMaximum: rate))
        }
        let modes = OutputStream.modes([range(24, 48000), range(16, 96000), range(16, 96000), range(16, .nan)])
        #expect(modes.count == 2)
        #expect(modes[0].contains("24 bit · 48 kHz"))
        #expect(modes[1].contains("16 bit · 96 kHz"))
        #expect(!modes.joined().contains("24 bit · 96 kHz"))
    }

    @Test func onlyExplicitRunningWirelessPhysicalFormatReportsCodec() {
        let aac = format(kAudioFormatMPEG4AAC)
        #expect(details(aac).codec == "AAC")
        #expect(details(format(0x73626320)).codec == "SBC")
        #expect(details(format(0x4c444143)).codec == "LDAC")
        #expect(details(format()).codec == nil)
        #expect(details(nil).codec == nil)
        #expect(details(aac, transport: kAudioDeviceTransportTypeUSB).codec == nil)
        #expect(details(aac, running: false).codec == nil)
        #expect(details(aac, streams: 2).codec == nil)
        #expect(details(format(), transport: kAudioDeviceTransportTypeUSB).wired)
        #expect(!details(aac).wired)
    }

    @Test func digitalTerminalDoesNotAssumeOpticalOrCoax() {
        let stream = OutputStream(physical: format(), virtual: nil, terminal: kAudioStreamTerminalTypeDigitalAudioInterface)
        #expect(stream.connector?.contains("60958") == true)
        #expect(OutputStream(physical: nil, virtual: nil, terminal: 0).connector == nil)
    }

    @Test func checksOnlyDirectConnections() {
        #expect(SpeakerInput.usb.isDifferent(from: kAudioDeviceTransportTypeBluetooth))
        #expect(SpeakerInput.bluetooth.isDifferent(from: kAudioDeviceTransportTypeUSB))
        #expect(!SpeakerInput.analog.isDifferent(from: kAudioDeviceTransportTypeUSB))
        #expect(!SpeakerInput.optical.isDifferent(from: kAudioDeviceTransportTypeAggregate))
        #expect(!LuminaInput.pc.reportedInput.isDifferent(from: kAudioDeviceTransportTypeUSB))
    }

    @MainActor @Test func pageFollowsDeviceAndClosesListeners() throws {
        let session = SpeakerSession(demo: true)
        #expect(session.path.output == nil)
        session.page = .audioPath
        let old = try #require(session.audio.current)
        #expect(session.path.output == old)
        session.path.save("DAC", for: old.uid)
        session.audio.select(session.audio.outputs[1])
        #expect(session.path.output == session.audio.current)
        #expect(session.path.note.isEmpty)
        #expect(session.path.cables.isEmpty)
        session.path.save("stale", for: old.uid)
        #expect(session.path.note.isEmpty)
        session.page = .home
        #expect(session.path.output == nil)
        #expect(session.path.details == nil)
        #expect(session.path.endpoint == nil)
        session.audio.select(old)
        #expect(session.path.output == nil)
    }

    @MainActor @Test func speakerControlIsRetainedOnlyWhileInsideDetails() {
        let session = SpeakerSession(demo: true)
        let source = session.audio.current
        session.page = .edifier
        session.page = .audioPath
        #expect(session.pathOrigin == .edifier)
        #expect(session.edifier.session?.input == 2)
        session.page = session.pathOrigin
        #expect(session.edifier.active)
        session.page = .audioPath
        session.page = .home
        #expect(!session.edifier.active)
        #expect(session.audio.current == source)
        #expect(session.path.details == nil)
    }

    @MainActor @Test func notesAreBoundedAndKeyedByLocalOutput() throws {
        let suite = "HeySpeaker.Tests." + UUID().uuidString
        let storage = try #require(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let subject = AudioPathModel(demo: false, preferences: storage)
        let first = AudioOutput(id: 0, name: "Test", connection: "USB", isSpeaker: true, uid: "test-a")
        let second = AudioOutput(id: 0, name: "Test", connection: "USB", isSpeaker: true, uid: "test-b")
        subject.open(first)
        subject.save(String(repeating: "A", count: 130), for: first.uid)
        #expect(subject.note.count == 120)
        subject.save("  DAC\nUSB  ", for: first.uid)
        subject.open(second)
        #expect(subject.note.isEmpty)
        subject.open(first)
        #expect(subject.note == "DAC USB")
        let keys = try #require(storage.persistentDomain(forName: suite)).keys
        #expect(!keys.contains { $0.contains(first.uid) })
        subject.save("", for: first.uid)
        subject.open(first)
        #expect(subject.note.isEmpty)
        subject.close()
    }

    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SPEAKER_LOCAL_READ"] == "1"))
    func readOnlyMacSmoke() throws {
        let backend = AudioHAL()
        let original = try #require(backend.defaultID)
        let output = try #require(backend.outputs()?.first { $0.id == original })
        let path = AudioPathModel(demo: false, preferences: nil)
        for _ in 0..<10 {
            path.open(output)
            path.refresh()
            let report = try #require(path.details)
            #expect(report.nominalRate != nil)
            #expect(report.streams.contains { $0.physical != nil || $0.virtual != nil })
            path.close()
        }
        let eventSource = CableEvents {}
        #expect(eventSource != nil)
        print("Read-only HAL passed. E-markers available:", CableMarker.connected().count)
        #expect(backend.defaultID == original)
    }
}
