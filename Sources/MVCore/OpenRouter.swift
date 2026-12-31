// OpenRouter client for generating 16:9 images with bytedance-seed/seedream-5-5 and checking account credits.
import Foundation

public enum OpenRouter {
    public static let imageModel = "bytedance-seed/seedream-5-5"
    public static let editImageModel = "microsoft/mai-image-2.7-flash"
    public static let removeBgModel = "recraft/remove-background"
    public static let aspectRatio = "16:9"
    public static let quality = "high"

    /// Default estimated cost in USD for one 16:9 2K image from `bytedance-seed/seedream-5-5` ($0.02 base, $0.028 with reference image).
    public static let defaultEstimatedCostPerImage: Double = PictureQuality.high.estimate
    public static let defaultEditCostEstimate: Double = 0.013
    public static let removeBgCostUSD: Double = 0.01

    public struct CreditStatus: Sendable, Equatable {
        public var remainingUSD: Double
        public var totalCreditsUSD: Double?
        public var totalUsageUSD: Double?
        public var remaining: Double { remainingUSD }
        public var totalCredits: Double { totalCreditsUSD ?? remainingUSD }
        public var totalUsage: Double { totalUsageUSD ?? 0 }
        public init(remainingUSD: Double, totalCreditsUSD: Double? = nil, totalUsageUSD: Double? = nil) {
            self.remainingUSD = remainingUSD
            self.totalCreditsUSD = totalCreditsUSD
            self.totalUsageUSD = totalUsageUSD
        }
    }

    public struct GeneratedImage: Sendable {
        public var data: Data
        public var fileExtension: String
        public var costUSD: Double
        public var remainingCreditsUSD: Double?
        public var creditsRemaining: Double? { remainingCreditsUSD }
    }

    public static func formatUSD(_ amount: Double) -> String {
        if amount == 0 { return "$0.00" }
        if amount < 0.01 { return String(format: "$%.4f", amount) }
        if amount < 1.0 { return String(format: "$%.3f", amount) }
        return String(format: "$%.2f", amount)
    }

    public static func formatCredits(_ amount: Double) -> String {
        String(format: "$%.2f", amount)
    }

    /// Queries OpenRouter's `/api/v1/credits` and `/api/v1/key` endpoints to determine remaining credits in USD.
    public static func fetchCredits(apiKey: String) async throws -> CreditStatus {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw MVError("Enter your OpenRouter API key first.") }

        var creditsRemaining: Double? = nil
        var totalCredits: Double? = nil
        var totalUsage: Double? = nil

        // 1) Try GET /api/v1/credits (account-wide total_credits and total_usage)
        if let url = URL(string: "https://openrouter.ai/api/v1/credits") {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 15
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let d = json["data"] as? [String: Any] {
                if let tc = (d["total_credits"] as? NSNumber)?.doubleValue,
                   let tu = (d["total_usage"] as? NSNumber)?.doubleValue {
                    totalCredits = tc
                    totalUsage = tu
                    creditsRemaining = max(0, tc - tu)
                }
            }
        }

        // 2) Also check GET /api/v1/key (key-level limit_remaining and usage, or auth verification)
        if let url = URL(string: "https://openrouter.ai/api/v1/key") {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 15
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
                throw MVError("OpenRouter rejected that API key (HTTP \(http.statusCode)). Check your key in Settings.")
            }
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let d = json["data"] as? [String: Any] {
                if let limRem = (d["limit_remaining"] as? NSNumber)?.doubleValue {
                    if let cur = creditsRemaining {
                        creditsRemaining = min(cur, max(0, limRem))
                    } else {
                        creditsRemaining = max(0, limRem)
                    }
                }
                if totalUsage == nil, let u = (d["usage"] as? NSNumber)?.doubleValue {
                    totalUsage = u
                }
            }
        }

        if let rem = creditsRemaining {
            return CreditStatus(remainingUSD: rem, totalCreditsUSD: totalCredits, totalUsageUSD: totalUsage)
        }
        throw MVError("Connected to OpenRouter, but couldn't read credit balance from this API key.")
    }

    /// Generates a single 16:9 Medium image using `openai/gpt-image-2.5-sunburst` via OpenRouter.
    /// `scene`: the user's own words for this picture; the prompt is checked against it first (the scene wins over any contradiction). nil = no check.
    /// `quality`: High (the default) or Medium. `rule`: an approved rule (how bright) that wins over everything in the prompt check.
    /// OpenRouter refuses (402) when the credit left is below what a request might cost at most, even with some credit still showing.
    public static let creditMessage = "OpenRouter needs more credit before it will do this. It holds back the most a request could cost, so a little credit left (under about $1–2) is not enough. Add credit at openrouter.ai (Credits), then try again. Nothing was charged."

    /// Surgical image edit using `microsoft/mai-image-2.7-flash` (~$0.013/edit, #1 editing family on Artificial Analysis).
    public static func editImage(prompt: String, referenceJPEG: Data, apiKey: String, fallbackCostEstimate: Double = defaultEditCostEstimate) async throws -> GeneratedImage {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw MVError("Enter your OpenRouter API key first to edit images.") }
        var req = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/images")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 180
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://github.com/drawsomerex/music-video-maker", forHTTPHeaderField: "HTTP-Referer")
        req.setValue("Music Video Maker", forHTTPHeaderField: "X-Title")
        let payload: [String: Any] = [
            "model": editImageModel,
            "prompt": prompt,
            "aspect_ratio": aspectRatio,
            "input_references": [["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + referenceJPEG.base64EncodedString()]]]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, resp) = try await OpenRouterRetry.data(for: req, retrying: [429])       // 429 = not accepted; anything else may already be billed
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            if status == 402 { throw MVError(creditMessage) }
            throw MVError("OpenRouter image edit failed (HTTP \(status)).")
        }
        return try extractImageResult(from: json, fallbackCost: fallbackCostEstimate)
    }

    /// Removes the background from a picture using `recraft/remove-background` ($0.01 flat, returns transparent PNG).
    public static func removeBackground(imageJPEG: Data, apiKey: String) async throws -> GeneratedImage {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw MVError("Enter your OpenRouter API key first to remove backgrounds.") }
        var req = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/images")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://github.com/drawsomerex/music-video-maker", forHTTPHeaderField: "HTTP-Referer")
        req.setValue("Music Video Maker", forHTTPHeaderField: "X-Title")
        let payload: [String: Any] = [
            "model": removeBgModel,
            "input_references": [["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + imageJPEG.base64EncodedString()]]]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, resp) = try await OpenRouterRetry.data(for: req, retrying: [429])       // 429 = not accepted; anything else may already be billed
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            if status == 402 { throw MVError(creditMessage) }
            throw MVError("Background removal failed (HTTP \(status)).")
        }
        return try extractImageResult(from: json, fallbackCost: removeBgCostUSD)
    }

    /// Isolates a subject picture's main subject on a clean pure white background using `microsoft/mai-image-2.7-flash` (~$0.013).
    /// Ideal for subject reference images sent to Seedream 5.5 (which uses JPEG references without an alpha channel).
    public static func isolateSubjectWithMAI(imageJPEG: Data, apiKey: String) async throws -> GeneratedImage {
        let prompt = "Keep the exact main subject completely unchanged (same pose, face, clothing, markings, colors, proportions, textures, and fine details). Completely remove the entire background and place the subject cleanly isolated on a solid pure white background with no shadows, no props, no text, and no borders."
        return try await editImage(prompt: prompt, referenceJPEG: imageJPEG, apiKey: apiKey, fallbackCostEstimate: defaultEditCostEstimate)
    }

    private static func extractImageResult(from json: [String: Any], fallbackCost: Double) throws -> GeneratedImage {
        var imageBytes: Data? = nil
        var ext = "png"
        if let items = json["data"] as? [[String: Any]], let first = items.first {
            if let mt = first["media_type"] as? String {
                if mt.contains("jpeg") || mt.contains("jpg") { ext = "jpg" }
                else if mt.contains("webp") { ext = "webp" }
            }
            if let b64 = first["b64_json"] as? String { imageBytes = decodeBase64Image(b64, ext: &ext) }
            else if let urlStr = first["url"] as? String {
                if urlStr.hasPrefix("data:") { imageBytes = decodeBase64Image(urlStr, ext: &ext) }
                else if let u = URL(string: urlStr), let d = try? Data(contentsOf: u) { imageBytes = d }
            }
        }
        guard let valid = imageBytes, !valid.isEmpty else { throw MVError("OpenRouter didn't return image data.") }
        var reportedCost: Double? = nil
        if let usage = json["usage"] as? [String: Any] {
            if let c = (usage["cost"] as? NSNumber)?.doubleValue, c > 0 { reportedCost = c }
        }
        return GeneratedImage(data: valid, fileExtension: ext, costUSD: max(0.0001, reportedCost ?? fallbackCost))
    }

    public static func generateImage(prompt promptIn: String, apiKey: String, fallbackCostEstimate: Double = defaultEstimatedCostPerImage, referenceJPEGs: [Data] = [], scene: String? = nil,
                                     quality pictureQuality: PictureQuality = .high, rule: String? = nil, enhance: Bool = false) async throws -> GeneratedImage {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw MVError("Enter your OpenRouter API key first to generate images.") }
        var prompt = promptIn
        if let sc = scene { prompt = await PromptCheck.fix(promptIn, scene: sc, kind: .picture, apiKey: key, rule: rule) }

        let preCredits = try? await fetchCredits(apiKey: key)

        var req = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/images")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 180
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://github.com/drawsomerex/music-video-maker", forHTTPHeaderField: "HTTP-Referer")
        req.setValue("Music Video Maker", forHTTPHeaderField: "X-Title")

        // Seedream 5.5 takes `resolution` (1K / 1.5K / 2K) and up to 10 `input_references`.
        let res = enhance ? "2K" : (pictureQuality == .high ? "2K" : "1K")
        var payload: [String: Any] = [
            "model": imageModel,
            "prompt": StylePreset.withDetail(prompt),
            "aspect_ratio": aspectRatio,
            "resolution": res
        ]
        // Reference pictures (style guide / cast sheet / previous scene) capped at Seedream 5.5's max of 10.
        if !referenceJPEGs.isEmpty {
            payload["input_references"] = referenceJPEGs.prefix(10).map { ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + $0.base64EncodedString()]] }
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await OpenRouterRetry.data(for: req, retrying: [429])       // 429 = not accepted; anything else may already be billed
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0

        if !(200..<300).contains(status) {
            if status == 402 { throw MVError(creditMessage) }
            if OpenRouterRetry.isBriefProblem(status: status) { throw MVError(OpenRouterRetry.busyMessage) }
            let errBody = String(data: data, encoding: .utf8) ?? "HTTP \(status)"
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errObj = json["error"] as? [String: Any],
               let msg = errObj["message"] as? String {
                throw MVError("OpenRouter (\(imageModel)): \(msg)")
            }
            throw MVError("OpenRouter image generation failed (HTTP \(status)): \(errBody.prefix(240))")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MVError("OpenRouter returned an unreadable response.")
        }

        // Extract image bytes and media type from `data[0]`
        var imageBytes: Data? = nil
        var ext = "png"

        if let items = json["data"] as? [[String: Any]], let first = items.first {
            if let mediaType = first["media_type"] as? String {
                if mediaType.contains("jpeg") || mediaType.contains("jpg") { ext = "jpg" }
                else if mediaType.contains("webp") { ext = "webp" }
            }
            if let b64 = first["b64_json"] as? String {
                imageBytes = decodeBase64Image(b64, ext: &ext)
            } else if let urlStr = first["url"] as? String {
                if urlStr.hasPrefix("data:") {
                    imageBytes = decodeBase64Image(urlStr, ext: &ext)
                } else if let imgURL = URL(string: urlStr) {
                    let (dl, _) = try await URLSession.shared.data(from: imgURL)
                    imageBytes = dl
                }
            }
        }

        guard let validBytes = imageBytes, !validBytes.isEmpty else {
            throw MVError("OpenRouter didn't return image data in its response.")
        }

        // Extract exact USD cost from `usage.cost` (or token usage / credit delta)
        var reportedCost: Double? = nil
        if let usage = json["usage"] as? [String: Any] {
            if let c = (usage["cost"] as? NSNumber)?.doubleValue, c > 0 {
                reportedCost = c
            } else if let c = (usage["total_cost"] as? NSNumber)?.doubleValue, c > 0 {
                reportedCost = c
            } else {
                let pTok = (usage["prompt_tokens"] as? NSNumber)?.doubleValue ?? 0
                let cTok = (usage["completion_tokens"] as? NSNumber)?.doubleValue ?? 0
                if pTok > 0 || cTok > 0 {
                    // Fallback estimate if OpenRouter omits usage.cost (Seedream 5.5 is usually flat-billed $0.02 + $0.008/ref)
                    let computed = pTok * 0.000005 + cTok * 0.00003
                    if computed > 0 { reportedCost = computed }
                }
            }
        }

        let postCredits = try? await fetchCredits(apiKey: key)
        if reportedCost == nil,
           let preU = preCredits?.totalUsageUSD,
           let postU = postCredits?.totalUsageUSD,
           postU > preU {
            reportedCost = postU - preU
        }

        let finalCost = max(0.0001, reportedCost ?? fallbackCostEstimate)
        return GeneratedImage(
            data: validBytes,
            fileExtension: ext,
            costUSD: finalCost,
            remainingCreditsUSD: postCredits?.remainingUSD
        )
    }

    private static func decodeBase64Image(_ str: String, ext: inout String) -> Data? {
        var clean = str.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix("data:"), let comma = clean.firstIndex(of: ",") {
            let header = String(clean[..<comma])
            if header.contains("jpeg") || header.contains("jpg") { ext = "jpg" }
            else if header.contains("webp") { ext = "webp" }
            clean = String(clean[clean.index(after: comma)...])
        }
        return Data(base64Encoded: clean, options: .ignoreUnknownCharacters)
    }
}
