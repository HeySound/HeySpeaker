import Foundation
import Testing
@testable import HeySpeaker

struct SetupTests {
    @Test func summariesAreLocalAndValidated() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let record = SpeakerRecord(model: .m60, results: ["connection":"passed","lighting":"passed","input":"restoreFailed"], checked: Date(timeIntervalSince1970: 1))
        try record.save(in: directory)
        #expect(SpeakerRecord.history(in: directory) == [record])
        #expect(!SpeakerRecord(model: .m90, results: record.results, checked: Date()).valid)
        #expect(!SpeakerRecord(model: .audio, results: ["connection":"failed","volume":"passed"], checked: Date()).valid)
        #expect(!SpeakerRecord(model: .audio, results: ["connection":"passed","name":"private"], checked: Date()).valid)
    }

    @Test func exclusiveControl() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let lease = try #require(SpeakerLease(in: directory))
        withExtendedLifetime(lease) {
            #expect(SpeakerLease(in: directory) == nil)
        }
    }
}
