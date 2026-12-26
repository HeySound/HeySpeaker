import Foundation
import Testing
@testable import HeySpeaker

struct SpeakerPathTests {
    private func reply(_ opcode: UInt8, _ payload: [UInt8], header: UInt8 = 0xbb) -> Data {
        let bytes: [UInt8] = [header, 0xec, opcode, 0, UInt8(payload.count)] + payload
        return Data(bytes + [bytes.reduce(0, &+)])
    }

    private func started(_ profile: EdifierProfile, input: UInt8 = 1, version: [UInt8]? = nil) -> EdifierSession {
        var session = EdifierSession(profile: profile)
        _ = session.read(.input)
        _ = session.receive(reply(0x61, [profile.group, input]))
        _ = session.read(.firmware)
        _ = session.receive(reply(0xc6, version ?? (profile == .m60 ? [2,4,1] : [2,5,1])))
        return session
    }

    @Test func modelAndFirmwarePrerequisites() {
        var fresh = EdifierSession(profile: .m60)
        #expect(fresh.read(.firmware) == nil)
        #expect(fresh.read(.decoder) == nil)
        #expect(fresh.read(.m60Preference) == nil)
        #expect(fresh.read(.m90Preference) == nil)
        for profile in EdifierProfile.allCases {
            var updated = started(profile, version: [9, 0, 1])
            #expect(updated.firmware == "9.0.1")
            #expect(updated.nextDetail == nil)
            #expect(updated.read(.decoder) == nil)
            #expect(updated.read(.m60Preference) == nil)
            #expect(updated.read(.m90Preference) == nil)
            #expect(updated.input == 1)
        }
    }

    @Test func m60RequiresFreshQueriesIgnoresAcksAndCorruptFrames() {
        var s = started(.m60)
        #expect(s.firmware == "2.4.1")
        #expect(s.read(.m60Preference) == nil)
        #expect(s.read(.decoder) == Data([0xaa,0xec,0x68,0,0,0xfe]))
        #expect(s.receive(reply(0x68, [4], header: 0xcc)) == nil)
        #expect(s.receive(reply(0x68, [4,5])) == nil)
        #expect(s.receive(reply(0x68, [0xaa])) == nil)
        let valid = reply(0x68, [4])
        for i in valid.indices {
            var invalid = valid
            invalid[i] ^= 1
            #expect(s.receive(invalid) == nil)
            #expect(s.receive(valid.prefix(i)) == nil)
        }
        #expect(s.receive(valid) == .read)
        #expect(s.decoderLabel?.contains("Hi-Res") == true)
        #expect(s.read(.m90Preference) == nil)
        #expect(s.read(.m60Preference) == Data([0xaa,0xec,0x48,0,0,0xde]))
        #expect(s.receive(reply(0x91, [14,1])) == nil)
        #expect(s.receive(reply(0x48, [3])) == nil)
        #expect(s.receive(reply(0x48, [2])) == .read)
        #expect(s.preferenceLabel == "96 kHz")
        #expect(s.nextDetail == nil)
        #expect(s.read(.input) != nil)
        #expect(s.preference == nil)
        #expect(s.decoder == nil)
        #expect(s.firmware == nil)
    }

    @Test func m90FeatureIndexAndCodecAreModelSpecific() {
        var s = started(.m90)
        #expect(s.firmware == "2.5.1")
        #expect(s.read(.decoder) != nil)
        #expect(s.receive(reply(0x68, [0])) == .read)
        #expect(s.decoderLabel?.contains("SBC") == false)
        #expect(s.read(.m60Preference) == nil)
        #expect(s.read(.m90Preference) == Data([0xaa,0xec,0x91,0,0,0x27]))
        #expect(s.receive(reply(0x91, [1])) == nil)
        #expect(s.receive(reply(0x91, [13,1])) == nil)
        #expect(s.receive(reply(0x91, [14,0xff])) == nil)
        #expect(s.receive(Data([0xbb,0xec,0x91,0,2,0x0e,1,0x49])) == .read)
        #expect(s.preferenceLabel == "44.1 / 48 kHz")
        #expect(!s.busy)
    }

    @Test func analogOrStaleFlagNeverClaimsResolution() {
        for (profile,input,flag) in [(EdifierProfile.m60,UInt8(3),UInt8(5)),(.m60,1,5),(.m60,2,4),
                                     (.m90,3,9),(.m90,1,4)] {
            var s = started(profile, input: input)
            _ = s.read(.decoder)
            #expect(s.receive(reply(0x68, [flag])) == .read)
            #expect(s.decoderLabel == tr("未确认", "Unconfirmed"))
        }
        #expect(started(.m60, input: 3).reportedInput == .analog)
        #expect(started(.m90, input: 3).reportedInput == .hdmi)
        #expect(started(.m90, input: 4).reportedInput == .optical)
    }

    @Test func optionalTimeoutDoesNotConfirmOrBlockFutureWrites() {
        var s = started(.m60)
        _ = s.read(.decoder)
        #expect(s.change(.input(2)) == nil)
        s.stopDetails()
        #expect(!s.busy)
        #expect(s.receive(reply(0x68,[4])) == nil)
        #expect(s.change(.input(2)) != nil)
        #expect(s.read(.firmware) == nil)
        _ = s.read(.input)
        s.stopDetails()
        #expect(s.busy)
        #expect(s.receive(reply(0x61,[15,2])) == .confirmed)
        #expect(s.reportedInput == .usb)
    }
}
