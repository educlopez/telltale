import Testing
import AppKit
@testable import Telltale

struct ToolBrandTests {
    @Test func everyBrandHasALogo() throws {
        for brand in ToolBrand.all {
            #expect(NSImage(named: brand.assetName) != nil, "\(brand.id) has no image in Brands.xcassets")
        }
    }

    @Test func idsAreUnique() {
        #expect(Set(ToolBrand.all.map(\.id)).count == ToolBrand.all.count)
    }

    @Test func detectsTheExecutableByItsLastPathComponent() {
        #expect(ToolBrand.detect(["/opt/homebrew/bin/node", "/Users/jane/bin/digest.js"])?.id == "nodejs")
        #expect(ToolBrand.detect(["/usr/local/bin/brew", "upgrade"])?.id == "homebrew")
        #expect(ToolBrand.detect(commandLine: "/usr/bin/rclone sync ~/Photos remote:photos")?.id == "rclone")
    }

    @Test func anAgentWinsOverTheRuntimeThatStartsIt() {
        #expect(ToolBrand.detect(["/bin/zsh", "-lc", "node prep.js && claude -p 'summarise the inbox'"])?.id == "claude")
        #expect(ToolBrand.detect(commandLine: "cd ~/site && npx vercel deploy --prod")?.id == "vercel")
    }

    @Test func wordsInsidePathsDoNotCount() {
        #expect(ToolBrand.detect(["/bin/bash", "/Users/jane/claude-tools/backup.sh"]) == nil)
        #expect(ToolBrand.detect(["/bin/sh", "/Users/jane/.claude/hooks/notify.sh"]) == nil)
    }

    @Test func plainShellScriptsBelongToNobody() {
        #expect(ToolBrand.detect(["/bin/bash", "/Users/jane/bin/tidy-downloads.sh"]) == nil)
    }

    @Test func darkBrandsGetALightGlyph() throws {
        let codex = try #require(ToolBrand.named("codex"))
        #expect(codex.luminance < 0.2)
    }
}
