import CoreAudio
import CryptoKit
import Combine
import Foundation

@MainActor final class AudioPathModel: ObservableObject {
    @Published private(set) var details: OutputDetails?
    @Published private(set) var endpoint: USBEndpoint?
    @Published private(set) var cables: [CableMarker] = []
    @Published private(set) var note = ""
    private(set) var output: AudioOutput?
    private let preferences: UserDefaults?
    private let demo: Bool
    private var reader: PathReader?
    private var cableEvents: CableEvents?
    private var reload: Task<Void, Never>?
    private var cableReload: Task<Void, Never>?

    init(demo: Bool, preferences: UserDefaults? = .standard) {
        self.demo = demo
        self.preferences = demo ? nil : preferences
    }

    func open(_ current: AudioOutput?) {
        close()
        guard let current else { return }
        output = current
        if !current.uid.isEmpty {
            note = preferences?.string(forKey: Self.key(current.uid)) ?? ""
        }
        if !demo { reader = PathReader() }
        refresh()
    }

    func close() {
        reload?.cancel()
        cableReload?.cancel()
        cableEvents = nil
        reader = nil
        output = nil
        details = nil
        endpoint = nil
        cables = []
        note = ""
    }

    private static func key(_ uid: String) -> String {
        "audioPathNote." + Data(SHA256.hash(data: Data(uid.utf8))).base64EncodedString()
    }

    func save(_ text: String, for uid: String) {
        guard uid == output?.uid, !uid.isEmpty else { return }
        let cleaned = text.components(separatedBy: .controlCharacters).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        note = String(cleaned.unicodeScalars.prefix(480)).prefix(120).description
        if note.isEmpty { preferences?.removeObject(forKey: Self.key(uid)) }
        else { preferences?.set(note, forKey: Self.key(uid)) }
    }

    func refresh() {
        guard let output else { return }
        if demo {
            #if DEBUG
            let format = SignalFormat(AudioStreamBasicDescription(mSampleRate: 96000, mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsSignedInteger, mBytesPerPacket: 6, mFramesPerPacket: 1,
                mBytesPerFrame: 6, mChannelsPerFrame: 2, mBitsPerChannel: 24, mReserved: 0))
            let wired = output.connection == "USB"
            details = OutputDetails(transport: wired ? kAudioDeviceTransportTypeUSB : kAudioDeviceTransportTypeBuiltIn,
                                    running: true, nominalRate: 96000,
                                    streams: [OutputStream(physical: format, virtual: nil)],
                                    supportedRates: ["44.1 kHz", "48 kHz", "96 kHz"], bufferFrames: 256, latencyFrames: 80)
            let words = [UInt32(0x180005ac), 0, 0x720a0000, 0x110a2644].map { value in
                withUnsafeBytes(of: value.littleEndian) { Data($0) }
            }
            endpoint = wired ? USBEndpoint(protocolName: "USB Audio Class 1", port: 1, viaHub: false) : nil
            cables = wired ? [CableMarker(port: 1, words: words)].compactMap { $0 } : []
            #endif
            return
        }
        let watching = cableEvents != nil
        readAudio()
        if watching { readCables() }
    }

    private func readAudio() {
        guard let output, let reader else { return }
        let snapshot = reader.read(output) { [weak self, weak reader] in
            guard let self, let reader, self.reader === reader else { return }
            reload?.cancel()
            reload = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
                self?.readAudio()
            }
        }
        if snapshot != details { details = snapshot }
        if snapshot?.wired == true {
            if cableEvents == nil {
                cableEvents = CableEvents { [weak self] in self?.scheduleCables() }
                readCables()
            }
        } else {
            cableEvents = nil
            endpoint = nil
            cables = []
        }
    }

    private func scheduleCables() {
        cableReload?.cancel()
        cableReload = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            self?.readCables()
        }
    }

    private func readCables() {
        guard details?.wired == true else { return }
        let usb = details?.transport == kAudioDeviceTransportTypeUSB
            ? output.flatMap { USBEndpoint.lookup($0.uid) } : nil
        if endpoint != usb { endpoint = usb }
        let found = CableMarker.connected().filter { usb?.port == nil || usb?.port == $0.port }
        if found != cables { cables = found }
    }
}
