import XCTest
@testable import MVCore

/// "Report a problem" posts plain JSON to the author's relay: no key, only the typed text and (optionally) the app, macOS and Mac details.
final class ReportSenderTests: XCTestCase {
    final class Stub: URLProtocol {
        nonisolated(unsafe) static var status = 200
        nonisolated(unsafe) static var body = #"{"ok":true}"#
        nonisolated(unsafe) static var failure: URLError.Code?
        nonisolated(unsafe) static var last: URLRequest?
        nonisolated(unsafe) static var lastBody: Data?
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            Stub.last = request
            if let s = request.httpBodyStream { s.open(); var d = Data(); var buf = [UInt8](repeating: 0, count: 4096); while s.hasBytesAvailable { let n = s.read(&buf, maxLength: 4096); if n <= 0 { break }; d.append(buf, count: n) }; Stub.lastBody = d }
            if let f = Stub.failure { client?.urlProtocol(self, didFailWithError: URLError(f)); return }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Stub.status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(Stub.body.utf8)); client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }
    private func session() -> URLSession { let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [Stub.self]; return URLSession(configuration: c) }
    private let url = URL(string: "https://n8n.example.com/webhook/x")!
    private func reset() { Stub.status = 200; Stub.body = #"{"ok":true}"#; Stub.failure = nil; Stub.last = nil; Stub.lastBody = nil }

    func testPayloadHoldsOnlyTheTextAndTheOptionalDetails() {
        let with = ReportSender.payload(text: "It broke", screen: "Pictures", technical: ["version": "2.0.14", "macos": "15.1", "mac": "Mac14,2, 16 GB"])
        XCTAssertEqual(Set(with.keys), ["text", "hp", "version", "macos", "mac", "screen"]); XCTAssertEqual(with["hp"], "")
        let without = ReportSender.payload(text: "It broke", screen: "Pictures", technical: nil)
        XCTAssertEqual(Set(without.keys), ["text", "hp"])
        XCTAssertEqual(ReportSender.payload(text: String(repeating: "x", count: 20000), screen: "", technical: nil)["text"]?.count, 8000)
    }
    func testSendsPlainJsonAndReportsSuccess() async throws {
        reset()
        let r = await ReportSender.send(["text": "It broke", "hp": ""], to: url, session: session())
        XCTAssertEqual(r, .sent)
        XCTAssertEqual(Stub.last?.httpMethod, "POST"); XCTAssertEqual(Stub.last?.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertNil(Stub.last?.value(forHTTPHeaderField: "Authorization"), "no key or password is ever sent")
        let sent = try JSONSerialization.jsonObject(with: XCTUnwrap(Stub.lastBody)) as? [String: String]
        XCTAssertEqual(sent?["text"], "It broke")
    }
    func testEveryOutcomeHasPlainWords() async {
        reset(); Stub.status = 429; var r = await ReportSender.send(["text": "x"], to: url, session: session()); XCTAssertEqual(r, .tooMany)
        reset(); Stub.status = 400; r = await ReportSender.send(["text": "x"], to: url, session: session()); XCTAssertEqual(r, .refused)
        reset(); Stub.status = 502; r = await ReportSender.send(["text": "x"], to: url, session: session()); XCTAssertEqual(r, .failed)
        reset(); Stub.body = #"{"ok":false}"#; r = await ReportSender.send(["text": "x"], to: url, session: session()); XCTAssertEqual(r, .failed, "a 200 that is not ok is not a success")
        reset(); Stub.body = #"{"ok":false,"error":"too-many"}"#; r = await ReportSender.send(["text": "x"], to: url, session: session()); XCTAssertEqual(r, .tooMany, "Google Apps Script reports limits inside a 200 reply")
        reset(); Stub.body = #"{"ok":false,"error":"too-big"}"#; r = await ReportSender.send(["text": "x"], to: url, session: session()); XCTAssertEqual(r, .refused)
        reset(); Stub.body = #"{"ok":false,"error":"server"}"#; r = await ReportSender.send(["text": "x"], to: url, session: session()); XCTAssertEqual(r, .failed)
        r = await ReportSender.send(["text": "x"], to: nil, session: session()); XCTAssertEqual(r, .notSetUp)
        for o: ReportSender.Outcome in [.notSetUp, .offline, .tooMany, .refused, .failed] { XCTAssertFalse((ReportSender.message(for: o) ?? "").isEmpty) }
        XCTAssertNil(ReportSender.message(for: .sent))
    }
    func testOfflineIsWaitedOutThenSaidPlainly() async {
        reset(); Stub.failure = .notConnectedToInternet
        let r = await ReportSender.send(["text": "x"], to: url, session: session(), networkWait: 0.01)
        XCTAssertEqual(r, .offline); XCTAssertTrue(ReportSender.message(for: r)?.contains("internet connection") == true)
    }
    func testADroppedLineIsNotRetriedSoNoReportIsSentTwice() async {
        reset(); Stub.failure = .networkConnectionLost
        let r = await ReportSender.send(["text": "x"], to: url, session: session(), networkWait: 0.01)
        XCTAssertEqual(r, .offline)
    }
}
