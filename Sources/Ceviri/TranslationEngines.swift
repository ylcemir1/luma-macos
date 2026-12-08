import Foundation
import Security

/// Supported translation engine providers, including local and BYOK cloud APIs.
enum TranslationProviderKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case apple
    case deepl
    case openai
    case gemini
    case ollama

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .apple:
            return "Apple Çeviri (Yerel)"
        case .deepl:
            return "DeepL API"
        case .openai:
            return "OpenAI"
        case .gemini:
            return "Google Gemini"
        case .ollama:
            return "Ollama (Yerel)"
        }
    }

    var shortName: String {
        switch self {
        case .apple:
            return "Apple"
        case .deepl:
            return "DeepL"
        case .openai:
            return "OpenAI"
        case .gemini:
            return "Gemini"
        case .ollama:
            return "Ollama"
        }
    }

    var requiresAPIKey: Bool {
        switch self {
        case .deepl, .openai, .gemini:
            return true
        case .apple, .ollama:
            return false
        }
    }
}

/// Persisted configuration for external and local LLM translation providers.
struct ExternalEngineSettings: Codable, Equatable, Sendable {
    static let defaultsKey = "externalEngineSettings"

    var provider: TranslationProviderKind = .apple
    var deeplUseFreeEndpoint: Bool = true
    var openaiModel: String = "gpt-4o-mini"
    var openaiBaseURL: String = "https://api.openai.com/v1"
    var geminiModel: String = "gemini-2.5-flash"
    var ollamaBaseURL: String = "http://127.0.0.1:11434"
    var ollamaModel: String = "gemma3:4b"

    static func load(from defaults: UserDefaults = .standard) -> ExternalEngineSettings {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(ExternalEngineSettings.self, from: data) else {
            return ExternalEngineSettings()
        }
        return decoded
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}

/// Secure Keychain wrapper for provider API keys.
enum KeychainStore {
    private static let service = "dev.local.ceviri.apikeys"

    @discardableResult
    static func save(key: String, for provider: TranslationProviderKind) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            delete(for: provider)
            return false
        }

        delete(for: provider)

        guard let data = trimmed.data(using: .utf8) else {
            return false
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    static func load(for provider: TranslationProviderKind) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func delete(for provider: TranslationProviderKind) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.rawValue
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func hasKey(for provider: TranslationProviderKind) -> Bool {
        load(for: provider) != nil
    }
}

/// Errors produced by external cloud and local HTTP translation providers.
enum ExternalTranslationError: LocalizedError, Equatable, Sendable {
    case missingAPIKey(TranslationProviderKind)
    case invalidEndpoint
    case httpError(Int, String)
    case emptyResponse
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider):
            return "\(provider.displayName) için API anahtarı bulunamadı. Ayarlar bölümünden geçerli bir anahtar ekleyin."
        case .invalidEndpoint:
            return "Geçersiz sunucu adresi (URL). Sağlayıcı uç nokta ayarını kontrol edin."
        case .httpError(let statusCode, let detail):
            let cleanDetail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleanDetail.isEmpty {
                return "Çeviri sunucusu HTTP \(statusCode) hatası döndürdü."
            }
            return "Çeviri sunucusu HTTP \(statusCode) hatası döndürdü: \(cleanDetail)"
        case .emptyResponse:
            return "Çeviri motorundan boş yanıt alındı."
        case .networkError(let message):
            let cleanMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleanMessage.isEmpty {
                return "Çeviri sırasında ağ bağlantısı hatası oluştu."
            }
            return "Ağ hatası: \(cleanMessage)"
        }
    }
}

/// Request builders, response parsers, and async execution for external translation engines.
enum ExternalTranslator {
    private static let defaultTimeout: TimeInterval = 25

    static func deepLTargetCode(for code: String) -> String {
        switch code {
        case "en":
            return "EN-US"
        case "pt":
            return "PT-BR"
        case "zh-Hans", "zh-hans":
            return "ZH-HANS"
        default:
            return code.uppercased()
        }
    }

    static func deepLSourceCode(for code: String) -> String {
        switch code {
        case "zh-Hans", "zh-hans":
            return "ZH"
        default:
            return code.uppercased()
        }
    }

    static func buildDeepLRequest(
        input: TranslationInput,
        settings: ExternalEngineSettings,
        apiKey: String
    ) throws -> URLRequest {
        let endpointString = settings.deeplUseFreeEndpoint
            ? "https://api-free.deepl.com/v2/translate"
            : "https://api.deepl.com/v2/translate"
        guard let url = URL(string: endpointString) else {
            throw ExternalTranslationError.invalidEndpoint
        }

        let body = DeepLRequestBody(
            text: [input.text],
            source_lang: deepLSourceCode(for: input.source),
            target_lang: deepLTargetCode(for: input.target)
        )

        return try makeJSONPostRequest(
            url: url,
            body: body,
            headers: ["Authorization": "DeepL-Auth-Key \(apiKey)"]
        )
    }

    static func parseDeepLResponse(_ data: Data) throws -> String {
        guard let decoded = try? JSONDecoder().decode(DeepLResponseBody.self, from: data),
              let text = decoded.translations.first?.text else {
            throw ExternalTranslationError.emptyResponse
        }
        return try validatedNonEmptyText(text)
    }

    static func buildOpenAIRequest(
        input: TranslationInput,
        settings: ExternalEngineSettings,
        apiKey: String
    ) throws -> URLRequest {
        let url = try validatedEndpointURL(base: settings.openaiBaseURL, pathSuffix: "/chat/completions")
        let model = nonEmptyOrDefault(settings.openaiModel, fallback: "gpt-4o-mini")
        let prompts = translationPrompts(for: input)

        let body = OpenAIRequestBody(
            model: model,
            temperature: 0.1,
            messages: [
                .init(role: "system", content: prompts.system),
                .init(role: "user", content: prompts.user)
            ]
        )

        return try makeJSONPostRequest(
            url: url,
            body: body,
            headers: ["Authorization": "Bearer \(apiKey)"]
        )
    }

    static func parseOpenAIResponse(_ data: Data) throws -> String {
        guard let decoded = try? JSONDecoder().decode(OpenAIResponseBody.self, from: data),
              let content = decoded.choices.first?.message.content else {
            throw ExternalTranslationError.emptyResponse
        }
        return try validatedNonEmptyText(content)
    }

    static func buildGeminiRequest(
        input: TranslationInput,
        settings: ExternalEngineSettings,
        apiKey: String
    ) throws -> URLRequest {
        let model = nonEmptyOrDefault(settings.geminiModel, fallback: "gemini-2.5-flash")
        let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        let endpointString = "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):generateContent"
        guard let url = URL(string: endpointString),
              url.scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            throw ExternalTranslationError.invalidEndpoint
        }

        let prompts = translationPrompts(for: input)
        let body = GeminiRequestBody(
            systemInstruction: .init(role: nil, parts: [.init(text: prompts.system)]),
            contents: [.init(role: "user", parts: [.init(text: prompts.user)])],
            generationConfig: .init(temperature: 0.1)
        )

        // API key is sent strictly via request header, never as a URL query parameter.
        return try makeJSONPostRequest(
            url: url,
            body: body,
            headers: ["x-goog-api-key": apiKey]
        )
    }

    static func parseGeminiResponse(_ data: Data) throws -> String {
        guard let decoded = try? JSONDecoder().decode(GeminiResponseBody.self, from: data),
              let parts = decoded.candidates?.first?.content?.parts else {
            throw ExternalTranslationError.emptyResponse
        }
        let combined = parts.compactMap(\.text).joined()
        return try validatedNonEmptyText(combined)
    }

    static func buildOllamaRequest(
        input: TranslationInput,
        settings: ExternalEngineSettings
    ) throws -> URLRequest {
        let url = try validatedEndpointURL(base: settings.ollamaBaseURL, pathSuffix: "/api/chat")
        let model = nonEmptyOrDefault(settings.ollamaModel, fallback: "gemma3:4b")
        let prompts = translationPrompts(for: input)

        let body = OllamaRequestBody(
            model: model,
            stream: false,
            options: .init(temperature: 0.1),
            messages: [
                .init(role: "system", content: prompts.system),
                .init(role: "user", content: prompts.user)
            ]
        )

        return try makeJSONPostRequest(url: url, body: body)
    }

    static func parseOllamaResponse(_ data: Data) throws -> String {
        guard let decoded = try? JSONDecoder().decode(OllamaResponseBody.self, from: data),
              let content = decoded.message?.content else {
            throw ExternalTranslationError.emptyResponse
        }
        return try validatedNonEmptyText(content)
    }

    static func translate(
        _ input: TranslationInput,
        settings: ExternalEngineSettings,
        apiKey: String? = nil
    ) async throws -> String {
        let resolvedKey: String
        if settings.provider.requiresAPIKey {
            let candidate = (apiKey ?? KeychainStore.load(for: settings.provider))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !candidate.isEmpty else {
                throw ExternalTranslationError.missingAPIKey(settings.provider)
            }
            resolvedKey = candidate
        } else {
            resolvedKey = ""
        }

        var request: URLRequest
        switch settings.provider {
        case .apple:
            throw ExternalTranslationError.invalidEndpoint
        case .deepl:
            request = try buildDeepLRequest(input: input, settings: settings, apiKey: resolvedKey)
        case .openai:
            request = try buildOpenAIRequest(input: input, settings: settings, apiKey: resolvedKey)
        case .gemini:
            request = try buildGeminiRequest(input: input, settings: settings, apiKey: resolvedKey)
        case .ollama:
            request = try buildOllamaRequest(input: input, settings: settings)
        }

        request.timeoutInterval = defaultTimeout

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ExternalTranslationError.networkError(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw ExternalTranslationError.networkError("Geçersiz HTTP yanıtı alındı.")
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let detail = extractHTTPErrorDetail(from: data)
            throw ExternalTranslationError.httpError(httpResponse.statusCode, detail)
        }

        let translated: String
        switch settings.provider {
        case .apple:
            throw ExternalTranslationError.invalidEndpoint
        case .deepl:
            translated = try parseDeepLResponse(data)
        case .openai:
            translated = try parseOpenAIResponse(data)
        case .gemini:
            translated = try parseGeminiResponse(data)
        case .ollama:
            translated = try parseOllamaResponse(data)
        }

        return try validatedNonEmptyText(translated)
    }

    // MARK: - Helpers

    private static func validatedEndpointURL(base: String, pathSuffix: String) throws -> URL {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed + pathSuffix),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            throw ExternalTranslationError.invalidEndpoint
        }
        return url
    }

    private static func nonEmptyOrDefault(_ value: String, fallback: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }

    private static func translationPrompts(for input: TranslationInput) -> (system: String, user: String) {
        let sourceName = LanguageCatalog.name(for: input.source)
        let targetName = LanguageCatalog.name(for: input.target)
        let system = """
        You are a direct translation engine. Translate the user's text from \(sourceName) to \(targetName). \
        Preserve meaning, tone, and line formatting. Return only the translated text with no extra commentary, notes, or surrounding quotes.
        """
        return (system, input.text)
    }

    private static func makeJSONPostRequest<Body: Encodable>(
        url: URL,
        body: Body,
        headers: [String: String] = [:]
    ) throws -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = defaultTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    private static func validatedNonEmptyText(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ExternalTranslationError.emptyResponse
        }
        return trimmed
    }

    private static func extractHTTPErrorDetail(from data: Data) -> String {
        if let decoded = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data) {
            if let nested = decoded.error?.message, !nested.isEmpty {
                return String(nested.prefix(200))
            }
            if let message = decoded.message, !message.isEmpty {
                return String(message.prefix(200))
            }
        }
        if let flat = try? JSONDecoder().decode(FlatErrorEnvelope.self, from: data),
           !flat.error.isEmpty {
            return String(flat.error.prefix(200))
        }
        if let raw = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            return String(raw.prefix(200))
        }
        return ""
    }

    // MARK: - Wire Payloads

    private struct DeepLRequestBody: Encodable {
        let text: [String]
        let source_lang: String
        let target_lang: String
    }

    private struct DeepLResponseBody: Decodable {
        struct Translation: Decodable {
            let text: String
        }
        let translations: [Translation]
    }

    private struct OpenAIRequestBody: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        let model: String
        let temperature: Double
        let messages: [Message]
    }

    private struct OpenAIResponseBody: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String?
            }
            let message: Message
        }
        let choices: [Choice]
    }

    private struct GeminiRequestBody: Encodable {
        struct Part: Encodable {
            let text: String
        }
        struct Content: Encodable {
            let role: String?
            let parts: [Part]
        }
        struct GenerationConfig: Encodable {
            let temperature: Double
        }
        let systemInstruction: Content
        let contents: [Content]
        let generationConfig: GenerationConfig
    }

    private struct GeminiResponseBody: Decodable {
        struct Candidate: Decodable {
            struct Content: Decodable {
                struct Part: Decodable {
                    let text: String?
                }
                let parts: [Part]?
            }
            let content: Content?
        }
        let candidates: [Candidate]?
    }

    private struct OllamaRequestBody: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        struct Options: Encodable {
            let temperature: Double
        }
        let model: String
        let stream: Bool
        let options: Options
        let messages: [Message]
    }

    private struct OllamaResponseBody: Decodable {
        struct Message: Decodable {
            let content: String?
        }
        let message: Message?
    }

    private struct APIErrorEnvelope: Decodable {
        struct NestedError: Decodable {
            let message: String?
        }
        let error: NestedError?
        let message: String?
    }

    private struct FlatErrorEnvelope: Decodable {
        let error: String
    }
}
