import Foundation
import Synchronization

/// Answers a `URLSession`'s requests in-process. Each `StubServer` owns a unique host, so tests running in
/// parallel never see each other's replies.
final class StubServer: Sendable {
    enum Reply {
        case response(status: Int, body: String)
        case failure(URLError.Code)
    }

    let session: URLSession
    private let host = "\(UUID().uuidString.lowercased()).stub"

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: configuration)
    }

    func url(_ path: String) -> String { "https://\(host)\(path)" }

    func reply(_ reply: Reply) {
        StubProtocol.hosts.withLock { $0[host, default: Host()].reply = reply }
    }

    /// The URL of every request that reached this server, in order.
    var requestedURLs: [String] {
        StubProtocol.hosts.withLock { $0[host]?.requested ?? [] }
    }
}

private struct Host {
    var reply: StubServer.Reply?
    var requested: [String] = []
}

private final class StubProtocol: URLProtocol {
    static let hosts = Mutex<[String: Host]>([:])

    override static func canInit(with request: URLRequest) -> Bool { true }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host() else { return }
        let reply = Self.hosts.withLock { hosts in
            hosts[host, default: Host()].requested.append(url.absoluteString)
            return hosts[host]?.reply
        }
        switch reply {
        case let .response(status, body):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
            client?.urlProtocol(self, didReceive: response ?? URLResponse(), cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case let .failure(code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case nil:
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
        }
    }

    override func stopLoading() {}
}
