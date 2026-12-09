import Foundation
@testable import NightStrideKit

actor FakeTransport: HTTPTransport {
    private(set) var requests: [URLRequest] = []
    private var queue: [(Int, String)]

    private let delay: Duration?

    /// `delay` holds every response for that long, so concurrent callers overlap in flight.
    init(responses: [(Int, String)] = [], delay: Duration? = nil) {
        self.queue = responses
        self.delay = delay
    }

    func enqueue(_ status: Int, _ body: String) { queue.append((status, body)) }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        if let delay { try await Task.sleep(for: delay) }
        let (status, body) = queue.isEmpty ? (500, "") : queue.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}
