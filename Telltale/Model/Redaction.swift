import Foundation

/// Hides secret values before anything reaches the UI, the activity log or a test's output.
/// Names stay readable ("OPENAI_API_KEY"), values become "••••".
nonisolated enum Redaction {
    static let mask = "••••"

    /// A variable or header name that usually holds a secret.
    static func isSecretName(_ name: String) -> Bool {
        let upper = name.uppercased()
        let words = ["TOKEN", "SECRET", "PASSWORD", "PASSWD", "PASS", "API_KEY", "APIKEY", "KEY", "AUTH", "CREDENTIAL", "PRIVATE", "SESSION", "COOKIE", "BEARER", "PAT"]
        let edge: (Character?) -> Bool = { $0 == nil || !($0!.isLetter) }
        return words.contains { word in
            // "KEY" alone would match "KEYBOARD"; require it at a word edge. Every occurrence counts:
            // in "SSH_KEYRING_KEY" the first is inside "KEYRING", the last one is the key.
            var searchStart = upper.startIndex
            while let range = upper.range(of: word, range: searchStart..<upper.endIndex) {
                let before = range.lowerBound == upper.startIndex ? nil : upper[upper.index(before: range.lowerBound)]
                let after = range.upperBound == upper.endIndex ? nil : upper[range.upperBound]
                if edge(before) && edge(after) { return true }
                searchStart = upper.index(after: range.lowerBound)
            }
            return false
        }
    }

    /// A shell value: a double-quoted string with backslash escapes, a single-quoted string, or a bare word.
    static let valuePattern = #"("(?:[^"\\]|\\.)*"|'[^']*'|[^\s;&|]+)"#

    /// A value that looks like a generated secret: a known token prefix, or a long run of letters and
    /// digits with no path or word structure.
    static func looksLikeSecret(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        let prefixes = ["sk-", "sk_", "pk_", "ghp_", "gho_", "ghs_", "github_pat_", "glpat-", "xoxb-", "xoxp-", "AKIA", "AIza", "eyJ", "lin_api_", "phc_", "phx_", "pplx-", "hf_", "r8_", "npm_", "vercel_", "rk_"]
        if prefixes.contains(where: { trimmed.hasPrefix($0) }) && trimmed.count >= 12 { return true }
        guard trimmed.count >= 24 else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_=+"))
        guard trimmed.unicodeScalars.allSatisfy(allowed.contains) else { return false }
        let digits = trimmed.filter(\.isNumber).count
        let letters = trimmed.filter(\.isLetter).count
        return digits >= 3 && letters >= 3
    }

    /// Redacts the secrets in a shell command or one line of a startup file:
    /// `NAME=value` with a secret-sounding name, `--token value` and `--api-key=value`, URL query values
    /// with secret names, `Authorization: Bearer …`, and anything that looks like a generated token.
    static func redactCommand(_ text: String) -> String {
        var result = text
        // NAME=value and export NAME="value"
        result = replace(in: result, pattern: #"([A-Za-z_][A-Za-z0-9_]*)="# + valuePattern) { groups in
            let name = groups[1], value = groups[2]
            return isSecretName(name) || looksLikeSecret(value) ? "\(name)=\(mask)" : groups[0]
        }
        // --flag value / --flag=value, with any run of whitespace before the value
        result = replace(in: result, pattern: #"(--?[A-Za-z][A-Za-z0-9-]*)(=|\s+)"# + valuePattern) { groups in
            let flag = groups[1].replacingOccurrences(of: "-", with: "_")
            return isSecretName(flag) && groups[3] != mask ? "\(groups[1])\(groups[2])\(mask)" : groups[0]
        }
        // Authorization headers
        result = replace(in: result, pattern: #"(?i)(bearer|basic|token)\s+([A-Za-z0-9._~+/=-]{8,})"#) { groups in
            "\(groups[1]) \(mask)"
        }
        result = redactURL(result)
        // Any remaining word that looks like a token.
        result = replace(in: result, pattern: #"[A-Za-z0-9_\-+=]{12,}"#) { groups in
            looksLikeSecret(groups[0]) ? mask : groups[0]
        }
        return result
    }

    /// Redacts an argument list one element at a time, before anything joins or quotes it:
    /// `--password=correct horse` as one element, and `--password` followed by its value as two.
    static func redactArguments(_ arguments: [String]) -> [String] {
        var result: [String] = []
        var maskNext = false
        for argument in arguments {
            if maskNext {
                result.append(mask)
                maskNext = false
                continue
            }
            if argument.hasPrefix("-") {
                let flag = argument.drop { $0 == "-" }
                if let eq = flag.firstIndex(of: "=") {
                    let name = String(flag[..<eq])
                    if isSecretName(name.replacingOccurrences(of: "-", with: "_")) {
                        result.append(String(argument.prefix(argument.count - flag.count)) + name + "=" + mask)
                        continue
                    }
                } else if isSecretName(String(flag).replacingOccurrences(of: "-", with: "_")) {
                    result.append(argument)
                    maskNext = true
                    continue
                }
            } else if let eq = argument.firstIndex(of: "="), isSecretName(String(argument[..<eq])) {
                result.append(String(argument[..<eq]) + "=" + mask)
                continue
            }
            result.append(redactCommand(argument))
        }
        return result
    }

    /// Hides query values whose name sounds secret, and any user:password in a URL of any scheme
    /// (https, postgresql, redis, mongodb+srv…).
    static func redactURL(_ text: String) -> String {
        var result = replace(in: text, pattern: #"([?&])([A-Za-z0-9_\-]+)=([^&\s"']+)"#) { groups in
            isSecretName(groups[2]) || looksLikeSecret(groups[3]) ? "\(groups[1])\(groups[2])=\(mask)" : groups[0]
        }
        result = replace(in: result, pattern: #"([A-Za-z][A-Za-z0-9+.-]*://)([^/\s:@]*):([^/\s@]+)@"#) { groups in
            "\(groups[1])\(groups[2]):\(mask)@"
        }
        return result
    }

    private static func replace(in text: String, pattern: String, _ transform: ([String]) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        var output = ""
        var last = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            output += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            let groups = (0..<match.numberOfRanges).map { index -> String in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : ns.substring(with: range)
            }
            output += transform(groups)
            last = match.range.location + match.range.length
        }
        output += ns.substring(from: last)
        return output
    }
}
