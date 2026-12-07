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
        XCTAssertEqual(reply.source, "openai")
        XCTAssertEqual(reply.evidenceIds, ["coverage"])
    }
}

private final class DemoCoachProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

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
        let body = Data(#"{"answer":"Start with the longest rally.","evidence_ids":["coverage"],"source":"openai"}"#.utf8)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
