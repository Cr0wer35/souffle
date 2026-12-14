import Foundation

/// A model at a host, asked as the app would: same prompt, same message, same shape of answer. Shared by the correction bench
/// (`live-correction/bench`) and the report bench (`meeting-claude`), which each list their candidates.
///
/// Through OpenRouter, one key opens every model: each is pinned to one host that keeps nothing to train on, or two runs
/// would not measure the same thing. OVHcloud is not there: it has its own key.
struct Provider {
    let name: String
    let url: String
    let model: String
    /// The environment variable that holds the key.
    let keyName: String
    /// What the host wants besides: how much to think, where to go.
    var options: [String: Any] = [:]
    /// Room for a reasoning that cannot be turned off.
    var spareTokens = 0
    /// $ per million tokens, where the host does not say what a call cost.
    var price: (input: Double, output: Double) = (0, 0)

    /// Hosts and efforts read in OpenRouter's public list on 2026-12-14 (`/api/v1/models/<model>/endpoints`).
    static func openRouter(_ name: String, _ model: String, at host: String, thinking effort: String?) -> Provider {
        var options: [String: Any] = ["provider": ["only": [host], "data_collection": "deny", "require_parameters": true]]
        if let effort { options["reasoning"] = ["effort": effort] }
        return Provider(name: name, url: "https://openrouter.ai/api/v1/chat/completions", model: model, keyName: "OPENROUTER_API_KEY",
                        options: options)
    }

    static func ovh(_ name: String, _ model: String, price: (Double, Double), options: [String: Any] = [:], spareTokens: Int = 0) -> Provider {
        Provider(name: name, url: "https://oai.endpoints.kepler.ai.cloud.ovh.net/v1/chat/completions", model: model, keyName: "OVH_AI_KEY",
                 options: options, spareTokens: spareTokens, price: price)
    }

    var key: String? { ProcessInfo.processInfo.environment[keyName].flatMap { $0.isEmpty ? nil : $0 } }

    struct Answer {
        var text: String?
        var ms = 0
        /// In $.
        var cost = 0.0
        /// Why there is no text: the status and the start of the host's message.
        var error: String?
    }

    func ask(system: String, message: String, maxTokens: Int, schemaJSON: String? = nil, timeout: TimeInterval = 30) async -> Answer {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("Bearer \(key ?? "")", forHTTPHeaderField: "Authorization")
        var body: [String: Any] = [
            "model": model, "max_tokens": maxTokens + spareTokens, "response_format": Self.format(schemaJSON),
            "messages": [["role": "system", "content": system], ["role": "user", "content": message]],
        ]
        options.forEach { body[$0] = $1 }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let start = ContinuousClock.now
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return Answer(error: "no answer") }
        let elapsed = start.duration(to: .now)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let usage = json["usage"] as? [String: Any] ?? [:]
        func tokens(_ name: String) -> Double { (usage[name] as? NSNumber)?.doubleValue ?? 0 }
        let text = ((json["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return Answer(text: text, ms: Int(elapsed / .milliseconds(1)),
                      cost: (usage["cost"] as? NSNumber)?.doubleValue
                          ?? (tokens("prompt_tokens") * price.input + tokens("completion_tokens") * price.output) / 1_000_000,
                      error: text == nil ? "\(status) \(String(decoding: data.prefix(300), as: UTF8.self))" : nil)
    }

    private static func format(_ schemaJSON: String?) -> [String: Any] {
        guard let schemaJSON, let schema = try? JSONSerialization.jsonObject(with: Data(schemaJSON.utf8)) else { return ["type": "json_object"] }
        return ["type": "json_schema", "json_schema": ["name": "answer", "strict": true, "schema": schema]]
    }
}
