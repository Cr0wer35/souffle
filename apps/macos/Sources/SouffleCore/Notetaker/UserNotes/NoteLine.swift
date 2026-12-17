import Foundation

/// Une ligne des notes telle que l'éditeur la tient : des tabulations pour le niveau, un signe qui dit le genre, une
/// tabulation, puis le texte (« \t☐\tappeler Claire »). Les signes sont de vrais caractères : la sélection, l'annulation
/// et VoiceOver les voient. Les positions sont en UTF-16, comme celles de `NSTextView`.
public struct NoteLine: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case plain
        case bullet
        /// Le nombre se calcule (`number(ofLine:in:)`) : il n'est jamais écrit dans le texte.
        case number
        case task(done: Bool)

        public var isTask: Bool {
            if case .task = self { true } else { false }
        }

        var mark: String? {
            switch self {
            case .plain: nil
            case .bullet: "•"
            case .number: "№"
            case .task(false): "☐"
            case .task(true): "☑"
            }
        }

        static let listed: [Kind] = [.bullet, .number, .task(done: false), .task(done: true)]
    }

    public static let deepest = 4

    public var kind: Kind
    /// 0 au bord, puis un cran par niveau.
    public var level: Int

    public init(kind: Kind, level: Int = 0) {
        self.kind = kind
        self.level = kind == .plain ? 0 : min(max(level, 0), Self.deepest)
    }

    /// Lit le début d'une ligne de l'éditeur.
    public init(reading line: some StringProtocol) {
        let level = line.prefix { $0 == "\t" }.count
        let rest = line.dropFirst(level)
        let kind = Kind.listed.first { rest.hasPrefix(($0.mark ?? "") + "\t") }
        self.init(kind: level <= Self.deepest ? kind ?? .plain : .plain, level: level)
    }

    /// Ce qui précède le texte.
    public var prefix: String {
        kind.mark.map { String(repeating: "\t", count: level) + $0 + "\t" } ?? ""
    }

    public var prefixLength: Int { prefix.utf16.count }

    /// La ligne que Retour ouvre après celle-ci : une case neuve n'est pas cochée.
    var next: NoteLine {
        NoteLine(kind: kind.isTask ? .task(done: false) : kind, level: level)
    }

    /// Le texte de l'éditeur tel que VoiceOver le lit : « № » y devient son nombre, en un seul caractère pour que les
    /// positions restent justes (« 7 », « ⑫ »), ou une puce après cinquante.
    public static func spoken(_ text: String) -> String {
        let source = text.components(separatedBy: "\n")
        let lines = source.map { NoteLine(reading: $0) }
        return source.indices.map { index in
            guard lines[index].kind == .number else { return source[index] }
            let sign = sign(of: number(ofLine: index, in: lines))
            return source[index].replacingOccurrences(of: "№\t", with: sign + "\t", options: .anchored,
                                                      range: source[index].range(of: "№\t"))
        }.joined(separator: "\n")
    }

    private static func sign(of number: Int) -> String {
        let code: UInt32 = switch number {
        case 0...9: 0x30 + UInt32(number)
        case 10...20: 0x2460 + UInt32(number - 1)
        case 21...35: 0x3251 + UInt32(number - 21)
        case 36...50: 0x32B1 + UInt32(number - 36)
        default: 0x2022
        }
        return Unicode.Scalar(code).map(String.init) ?? "•"
    }

    /// Le nombre d'une ligne numérotée : la suite des lignes numérotées du même niveau, les niveaux plus profonds à part.
    public static func number(ofLine index: Int, in lines: [NoteLine]) -> Int {
        var number = 1
        for line in lines[..<index].reversed() {
            if line.kind != .plain, line.level > lines[index].level { continue }
            guard line.kind == .number, line.level == lines[index].level else { break }
            number += 1
        }
        return number
    }
}
