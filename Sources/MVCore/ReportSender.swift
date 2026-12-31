// "Report a problem": the app sends what the person typed (plus the app version and the type of Mac) as one plain-text JSON post to the author's own relay
// (a Google Apps Script, see relay/apps-script/README.md). The app holds no password or key: the relay's address can only be used to send a report, never to read anything,
// and the relay itself checks, limits and emails it to a fixed address.
import Foundation

public enum ReportSender {
    public enum Outcome: Equatable { case sent, notSetUp, offline, tooMany, refused, failed }

    /// The post's body. `technical` (version, macOS, Mac) is left out when the person unticks the box. `hp` is the hidden bot-trap field: people never fill it in.
    public static func payload(text: String, screen: String, technical: [String: String]?) -> [String: String] {
        var body = ["text": String(text.prefix(8000)), "hp": ""]
        if let t = technical { body.merge(t) { a, _ in a }; body["screen"] = String(screen.prefix(80)) }
        return body
    }

    /// Posts the report. Waits out a brief loss of the internet connection (never one that may have got through, so a report is not sent twice).
    public static func send(_ body: [String: String], to url: URL?, session: URLSession = .shared, networkWait: Double = 3) async -> Outcome {
        guard let url else { return .notSetUp }
        var req = URLRequest(url: url); req.httpMethod = "POST"; req.timeoutInterval = 25
        req.setValue("application/json", forHTTPHeaderField: "Content-Type"); req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return .failed }
        req.httpBody = data
        do {
            let (d, resp) = try await OpenRouterRetry.data(for: req, session: session, retrying: [], networkRetries: 2, networkWait: networkWait)
            switch (resp as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200:
                // Google Apps Script always answers 200 and puts the reason inside the reply, so read it from there.
                let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
                if obj?["ok"] as? Bool == true { return .sent }
                switch obj?["error"] as? String {
                case "too-many": return .tooMany
                case "too-big", "empty", "not-json": return .refused
                default: return .failed
                }
            case 429: return .tooMany
            case 400, 413: return .refused
            default: return .failed
            }
        } catch let e as URLError where OpenRouterRetry.notReached.contains(e.code) || e.code == .networkConnectionLost || e.code == .timedOut {
            return .offline
        } catch { return .failed }
    }

    /// What to tell the person, in plain words (nil when it was sent).
    public static func message(for outcome: Outcome) -> String? {
        switch outcome {
        case .sent: return nil
        case .notSetUp: return "Sending is not set up in this copy of the app."
        case .offline: return "The report could not be sent because the internet connection seems to be off. Check it, then press Send again."
        case .tooMany: return "Too many reports have been sent just now. Please try again in a little while."
        case .refused: return "The report was not accepted. Please make it a little shorter and press Send again."
        case .failed: return "The report could not be sent. Please try again in a little while."
        }
    }
}
