/// Un mot coupé en fin de dictée : la touche relâchée pendant la dernière syllabe, ElevenLabs note la coupure
/// d'un tiret (« la 20- »). Ce tiret n'a jamais été voulu : on l'enlève avant la mise en forme.
public enum CutOffWord {
    private static let dashes: Set<Character> = ["-", "–", "—"]

    public static func trimmed(_ transcript: String) -> String {
        let text = transcript.trimmingTrailingWhitespace()
        guard let last = text.last, dashes.contains(last) else { return transcript }
        let before = text.dropLast().trimmingTrailingWhitespace()
        // Il faut un mot juste avant : un tiret seul n'est pas une coupure.
        guard let previous = before.last, previous.isLetter || previous.isNumber else { return transcript }
        return String(before)
    }
}

private extension StringProtocol {
    func trimmingTrailingWhitespace() -> SubSequence {
        var end = endIndex
        while end > startIndex, self[index(before: end)].isWhitespace { end = index(before: end) }
        return self[startIndex..<end]
    }
}
