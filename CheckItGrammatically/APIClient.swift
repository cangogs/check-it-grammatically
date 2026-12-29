import Foundation

enum APIError: LocalizedError {
    case missingKey, invalidKey, credit, rate, offline, timeout, model, tooLong, incomplete
    case structure, invalidResponse, unavailable, keychain, blocked

    var errorDescription: String? {
        switch self {
        case .missingKey: "Add your API key in Settings."
        case .invalidKey: "Key rejected. Check the provider, key and access permissions."
        case .credit: "No API credit available. Check billing and quota with your provider."
        case .rate: "Too many requests. Wait a minute and try again."
        case .offline: "Can’t connect. Check your internet connection and try again."
        case .timeout: "The request timed out. Try again or select less text."
        case .model: "Check the model ID and your access to it in Settings."
        case .tooLong: "Selection too long. Try a shorter passage (up to 6,000 UTF-8 bytes)."
        case .incomplete: "The provider cut the answer short. Try a smaller selection."
        case .structure: "A line, list, link or code block changed. Try a shorter selection."
        case .invalidResponse: "No usable correction came back. Try again or change models."
        case .unavailable: "Provider unavailable. Try again later."
        case .keychain: "Can’t access Keychain. Unlock it and try again."
        case .blocked: "The provider declined this request. Try another passage."
        }
    }

    static func message(_ error: Error) -> String {
        ((error as? APIError) ?? .unavailable).localizedDescription
    }

    static func http(_ status: Int, _ data: Data) -> APIError {
        let detail = String(decoding: data, as: UTF8.self).lowercased()
        func mentions(_ words: String...) -> Bool { words.contains { detail.contains($0) } }
        if status == 401 || mentions("api_key_invalid", "api key not valid", "invalid_api_key") { return .invalidKey }
        if status == 402 || mentions("insufficient_quota", "credit balance", "billing hard limit", "payment required",
                                     "out of credits", "quota exceeded for metric: 0", "limit: 0") { return .credit }
        if status == 429 { return .rate }
        if mentions("billing") { return .credit }
        if status == 403 { return .invalidKey }
        if status == 413 || mentions("context_length", "too long", "too many tokens", "token limit") { return .tooLong }
        if status == 400 || status == 404 { return .model }
        return .unavailable
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct APIClient {
    private typealias Object = [String: Any]
    let provider: Provider
    let model: String
    private let base: URL
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()

    init(provider: Provider, model: String) {
        self.provider = provider
        self.model = model
        base = provider.endpoint
    }

    #if DEBUG
    init(provider: Provider, model: String, loopbackPort: UInt16) {
        self.provider = provider
        self.model = model
        base = URL(string: "http://127.0.0.1:\(loopbackPort)")!.appendingPathComponent(provider.endpoint.path)
    }
    #endif

    static func validModel(_ id: String, for provider: Provider = .openai) -> Bool {
        let components = id.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count == (provider == .openrouter ? 2 : 1) else { return false }
        return components.allSatisfy { part in
            guard !part.hasPrefix("sk-"), !part.hasPrefix("AIza"), !part.hasPrefix("AQ.") else { return false }
            return part.range(of: #"\A[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}\z"#, options: .regularExpression) != nil
        }
    }

    func testKey(_ key: String) async throws {
        if provider == .openrouter {
            let response = try await send(path: "key", key: key)
            guard let metadata = response["data"] as? Object, metadata["label"] is String
            else { throw APIError.invalidResponse }
            if let remaining = metadata["limit_remaining"] as? Double, remaining <= 0 { throw APIError.credit }
            return
        }
        let info = try await send(path: "models/\(model)", key: key)
        guard (info[provider == .google ? "name" : "id"] as? String)?.isEmpty == false
        else { throw APIError.invalidResponse }
    }

    func checkGrammar(text: String, context: ToneContext, apiKey: String) async throws -> String {
        guard text.utf8.count <= Proofread.limit else { throw APIError.tooLong }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw APIError.invalidResponse }
        let user = ["role": "user", "content": text]
        let instruction = context.instruction
        let response: Object
        switch provider {
        case .openai, .openrouter:
            var payload: Object = [
                "model": model, "max_completion_tokens": 8192,
                "messages": [["role": "system", "content": instruction], user]
            ]
            if provider == .openai {
                payload["store"] = false
                if model == provider.defaultModel { payload["reasoning_effort"] = "none" }
            }
            response = try await send(path: "chat/completions", key: apiKey, body: payload)
        case .anthropic:
            var payload: Object = [
                "model": model, "system": instruction, "max_tokens": 8192, "messages": [user]
            ]
            if model == provider.defaultModel { payload["thinking"] = ["type": "disabled"] }
            response = try await send(path: "messages", key: apiKey, body: payload)
        case .google:
            response = try await send(path: "models/\(model):generateContent", key: apiKey, body: [
                "systemInstruction": ["parts": [["text": instruction]]],
                "contents": [["role": "user", "parts": [["text": text]]]],
                "generationConfig": ["maxOutputTokens": 8192]
            ])
        }
        return try Proofread.validated(decode(response), original: text)
    }

    private func send(path: String, key: String, body: Object? = nil) async throws -> Object {
        guard path == "key" || Self.validModel(model, for: provider) else { throw APIError.model }
        guard !key.isEmpty else { throw APIError.missingKey }
        guard key.utf8.allSatisfy({ (33...126).contains($0) }) else { throw APIError.invalidKey }
        var request = URLRequest(url: base.appendingPathComponent(path))
        // Suppress the default URLSession user agent, which includes the app name.
        request.setValue("", forHTTPHeaderField: "User-Agent")
        switch provider {
        case .openai, .openrouter: request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        case .anthropic:
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .google: request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        do {
            let (data, response) = try await Self.session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
            guard (200..<300).contains(http.statusCode) else { throw APIError.http(http.statusCode, data) }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? Object else { throw APIError.invalidResponse }
            if let error = json["error"] as? Object {
                throw APIError.http(error["code"] as? Int ?? 500, data)
            }
            return json
        } catch let error as URLError {
            throw error.code == .timedOut ? APIError.timeout : APIError.offline
        }
    }

    private func decode(_ json: Object) throws -> String {
        let content: String?
        switch provider {
        case .openai, .openrouter:
            let choice = (json["choices"] as? [Object])?.first
            let message = choice?["message"] as? Object
            if message?["refusal"] is String || choice?["finish_reason"] as? String == "content_filter" { throw APIError.blocked }
            guard choice?["finish_reason"] as? String == "stop" else { throw APIError.incomplete }
            content = message?["content"] as? String
        case .anthropic:
            if json["stop_reason"] as? String == "refusal" { throw APIError.blocked }
            guard json["stop_reason"] as? String == "end_turn" else { throw APIError.incomplete }
            content = (json["content"] as? [Object])?.filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }.joined()
        case .google:
            guard let candidate = (json["candidates"] as? [Object])?.first else { throw APIError.blocked }
            let finish = candidate["finishReason"] as? String
            if finish == "MAX_TOKENS" { throw APIError.incomplete }
            guard finish == "STOP" else { throw APIError.blocked }
            let parts = (candidate["content"] as? Object)?["parts"] as? [Object]
            content = parts?.filter { $0["thought"] as? Bool != true }.compactMap { $0["text"] as? String }.joined()
        }
        guard let content, !content.isEmpty else { throw APIError.invalidResponse }
        return content
    }
}
