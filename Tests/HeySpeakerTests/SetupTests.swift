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

    @Test func preserveUnreadableOrInvalidHistoryByteForByte() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let history = directory.appendingPathComponent("speaker-v1.json")
        let next = SpeakerRecord(model: .m60, results: ["connection":"passed","lighting":"passed","input":"skipped"],
                                 checked: Date(timeIntervalSince1970: 44))
        let invalid = SpeakerRecord(model: .m90, results: next.results, checked: next.checked)
        for damaged in [
            Data(), Data("[{".utf8), Data(repeating: 32, count: 65_536),
            try JSONEncoder().encode([next, invalid]),
            try JSONEncoder().encode(Array(repeating: next, count: 21)),
            Data(#"[{"model":"EDIFIER M90","results":{"connection":"passed","input":"skipped"},"checked":42,"extension":1}]"#.utf8),
            Data(#"[{"model":"Future speaker","results":{"connection":"passed"},"checked":42}]"#.utf8)
        ] {
            try damaged.write(to: history)
            #expect(throws: (any Error).self) { try next.save(in: directory) }
            #expect(try Data(contentsOf: history) == damaged)
        }
    }

    @Test func mixedHistoryDisplaysIntactResultsWithoutReplacingUnknownRecords() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let history = directory.appendingPathComponent("speaker-v1.json")
        let data = Data(#"[{"model":"Future speaker","checked":55},{"model":"EDIFIER M90","results":{"connection":"passed","input":"skipped"},"checked":42},null]"#.utf8)
        try data.write(to: history)
        let record = SpeakerRecord(model: .m90, results: ["connection":"passed","input":"skipped"],
                                   checked: Date(timeIntervalSinceReferenceDate: 42))
        #expect(SpeakerRecord.history(in: directory) == [record])
        #expect(throws: (any Error).self) { try record.save(in: directory) }
        #expect(try Data(contentsOf: history) == data)
    }

    @Test func symbolicLinkCannotSupplyOrReplaceASetupRecord() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent("other.json")
        let history = directory.appendingPathComponent("speaker-v1.json")
        let record = SpeakerRecord(model: .audio, results: ["connection":"stopped"], checked: .distantPast)
        let bytes = try JSONEncoder().encode([record])
        try bytes.write(to: target)
        try FileManager.default.createSymbolicLink(at: history, withDestinationURL: target)
        #expect(SpeakerRecord.history(in: directory).isEmpty)
        #expect(throws: (any Error).self) { try record.save(in: directory) }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: history.path) == target.path)
        #expect(try Data(contentsOf: target) == bytes)
    }

    @Test func validHistoryKeepsLatestTwentyChecks() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var expected: [SpeakerRecord] = []
        for index in 0..<23 {
            let record = SpeakerRecord(model: .audio, results: ["connection":"stopped"],
                                       checked: Date(timeIntervalSince1970: TimeInterval(index)))
            try record.save(in: directory)
            expected.insert(record, at: 0)
        }
        #expect(SpeakerRecord.history(in: directory) == Array(expected.prefix(20)))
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
