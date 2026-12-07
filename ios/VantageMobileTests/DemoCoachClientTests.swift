import Foundation
import VantageKit
import XCTest
@testable import VantageMobile

final class DemoCoachClientTests: XCTestCase {
    func testSampleQuestionUsesLocalSessionAndLabelsProviderAnswer() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DemoCoachProtocol.self]
        let client = DemoCoachClient(port: 9876, session: "test-local-session")
        let reply = try await client.ask("Which rally should I review?", stats: .sample, focus: .review,
                                         synthetic: true, configuration: configuration)
        XCTAssertEqual(reply.source, DemoCoachClient.planSource)
        XCTAssertEqual(reply.evidenceIds, ["coverage"])
    }

    @MainActor
    func testConversationLabelsAPlanAnswerAsChatGPT() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DemoCoachProtocol.self]
        let conversation = CoachConversation()
        await conversation.askMacCoach("Which rally should I review?", stats: .sample, synthetic: true,
                                       report: Coach.report(for: .sample),
                                       client: DemoCoachClient(port: 9876, session: "test-local-session"),
                                       configuration: configuration)
        XCTAssertEqual(conversation.messages.map(\.role), [.player, .coach])
        XCTAssertEqual(conversation.messages.last?.author, DemoCoachClient.planAuthor)
        XCTAssertEqual(conversation.messages.last?.text, "Start with the longest rally.")
        XCTAssertEqual(conversation.messages.last?.evidence, ["coverage"])
    }

    /// An answer from any other provider, such as the OpenAI API, is never shown as the demo's.
    @MainActor
    func testConversationShowsTheGuideForAnswersNotFromThePlan() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [APIReplyProtocol.self]
        let conversation = CoachConversation()
        let report = Coach.report(for: .sample)
        let question = "Which rally should I review?"
        await conversation.askMacCoach(question, stats: .sample, synthetic: true, report: report,
                                       client: DemoCoachClient(port: 9876, session: "test-local-session"),
                                       configuration: configuration)
        let local = try XCTUnwrap(Coach.answer(question, report: report))
        XCTAssertEqual(conversation.messages.last?.author, "Session guide · ChatGPT unavailable")
        XCTAssertEqual(conversation.messages.last?.text, local.answer)
        XCTAssertFalse(conversation.awaitingCoach)
    }

    func testRedirectOffLoopbackIsNotFollowed() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RedirectingProtocol.self]
        let client = DemoCoachClient(port: 9876, session: "test-local-session")
        do {
            _ = try await client.ask("Which rally should I review?", stats: .sample, focus: .review,
                                     synthetic: true, configuration: configuration)
            XCTFail("A redirected request was answered")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .badServerResponse)
        }
    }
}

private final class DemoCoachProtocol: URLProtocol {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
            XCTFail("Missing coach request URL")
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        XCTAssertEqual(url.absoluteString, "http://127.0.0.1:9876/api/chat")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "vantage_session_9876=test-local-session")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let body = Data(#"{"answer":"Start with the longest rally.","evidence_ids":["coverage"],"source":"codex"}"#.utf8)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// A coach that answered from the OpenAI API rather than the ChatGPT plan.
private final class APIReplyProtocol: URLProtocol {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let body = Data(#"{"answer":"An API answer.","evidence_ids":[],"source":"openai"}"#.utf8)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// The loopback coach answering with a redirect elsewhere, which would answer if it were reached.
private final class RedirectingProtocol: URLProtocol {
    static let elsewhere = "https://coach.example.com/api/chat"

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let target = URL(string: Self.elsewhere) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        if url == target {
            XCTFail("Followed a redirect off loopback")
            let body = Data(#"{"answer":"Redirected.","evidence_ids":[],"source":"codex"}"#.utf8)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
            response.map { client?.urlProtocol(self, didReceive: $0, cacheStoragePolicy: .notAllowed) }
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        guard let redirect = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil,
                                             headerFields: ["Location": Self.elsewhere]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: redirect)
        client?.urlProtocol(self, didReceive: redirect, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
