import Foundation
import Testing
@testable import Telltale

/// Asks every CLI found on this Mac for one word, with the exact arguments the app uses, to prove the
/// flags work. Only runs when /tmp/telltale-live-ai exists: each test is a real (tiny) AI call.
@Suite("Live AI", .enabled(if: FileManager.default.fileExists(atPath: "/tmp/telltale-live-ai")), .serialized)
struct LiveAITests {
    @Test func everyDetectedCLIRepliesOK() async throws {
        let found = await AIRunner.detectAll()
        try #require(!found.isEmpty, "no CLI found")
        for cli in found {
            do {
                let reply = try await AIRunner.ask(cli, prompt: "Reply with the single word OK and nothing else.")
                let word = reply.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).uppercased()
                #expect(word == "OK", "\(cli.displayName) replied: \(reply)")
            } catch {
                Issue.record("\(cli.displayName) at \(cli.path) failed: \(error.localizedDescription)")
            }
        }
    }
}
