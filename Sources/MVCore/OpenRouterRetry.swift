// Waits and tries again when OpenRouter is busy, so a brief problem does not stop an automatic run.
import Foundation

public enum OpenRouterRetry {
    /// Connection errors that mean the request never reached the server (no internet, no route, the name not found): always safe to try again.
    static let notReached: Set<URLError.Code> = [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff]
    /// Connection errors where the server may or may not have got the request (the line dropped part-way, a timeout): tried again only for requests that cost
    /// nothing or can safely be repeated (`idempotent`), never for an order that is paid for.
    static let uncertain: Set<URLError.Code> = [.networkConnectionLost, .timedOut, .secureConnectionFailed]

    /// `retrying`: the answers worth another try. Paid clip orders pass only 429, which means the order was not accepted.
    /// A brief loss of the internet connection (Wi-Fi dropping for a moment) is waited out too: `networkRetries` tries over about a minute.
    public static func data(for request: URLRequest, session: URLSession = .shared, retrying: Set<Int> = [429, 500, 502, 503, 504], retries: Int = 3, firstWait: Double = 2,
                            idempotent: Bool = false, networkRetries: Int = 4, networkWait: Double = 3) async throws -> (Data, URLResponse) {
        var attempt = 0, lost = 0
        while true {
            let data: Data, response: URLResponse
            do { (data, response) = try await session.data(for: request) }
            catch let e as URLError where lost < networkRetries && (notReached.contains(e.code) || (idempotent && uncertain.contains(e.code))) {
                try await Task.sleep(nanoseconds: UInt64(min(20, networkWait * pow(2, Double(lost))) * 1e9))
                lost += 1; continue
            }
            let http = response as? HTTPURLResponse
            guard let code = http?.statusCode, retrying.contains(code), attempt < retries else { return (data, response) }
            let wait = http?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? firstWait * pow(2, Double(attempt))
            try await Task.sleep(nanoseconds: UInt64(min(max(0, wait), 20) * 1e9))
            attempt += 1
        }
    }
    /// A paid job keeps being checked through these; anything else (a bad key, an unknown job) is reported at once.
    public static func isBriefProblem(status: Int) -> Bool { status == 408 || status == 429 || status >= 500 }
    public static func isBriefProblem(_ error: Error) -> Bool {
        guard let e = error as? URLError else { return false }
        return e.code != .cancelled && e.code != .badURL && e.code != .unsupportedURL
    }
    public static let busyMessage = "OpenRouter is very busy right now. Please try again in a few minutes."
}
