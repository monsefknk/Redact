import Foundation

/// The kinds of sensitive text Redact looks for.
public enum Kind: String, CaseIterable, Sendable, Codable, Comparable {
    case secret, card, iban, email, phone, ip, face, manual

    public var label: String {
        switch self {
        case .secret: "Keys & passwords"
        case .card: "Card numbers"
        case .iban: "Bank accounts (IBAN)"
        case .email: "Email addresses"
        case .phone: "Phone numbers"
        case .ip: "IP addresses"
        case .face: "Faces"
        case .manual: "Added by hand"
        }
    }

    /// When two detectors claim the same characters, the more specific one wins.
    var priority: Int { Kind.allCases.firstIndex(of: self)! }
    public static func < (a: Kind, b: Kind) -> Bool { a.priority < b.priority }
}

/// One sensitive span inside a line of text.
public struct Match: Sendable, Equatable {
    public var kind: Kind
    public var range: Range<String.Index>
    public var text: String
}

/// Pure text detectors. They run on each OCR line; nothing here touches images, so it's all unit-tested.
public enum Detectors {
    public static func find(in line: String, kinds: Set<Kind> = Set(Kind.allCases)) -> [Match] {
        var found: [Match] = []
        func add(_ kind: Kind, _ r: Range<String.Index>) {
            if kinds.contains(kind) { found.append(Match(kind: kind, range: r, text: String(line[r]))) }
        }
        for r in secrets(line) { add(.secret, r) }
        for r in matches(#"\b(?:\d[ -]?){12,18}\d\b"#, line) where luhn(line[r]) { add(.card, r) }
        for r in matches(#"\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]){11,30}\b"#, line) where iban(line[r]) { add(.iban, r) }
        for r in matches(#"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}"#, line) { add(.email, r) }
        for r in phones(line) { add(.phone, r) }
        for r in matches(#"\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b"#, line) { add(.ip, r) }
        for r in matches(#"(?i)\b[0-9a-f]{0,4}(?::[0-9a-f]{0,4}){2,7}\b"#, line) where ipv6(line[r]) { add(.ip, r) }
        return resolveOverlaps(found)
    }

    // MARK: Secrets

    static let prefixed = [
        #"\bsk-(?:proj-|ant-)?[A-Za-z0-9_-]{20,}"#,           // OpenAI / Anthropic style
        #"\b[sr]k_(?:live|test)_[A-Za-z0-9]{16,}"#,          // Stripe
        #"\bgh[pousr]_[A-Za-z0-9]{30,}"#,                     // GitHub tokens
        #"\bgithub_pat_[A-Za-z0-9_]{40,}"#,
        #"\bxox[abprs]-[A-Za-z0-9-]{10,}"#,                   // Slack
        #"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#,                    // AWS access key IDs
        #"\bAIza[0-9A-Za-z_-]{35}"#,                          // Google API keys
        #"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}"#, // JWTs
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#,
    ]

    static func secrets(_ line: String) -> [Range<String.Index>] {
        var out = prefixed.flatMap { matches($0, line) }
        // "password: hunter2", "api_key=…", "token=…" — cover the value, keep the label readable.
        let labelled = #"(?i)\b(?:password|passwd|pwd|pass|secret|api[_-]?key|access[_-]?key|token|auth)\b\s*[:=]\s*["']?([^\s"'&,;]{4,})"#
        out += matches(labelled, line, group: 1)
        // Long random-looking strings with no known prefix.
        for r in matches(#"[A-Za-z0-9_\-+/]{24,}={0,2}"#, line) where looksRandom(String(line[r])) { out.append(r) }
        return out
    }

    /// High entropy and mixed characters, but not a plain hex hash (git SHAs) or a UUID.
    static func looksRandom(_ s: String) -> Bool {
        let hasDigit = s.contains(where: \.isNumber), hasLower = s.contains(where: \.isLowercase), hasUpper = s.contains(where: \.isUppercase)
        guard hasDigit, hasLower || hasUpper else { return false }
        if s.allSatisfy(\.isHexDigit) { return false }
        guard hasLower && hasUpper else { return false }
        return entropy(s) >= 3.8
    }

    /// Shannon entropy in bits per character.
    public static func entropy(_ s: String) -> Double {
        var counts: [Character: Int] = [:]
        for c in s { counts[c, default: 0] += 1 }
        let n = Double(s.count)
        return counts.values.reduce(0) { h, c in let p = Double(c) / n; return h - p * log2(p) }
    }

    // MARK: Checksums

    /// Luhn checksum, as used by every payment card number. Also rejects runs of one digit.
    public static func luhn<S: StringProtocol>(_ s: S) -> Bool {
        let digits = s.compactMap(\.wholeNumberValue)
        guard (13...19).contains(digits.count), Set(digits).count > 1 else { return false }
        var sum = 0
        for (i, d) in digits.reversed().enumerated() {
            if i % 2 == 1 { let x = d * 2; sum += x > 9 ? x - 9 : x } else { sum += d }
        }
        return sum % 10 == 0
    }

    /// ISO 13616 IBAN check: move the first four characters to the end, letters → numbers, mod 97 == 1.
    public static func iban<S: StringProtocol>(_ s: S) -> Bool {
        let compact = String(s.filter { $0 != " " }).uppercased()
        guard (15...34).contains(compact.count) else { return false }
        let rearranged = compact.dropFirst(4) + compact.prefix(4)
        var remainder = 0
        for c in rearranged {
            guard let v = c.isNumber ? c.wholeNumberValue : (c.isLetter ? Int(c.asciiValue! - 55) : nil) else { return false }
            for digit in String(v) { remainder = (remainder * 10 + digit.wholeNumberValue!) % 97 }
        }
        return remainder == 1
    }

    static func ipv6<S: StringProtocol>(_ s: S) -> Bool {
        let colons = s.filter { $0 == ":" }.count
        guard colons >= 3 else { return false }
        // Times like 10:30:45 are all digits; a real address has "::" or a hex letter.
        return s.contains("::") || s.contains { "abcdefABCDEF".contains($0) }
    }

    // MARK: Phones

    static func phones(_ line: String) -> [Range<String.Index>] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue) else { return [] }
        return detector.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { m in
            guard let r = Range(m.range, in: line) else { return nil }
            let digits = line[r].filter(\.isNumber).count
            return (7...15).contains(digits) ? r : nil
        }
    }

    // MARK: Helpers

    static func matches(_ pattern: String, _ s: String, group: Int = 0) -> [Range<String.Index>] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range(at: group), in: s) }
    }

    /// Keeps the highest-priority match wherever two overlap (a card number is not also a phone number).
    static func resolveOverlaps(_ list: [Match]) -> [Match] {
        var kept: [Match] = []
        for m in list.sorted(by: { $0.kind != $1.kind ? $0.kind < $1.kind : $0.text.count > $1.text.count }) {
            if !kept.contains(where: { $0.range.overlaps(m.range) }) { kept.append(m) }
        }
        return kept.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// "jane@example.com" → "ja•••om", for showing a finding without repeating it in full.
    public static func masked(_ s: String) -> String {
        s.count <= 6 ? String(repeating: "•", count: s.count) : "\(s.prefix(2))•••\(s.suffix(2))"
    }
}
