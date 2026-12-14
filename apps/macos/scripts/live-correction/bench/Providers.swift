import Foundation
import SouffleCore

/// A model at a host, asked exactly as the app would: same prompt, same message, the least reasoning it allows.
struct Provider: Sendable {
    let name: String
    let url: String
    let model: String
    /// The environment variable that holds the key.
    let keyName: String
    /// $ per million tokens, read 2026-12-14 (`docs/research/language-models.md`).
    let price: (input: Double, output: Double)
    /// What brings the reasoning down there.
    var options: [String: String] = [:]
    /// Room for a reasoning that cannot be turned off: Gemma spent a whole answer on it (2026-12-14), and OVHcloud's
    /// catalogue offers `low`, `medium` and `high` only.
    var spareTokens = 0
    var isAnthropic = false

    private static let ovh = "https://oai.endpoints.kepler.ai.cloud.ovh.net/v1/chat/completions"

    static let all: [Provider] = [
        Provider(name: "haiku", url: AnthropicRequest.url.absoluteString, model: FormattingModel.fast.rawValue,
                 keyName: "ANTHROPIC_API_KEY", price: (0.10, 0.50), isAnthropic: true),
        Provider(name: "mistral-small-4", url: "https://api.mistral.ai/v1/chat/completions", model: "mistral-small-2603",
                 keyName: "MISTRAL_API_KEY", price: (0.15, 0.60), options: ["reasoning_effort": "none"]),
        Provider(name: "mistral-small-4-eu", url: "https://api.eu.mistral.ai/v1/chat/completions", model: "mistral-small-2603",
                 keyName: "MISTRAL_API_KEY", price: (0.165, 0.66), options: ["reasoning_effort": "none"]),
        Provider(name: "flash-lite", url: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions",
                 model: "gemini-3.5-flash-lite", keyName: "GEMINI_API_KEY", price: (0.30, 2.50), options: ["reasoning_effort": "minimal"]),
        Provider(name: "ovh-gemma-4", url: ovh, model: "gemma-4-26b-a4b", keyName: "OVH_AI_KEY", price: (0.10, 0.41),
                 options: ["reasoning_effort": "low"], spareTokens: 1_000),
        Provider(name: "ovh-mistral-small-3.2", url: ovh, model: "Mistral-Small-3.2-24B-Instruct-2506", keyName: "OVH_AI_KEY",
                 price: (0.10, 0.31)),
    ]

    struct Answer {
        var text: String?
        var ms = 0
        var input = 0
        var output = 0
        /// Why there is no text: the status and the start of the host's message.
        var error: String?
    }

    func ask(system: String, message: String, maxTokens: Int) async -> Answer {
        let key = ProcessInfo.processInfo.environment[keyName] ?? ""
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        var body: [String: Any]
        if isAnthropic {
            AnthropicRequest.headers(apiKey: key, model: .fast).forEach { request.setValue($1, forHTTPHeaderField: $0) }
            body = AnthropicRequest.body(system: system, userMessage: message, model: .fast, maxTokens: maxTokens, disablesThinking: true)
        } else {
            request.setValue("application/json", forHTTPHeaderField: "content-type")
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            body = ["model": model, "max_tokens": maxTokens + spareTokens, "response_format": ["type": "json_object"],
                    "messages": [["role": "system", "content": system], ["role": "user", "content": message]]]
            options.forEach { body[$0] = $1 }
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let start = ContinuousClock.now
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return Answer(error: "no answer") }
        let elapsed = start.duration(to: .now)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let usage = json["usage"] as? [String: Any] ?? [:]
        let text = isAnthropic
            ? (json["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()
            : ((json["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return Answer(text: text, ms: Int(elapsed / .milliseconds(1)),
                      input: (usage["input_tokens"] ?? usage["prompt_tokens"]) as? Int ?? 0,
                      output: (usage["output_tokens"] ?? usage["completion_tokens"]) as? Int ?? 0,
                      error: text == nil ? "\(status) \(String(decoding: data.prefix(200), as: UTF8.self))" : nil)
    }

    func cost(of answers: [Answer]) -> Double {
        answers.reduce(0) { $0 + Double($1.input) * price.input + Double($1.output) * price.output } / 1_000_000
    }
}
