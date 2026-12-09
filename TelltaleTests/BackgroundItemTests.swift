import Foundation
import Testing
@testable import Telltale

@Suite("Login items (sfltool dumpbtm)")
struct BackgroundItemParserTests {
    /// The shape `sfltool dumpbtm` prints on macOS 26, trimmed.
    let sample = """
    ========================
     Records for UID -2 : FFFFEEEE-DDDD-CCCC-BBBB-AAAAFFFFFFFE
    ========================

     Items:

     #1:
                     UUID: AAAA0000-0000-0000-0000-000000000001
                     Name: Daemon Owner
                     Type: app (0x2)
              Disposition: [enabled, allowed, notified] (0xb)
               Identifier: 2.com.example.owner
                      URL: /Applications/Owner.app

    ========================
     Records for UID 501 : 45056724-9F0D-4CAE-8609-43F1A9D8FC5A
    ========================

     Items:

     #1:
                     UUID: 00000000-0000-0000-0000-000000000001
                     Name: (null)
                     Type: developer (0x20)
              Disposition: [enabled, allowed, visible, notified] (0xb)
               Identifier: Example Inc.

     #2:
                     UUID: 00000000-0000-0000-0000-000000000002
                     Name: Password Manager
           Developer Name: Example Inc.
          Team Identifier: ABCDE12345
                     Type: app (0x2)
                    Flags: [  ] (0)
              Disposition: [enabled, allowed, notified] (0xb)
               Identifier: 2.com.example.passwords
                      URL: /Applications/Password Manager.app
        Bundle Identifier: com.example.passwords
      Embedded Item Identifiers:
        #1: 4.com.example.passwords.helper

     #3:
                     UUID: 00000000-0000-0000-0000-000000000003
                     Name: Password Helper
                     Type: login item (0x4)
              Disposition: [enabled, allowed, notified] (0xb)
               Identifier: 4.com.example.passwords.helper
                      URL: Contents/Library/LoginItems/Password Helper.app
        Parent Identifier: 2.com.example.passwords

     #4:
                     UUID: 00000000-0000-0000-0000-000000000004
                     Name: Chat
                     Type: app (0x2)
              Disposition: [disabled, allowed, not notified] (0x2)
               Identifier: 2.com.example.chat
                      URL: /Applications/Chat.app

     #5:
                     UUID: 00000000-0000-0000-0000-000000000005
                     Name: Chat - background tasks
                     Type: background tasks (0x2000)
              Disposition: [enabled, allowed, notified] (0xb)
               Identifier: 32.com.example.chat
                      URL: (null)
        Parent Identifier: 2.com.example.chat

     #6:
                     UUID: 00000000-0000-0000-0000-000000000006
                     Name: zsh
                     Type: legacy agent (0x10008)
              Disposition: [disabled, allowed, notified] (0xa)
               Identifier: 8.com.jane.tidy-downloads
                      URL: /Users/501/Library/LaunchAgents/com.jane.tidy-downloads.plist
        Parent Identifier: Unknown Developer

     #7:
                     UUID: 00000000-0000-0000-0000-000000000007
                     Name: Preview Extension
                     Type: quicklook (0x800)
              Disposition: [enabled, allowed, notified] (0xb)
               Identifier: 2048.com.example.preview
                      URL: file:///Applications/Chat.app/Contents/PlugIns/Preview.appex/
    """

    @Test func readsOnlyTheUsersRecords() {
        let items = BackgroundItemParser.parse(sample, uid: 501, home: "/Users/jane")
        #expect(!items.contains { $0.name == "Daemon Owner" })
        // Developer and Quick Look records are not background items.
        #expect(items.map(\.name) == ["Password Manager", "Password Helper", "Chat", "Chat - background tasks", "zsh"])
    }

    @Test func kindsAndStates() throws {
        let items = BackgroundItemParser.parse(sample, uid: 501, home: "/Users/jane")
        let app = try #require(items.first { $0.name == "Password Manager" })
        #expect(app.kind == .app)
        #expect(app.opensAtLogin)
        #expect(app.developer == "Example Inc.")
        #expect(app.bundleIdentifier == "com.example.passwords")
        let chat = try #require(items.first { $0.name == "Chat" })
        #expect(!chat.opensAtLogin)
        let legacy = try #require(items.first { $0.name == "zsh" })
        #expect(legacy.kind == .agent)
        #expect(legacy.isLegacy)
        #expect(!legacy.isEnabled)
    }

    @Test func resolvesPathsAndParents() throws {
        let items = BackgroundItemParser.parse(sample, uid: 501, home: "/Users/jane")
        let helper = try #require(items.first { $0.name == "Password Helper" })
        #expect(helper.path == "/Applications/Password Manager.app/Contents/Library/LoginItems/Password Helper.app")
        #expect(helper.parentName == "Password Manager")
        #expect(helper.iconPath == helper.path)

        let task = try #require(items.first { $0.kind == .backgroundTask })
        #expect(task.path == nil)
        #expect(task.displayName == "Chat")
        #expect(task.iconPath == "/Applications/Chat.app")

        // The database writes /Users/<uid>/ in place of the home folder.
        let legacy = try #require(items.first { $0.name == "zsh" })
        #expect(legacy.path == "/Users/jane/Library/LaunchAgents/com.jane.tidy-downloads.plist")
        #expect(legacy.displayName == "Tidy downloads")
        #expect(legacy.parentName == nil)
    }

    @Test func unknownUserHasNoItems() {
        #expect(BackgroundItemParser.parse(sample, uid: 777).isEmpty)
    }
}
