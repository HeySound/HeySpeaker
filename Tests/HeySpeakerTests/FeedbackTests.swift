// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import HeySpeaker

@MainActor
struct FeedbackTests {
    private let stopped = SpeakerRecord(model: .audio, results: ["connection":"stopped"], checked: .distantPast)
    private let m60 = SpeakerRecord(model: .m60, results: ["connection":"passed", "lighting":"skipped", "input":"restoreFailed"],
                                    checked: Date(timeIntervalSince1970: 12345))

    @Test func reportAndDraftUseOnlyWhitelistedFields() throws {
        let report = try #require(SpeakerReport(m60))
        let data = try report.encoded()
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["schema", "product", "version", "helper", "model", "results"])
        #expect(object["product"] as? String == "heyspeaker")
        #expect(object["schema"] as? Int == 1)
        #expect(object["version"] as? String == "0.3")
        #expect(object["helper"] as? String == "1.0")
        #expect(object["model"] as? String == "EDIFIER M60")
        #expect(object["results"] as? [String:String] == m60.results)
        #expect(SpeakerReport.helperURL.absoluteString == "https://github.com/abaichuan1017/HeyBuds/releases/download/v2.0/HeySoundHelper-arm64.dmg")
        let request = try FeedbackService.request(report)
        #expect(request.url?.absoluteString == "https://heysound-feedback.heysound.workers.dev/v1/feedback")
        #expect(request.httpMethod == "POST")
        #expect(request.httpBody == data)
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        for publicIssue in [true,false] {
            let url = try report.draft(publicIssue: publicIssue)
            let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            #expect(parts.scheme == (publicIssue ? "https" : "mailto"))
            #expect(parts.host == (publicIssue ? "github.com" : nil))
            #expect(parts.path == (publicIssue ? "/HeySound/HeySpeaker/issues/new" : ""))
            #expect(parts.queryItems?.first { $0.name == "body" }?.value?.contains(String(decoding: data, as: UTF8.self)) == true)
        }
    }

    @Test func keepsDistinctModelCapabilitiesAndOutcomes() throws {
        for model in [CheckedSpeaker.audio, .m60, .m90, .lumina] {
            for result in ["passed","failed","skipped","stopped","restoreFailed"] {
                var fields = ["connection":"passed"]
                for key in model.features { fields[key] = result }
                let report = try #require(SpeakerReport(.init(model: model, results: fields, checked: Date())))
                #expect(report.model == model.rawValue)
                #expect(report.results == fields)
            }
        }
        #expect(SpeakerReport(stopped)?.results == ["connection":"stopped"])
    }

    @Test func invalidOrMissingHistoryNeverSends() async throws {
        let invalid: [[String:String]] = [
            [:], ["connection":"skipped"], ["connection":"restoreFailed"], ["connection":"passed", "name":"passed"],
            ["connection":"failed", "input":"passed"], ["connection":"passed", "lighting":"passed"],
            ["connection":"passed", "input":"private"], ["connection":"passed", "volume":"passed"]
        ]
        for records in [[], invalid.map({ SpeakerRecord(model: .m90, results: $0, checked: Date()) })] {
            let model = SpeakerFeedback(history: records) { _ in Issue.record("Unexpected submission"); return .sent }
            #expect(model.selected == nil)
            #expect(!model.canSend)
            await model.submit(try #require(SpeakerReport(stopped)))
        }
    }

    @Test func manualSendKeepsLocalHistoryAndRejectsStalePreview() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try stopped.save(in: folder)
        try m60.save(in: folder)
        let history = SpeakerRecord.history(in: folder)
        var attempts = 0
        let model = SpeakerFeedback(history: history) { report in
            attempts += 1
            if attempts == 1 { throw URLError(.timedOut) }
            if attempts == 2 { throw FeedbackService.Problem.throttled }
            return attempts == 3 ? .duplicate : .sent
        }
        let preview = try #require(model.selected?.report)
        #expect(attempts == 0)
        model.select(1)
        await model.submit(preview)
        #expect(attempts == 0)
        model.select(0)
        await model.submit(preview)
        #expect(model.state == .failed)
        #expect(SpeakerRecord.history(in: folder) == history)
        await model.submit(preview)
        #expect(model.state == .throttled)
        await model.submit(preview)
        #expect(model.state == .duplicate)
        await model.submit(preview)
        #expect(attempts == 3)
        model.select(1)
        #expect(model.state == .ready)
        await model.submit(try #require(model.selected?.report))
        #expect(model.state == .sent)
        #expect(!model.canSend)
        #expect(SpeakerRecord.history(in: folder) == history)
    }

    @Test func acceptedResponsesAreBoundToTheirHTTPStatus() throws {
        let received = Data(#"{"status":"received"}"#.utf8)
        let duplicate = Data(#"{"status":"duplicate"}"#.utf8)
        #expect(try FeedbackService.response(status: 201, data: received) == .sent)
        #expect(try FeedbackService.response(status: 200, data: duplicate) == .duplicate)
        #expect(throws: FeedbackService.Problem.throttled) { try FeedbackService.response(status: 429, data: Data()) }
        for status in [200, 202, 302, 307, 400, 401, 403, 422, 500, 503] {
            #expect(throws: FeedbackService.Problem.declined) { try FeedbackService.response(status: status, data: received) }
        }
        for data in [duplicate, Data(), Data(repeating: 32, count: 257), Data(#"{"status":"received","error":"x"}"#.utf8)] {
            #expect(throws: FeedbackService.Problem.declined) { try FeedbackService.response(status: 201, data: data) }
        }
    }

    @Test func helperFileFormatAndLeaseHandoff() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            let lease = try #require(SpeakerLease(in: folder))
            try withExtendedLifetime(lease) {
                #expect(SpeakerLease(in: folder) == nil)
                let json = #"[{"model":"EDIFIER M90","results":{"connection":"passed","input":"failed"},"checked":12345,"notes":"private"}]"#
                try Data(json.utf8).write(to: folder.appendingPathComponent("speaker-v1.json"))
            }
        }
        let lease = try #require(SpeakerLease(in: folder))
        try withExtendedLifetime(lease) {
            let record = try #require(SpeakerRecord.history(in: folder).first)
            let report = try #require(SpeakerReport(record))
            #expect(report.results == ["connection":"passed", "input":"failed"])
            let text = String(decoding: try report.encoded(), as: UTF8.self)
            #expect(!text.contains("private"))
            #expect(!text.contains("12345"))
        }
    }
}
