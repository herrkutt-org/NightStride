import Foundation
@testable import NightStrideKit

actor FakeTransport: HTTPTransport {
    private(set) var requests: [URLRequest] = []
    private var queue: [(Int, String)]

    init(responses: [(Int, String)] = []) { self.queue = responses }

    func enqueue(_ status: Int, _ body: String) { queue.append((status, body)) }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let (status, body) = queue.isEmpty ? (500, "") : queue.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}
