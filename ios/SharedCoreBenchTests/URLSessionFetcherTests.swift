import Foundation
import Testing
@testable import SharedCoreBench

struct URLSessionFetcherTests {
    private let server = StubServer()

    @Test func aRequestsUrlReachesTheServerAndItsStatusAndBodyComeBack() async {
        server.reply(.response(status: 200, body: #"{"products":[]}"#))
        let url = server.url("/products?limit=30&skip=0")

        let result = await URLSessionFetcher(session: server.session).fetch(FetchRequest(requestId: 1, url: url))

        #expect(result == .response(status: 200, body: Data(#"{"products":[]}"#.utf8)))
        #expect(server.requestedURLs == [url])
    }

    @Test func aServerErrorComesBackAsItsStatusAndBody() async {
        server.reply(.response(status: 500, body: "upstream down"))

        let result = await fetch("/products")

        #expect(result == .response(status: 500, body: Data("upstream down".utf8)))
    }

    @Test func aTransportErrorComesBackAsANetworkErrorNamingIt() async {
        server.reply(.failure(.notConnectedToInternet))

        let result = await fetch("/products")

        guard case let .networkError(reason) = result else {
            Issue.record("expected a network error, got \(result)")
            return
        }
        #expect(reason.contains("Code=-1009"), "reason: \(reason)")
    }

    private func fetch(_ path: String) async -> FetchResult {
        await URLSessionFetcher(session: server.session).fetch(FetchRequest(requestId: 1, url: server.url(path)))
    }
}
