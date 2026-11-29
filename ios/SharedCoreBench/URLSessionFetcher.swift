import Foundation

enum FetchResult: Equatable {
    case response(status: Int, body: Data)
    case networkError(reason: String)
}

struct URLSessionFetcher {
    let session: URLSession

    func fetch(_ request: FetchRequest) async -> FetchResult {
        // The core builds every URL, always http(s): a malformed one is a core bug, as it is for OkHttp's
        // `url()`, and an http(s) load always answers with an HTTPURLResponse.
        let url = URL(string: request.url)!
        do {
            let (body, response) = try await session.data(from: url)
            // swiftlint:disable:next force_cast
            return .response(status: (response as! HTTPURLResponse).statusCode, body: body)
        } catch {
            return .networkError(reason: String(describing: error))
        }
    }
}
