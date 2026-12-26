// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Combine

/// HeySound Helper schema 1. Rebuild from a validated speaker record, never
/// from the active audio route, the date, a device name or a diagnostic dump.
struct SpeakerReport: Encodable, Equatable, Sendable {
    let schema = 1
    let product = "heyspeaker"
    let version = "0.3"
    let helper = "1.0"
    let model: String
    let results: [String: String]

    init?(_ record: SpeakerRecord) {
        guard record.valid, let connection = record.results["connection"],
              ["passed", "failed", "stopped"].contains(connection) else { return nil }
        model = record.model.rawValue
        results = record.results
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    static let helperURL = URL(string: "https://github.com/abaichuan1017/HeyBuds/releases/download/v2.0/HeySoundHelper-arm64.dmg")!
    static let newIssue = URL(string: "https://github.com/HeySound/HeySpeaker/issues/new")!

    func draft(publicIssue: Bool) throws -> URL {
        let text = String(decoding: try encoded(), as: UTF8.self)
        var parts = URLComponents(string: publicIssue ? Self.newIssue.absoluteString : "mailto:")
        parts?.queryItems = [
            URLQueryItem(name: publicIssue ? "title" : "subject", value: "[HeySpeaker] \(model)"),
            URLQueryItem(name: "body", value: publicIssue ? "\u{60}\u{60}\u{60}json\n\(text)\n\u{60}\u{60}\u{60}" : text)
        ]
        guard let url = parts?.url else { throw URLError(.badURL) }
        return url
    }
}

private final class RejectRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum FeedbackService {
    static let endpoint = URL(string: "https://heysound-feedback.heysound.workers.dev/v1/feedback")!
    enum Outcome { case sent, duplicate }
    enum Problem: Error { case throttled, declined }

    static func response(status: Int, data: Data) throws -> Outcome {
        if status == 429 { throw Problem.throttled }
        guard data.count <= 256, let value = try? JSONDecoder().decode([String:String].self, from: data) else {
            throw Problem.declined
        }
        switch (status, value) {
        case (201, ["status": "received"]): return .sent
        case (200, ["status": "duplicate"]): return .duplicate
        default: throw Problem.declined
        }
    }

    static func request(_ report: SpeakerReport) throws -> URLRequest {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("HeySpeaker", forHTTPHeaderField: "User-Agent")
        request.httpBody = try report.encoded()
        return request
    }

    static func send(_ report: SpeakerReport) async throws -> Outcome {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 24
        let session = URLSession(configuration: configuration, delegate: RejectRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (data, reply) = try await session.data(for: request(report))
        guard let http = reply as? HTTPURLResponse, http.url == endpoint else { throw Problem.declined }
        return try response(status: http.statusCode, data: data)
    }
}

/// The app holds SpeakerLease while running, so Helper can only add new
/// entries between launches. Retain pending submissions across panel closes.
@MainActor final class SpeakerFeedback: ObservableObject {
    enum State: Equatable { case ready, sending, sent, duplicate, throttled, failed }
    struct Entry {
        let checked: Date
        let report: SpeakerReport
    }

    let entries: [Entry]
    @Published private(set) var index = 0
    @Published private var states: [Int: State] = [:]
    private let send: (SpeakerReport) async throws -> FeedbackService.Outcome

    convenience init() {
        self.init(history: SpeakerRecord.history(), send: FeedbackService.send)
    }

    init(history: [SpeakerRecord], send: @escaping (SpeakerReport) async throws -> FeedbackService.Outcome) {
        entries = history.compactMap { record in
            SpeakerReport(record).map { Entry(checked: record.checked, report: $0) }
        }
        self.send = send
    }

    var selected: Entry? { entries.isEmpty ? nil : entries[index] }
    var state: State { states[index] ?? .ready }
    var canSend: Bool { selected != nil && [.ready, .failed, .throttled].contains(state) }

    func select(_ newIndex: Int) {
        guard entries.indices.contains(newIndex), state != .sending else { return }
        index = newIndex
    }

    func submit(_ preview: SpeakerReport) async {
        guard canSend, selected?.report == preview else { return }
        states[index] = .sending
        do {
            let result = try await send(preview)
            states[index] = result == .sent ? .sent : .duplicate
        } catch FeedbackService.Problem.throttled {
            states[index] = .throttled
        } catch {
            states[index] = .failed
        }
    }
}
