import XCTest
@testable import MVCore

/// A brief loss of the connection must not stop planning, and a paid order must never be sent twice.
final class OpenRouterRetryNetworkTests: XCTestCase {
    final class Stub: URLProtocol {
        nonisolated(unsafe) static var failures: [URLError.Code] = []
        nonisolated(unsafe) static var calls = 0
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            Stub.calls += 1
            if !Stub.failures.isEmpty { client?.urlProtocol(self, didFailWithError: URLError(Stub.failures.removeFirst())); return }
            let r = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed); client?.urlProtocol(self, didLoad: Data("ok".utf8)); client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }
    private func session() -> URLSession { let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [Stub.self]; return URLSession(configuration: c) }
    private let req = URLRequest(url: URL(string: "https://example.com/x")!)

    func testWaitsOutAnOfflineMoment() async throws {
        Stub.failures = [.notConnectedToInternet, .cannotConnectToHost]; Stub.calls = 0
        let (d, _) = try await OpenRouterRetry.data(for: req, session: session(), networkWait: 0.01)
        XCTAssertEqual(String(data: d, encoding: .utf8), "ok"); XCTAssertEqual(Stub.calls, 3)
    }
    func testGivesUpAfterTheRetriesAndSaysSo() async {
        Stub.failures = Array(repeating: .notConnectedToInternet, count: 10); Stub.calls = 0
        do { _ = try await OpenRouterRetry.data(for: req, session: session(), networkRetries: 2, networkWait: 0.01); XCTFail("should throw") }
        catch { XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet); XCTAssertEqual(Stub.calls, 3) }
    }
    func testADroppedLineIsRetriedOnlyWhenRepeatingIsSafe() async throws {
        Stub.failures = [.networkConnectionLost]; Stub.calls = 0
        _ = try await OpenRouterRetry.data(for: req, session: session(), idempotent: true, networkWait: 0.01)
        XCTAssertEqual(Stub.calls, 2)
        Stub.failures = [.networkConnectionLost]; Stub.calls = 0
        do { _ = try await OpenRouterRetry.data(for: req, session: session(), networkWait: 0.01); XCTFail("a paid order must not be sent twice") }
        catch { XCTAssertEqual(Stub.calls, 1) }
    }
}
