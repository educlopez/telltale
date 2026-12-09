import Foundation

/// The symbol and colour for a routine, guessed from what it does: its label and the name of its script.
/// "com.jane.backup-photos" gets a drive on blue, "download-invoices" a receipt on green.
nonisolated struct RoutineGlyph: Equatable, Sendable {
    enum Hue: String, Sendable, CaseIterable {
        case red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray
    }

    let symbol: String
    let hue: Hue

    /// First match wins, so the more specific words come first.
    static let rules: [(words: [String], glyph: RoutineGlyph)] = [
        (["granola", "transcript", "ingest", "summarize"], .init(symbol: "text.bubble.fill", hue: .green)),
        (["invoice", "factura", "receipt", "billing", "expense", "gasto"], .init(symbol: "doc.text.fill", hue: .green)),
        (["backup", "copia", "snapshot-db", "archive", "rsync", "timemachine"], .init(symbol: "externaldrive.fill", hue: .blue)),
        (["calendar", "calendario", "agenda", "meeting", "reunion"], .init(symbol: "calendar", hue: .red)),
        (["inbox", "tidy", "organize", "ordenar", "sort", "clean", "limpiar", "cleanup"], .init(symbol: "tray.full.fill", hue: .mint)),
        (["download", "descargar", "fetch", "scrape", "crawl"], .init(symbol: "arrow.down.circle.fill", hue: .indigo)),
        (["sync", "mirror", "replicate"], .init(symbol: "arrow.triangle.2.circlepath", hue: .teal)),
        (["mail", "email", "gmail", "newsletter"], .init(symbol: "envelope.fill", hue: .cyan)),
        (["photo", "image", "foto", "picture", "camera"], .init(symbol: "photo.fill", hue: .orange)),
        (["report", "stats", "analytics", "metrics", "weekly", "summary", "informe"], .init(symbol: "chart.bar.fill", hue: .purple)),
        (["note", "notes", "notas", "journal", "obsidian", "wiki", "brain"], .init(symbol: "note.text", hue: .yellow)),
        (["git", "repo", "github", "worktree", "commit"], .init(symbol: "arrow.triangle.branch", hue: .orange)),
        (["ai", "llm", "claude", "codex", "agent", "gpt", "prompt"], .init(symbol: "sparkles", hue: .purple)),
        (["draft", "post", "tweet", "social", "publish", "blog"], .init(symbol: "paperplane.fill", hue: .blue)),
        (["triage", "review", "submission", "form", "tally"], .init(symbol: "checklist", hue: .pink)),
        (["deploy", "build", "release", "ci"], .init(symbol: "hammer.fill", hue: .gray)),
        (["server", "api", "web", "http", "pipeline", "host"], .init(symbol: "server.rack", hue: .indigo)),
        (["music", "spotify", "audio", "podcast"], .init(symbol: "music.note", hue: .pink)),
        (["video", "render", "film"], .init(symbol: "video.fill", hue: .red)),
        (["update", "upgrade", "brew", "outdated"], .init(symbol: "arrow.up.circle.fill", hue: .blue)),
        (["security", "password", "key", "vault", "1password"], .init(symbol: "lock.fill", hue: .gray)),
        (["cache", "temp", "trash", "purge", "prune"], .init(symbol: "trash.fill", hue: .brown)),
        (["night", "sleep", "dark"], .init(symbol: "moon.fill", hue: .indigo)),
        (["morning", "daily", "brief", "digest"], .init(symbol: "sun.max.fill", hue: .orange)),
    ]

    /// Splits "com.jane.download-invoices" and "/Users/x/bin/sync_notes.sh" into words.
    static func words(in text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }

    static func match(label: String, target: String) -> RoutineGlyph? {
        let name = (target as NSString).lastPathComponent
        // The label's reverse-DNS prefix ("com", the author) says nothing about the job.
        let labelWords = words(in: label).dropFirst(2)
        let all = Array(labelWords) + words(in: (name as NSString).deletingPathExtension)
        for rule in rules where rule.words.contains(where: { word in all.contains(word) || all.contains(where: { $0.hasPrefix(word) && word.count >= 4 }) }) {
            return rule.glyph
        }
        return nil
    }
}
