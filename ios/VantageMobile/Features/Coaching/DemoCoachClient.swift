import Foundation
import VantageKit

/// Only a local Debug simulator can opt into the Mac's existing, authenticated session coach.
/// The launch helper writes a session for a disposable library. The Mac answers with the ChatGPT
/// plan its Codex CLI is signed in with; no API key or ChatGPT credential reaches the app.
struct DemoCoachClient: Decodable {
    /// The one source the demo shows as generated: ChatGPT through the Mac's Codex sign-in.
    static let planSource = "codex"
    static let planAuthor = "ChatGPT plan · Codex"

    let port: UInt16
    let session: String

    static var configured: Self? {
        #if DEBUG && targetEnvironment(simulator)
        let file = URL.applicationSupportDirectory.appending(path: "VantageDemoCoach/session.json")
        guard let data = try? Data(contentsOf: file),
              let config = try? JSONDecoder().decode(Self.self, from: data),
              config.port > 0, !config.session.isEmpty else { return nil }
        return config
        #else
        return nil
        #endif
    }

    struct Reply: Decodable {
        let source: String
        let answer: String
        let evidenceIds: [String]
    }

    func ask(_ question: String, stats: GameStats, focus: CoachingFocus, synthetic: Bool,
             configuration: URLSessionConfiguration = .ephemeral) async throws -> Reply {
        let encoded = try GameStats.encoder.encode(stats)
        guard var measurements = try JSONSerialization.jsonObject(with: encoded) as? [String: Any],
              let url = URL(string: "http://127.0.0.1:\(port)/api/chat") else { throw URLError(.badURL) }
        measurements["synthetic"] = synthetic
        // The Mac gives ChatGPT 45 seconds before it answers with the session guide.
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("vantage_session_\(port)=\(session)", forHTTPHeaderField: "Cookie")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "message": question, "stats": measurements, "focus": focus.rawValue, "use_ai": true
        ])
        configuration.httpShouldSetCookies = false
        let transport = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { transport.finishTasksAndInvalidate() }
        let (data, response) = try await transport.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Reply.self, from: data)
    }

    /// Keeps the session cookie on loopback: a redirect is answered as it stands, never followed.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        // swiftlint:disable unneeded_escaping - URLSessionTaskDelegate declares the handler escaping
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
        // swiftlint:enable unneeded_escaping
    }
}
