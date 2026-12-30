import Foundation

public enum ANSIText {
    private static let escapeRegex = try? NSRegularExpression(
        pattern: "\u{001B}(?:\\[[0-?]*[ -/]*[@-~]|\\][^\u{0007}\u{001B}]*(?:\u{0007}|\u{001B}\\\\)|[PX^_].*?\u{001B}\\\\)"
    )

    public static func strip(_ input: String) -> String {
        guard let regex = escapeRegex else { return input }
        let range = NSRange(input.startIndex..., in: input)
        let stripped = regex.stringByReplacingMatches(in: input, range: range, withTemplate: "")
        return stripped
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    public static func strip(_ data: Data) -> String {
        strip(String(decoding: data, as: UTF8.self))
    }
}

public enum PortConflictDetector {
    public struct Conflict: Equatable, Sendable {
        public let port: Int
        public let line: String

        public init(port: Int, line: String) {
            self.port = port
            self.line = line
        }
    }

    private static let patterns: [NSRegularExpression] = [
        try? NSRegularExpression(pattern: #"EADDRINUSE[^\n]*?(?::|\bport\s+)(\d{2,5})\b"#, options: [.caseInsensitive]),
        try? NSRegularExpression(pattern: #"address already in use[^\n]*?(\d{2,5})\b"#, options: [.caseInsensitive]),
        try? NSRegularExpression(pattern: #"port\s+(\d{2,5})\s+(?:is\s+)?(?:already\s+)?in\s+use"#, options: [.caseInsensitive]),
        try? NSRegularExpression(pattern: #"listen\s+EADDRINUSE[^\n]*?:(\d{2,5})"#, options: [.caseInsensitive]),
    ].compactMap { $0 }

    public static func detect(in text: String) -> Conflict? {
        let plain = ANSIText.strip(text)
        let nsRange = NSRange(plain.startIndex..., in: plain)
        for regex in patterns {
            guard let match = regex.firstMatch(in: plain, range: nsRange),
                  match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: plain),
                  let port = Int(plain[range]),
                  (1...65_535).contains(port) else {
                continue
            }
            let lineRange = (plain as NSString).lineRange(for: match.range)
            let line = (plain as NSString).substring(with: lineRange)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return Conflict(port: port, line: line)
        }
        return nil
    }
}
