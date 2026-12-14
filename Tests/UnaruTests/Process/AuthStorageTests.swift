// AuthStorageTests.swift

import Foundation
import Testing

@Suite(.serialized)
struct AuthStorageTests {
    @Test
    func credentialsAllowBlankLinesCommentsAndCRLF() throws {
        let cli = try CLIFixture()
        try cli.saveSession()
        try cli.saveCredentials("# Kite Connect\r\n\r\n  " + CLIFixture.credentials.replacing("\n", with: "\r\n"))
        try cli.success([])
        #expect(try cli.output(["orders", "--json"]) == "[]\n")
        let auth = "token \(CLIFixture.key):\(CLIFixture.token)"
        #expect(try cli.requests() == [["method": "GET", "url": "https://api.kite.trade/orders", "authorization": auth]])
    }

    enum InvalidState: CaseIterable {
        case duplicate, permissions, acl, symlink, directory, token
    }

    @Test(arguments: InvalidState.allCases)
    func refusesInvalidStateBeforeContactingKite(_ state: InvalidState) throws {
        let cli = try CLIFixture()
        try cli.saveSession()
        try cli.success([])
        var expected = "Use a regular file owned by you with permissions 600"
        switch state {
            case .duplicate:
                try cli.saveCredentials(CLIFixture.credentials + "KITE_API_SECRET=\(CLIFixture.secret)\n")
                expected = "Invalid Unaru .env"

            case .permissions:
                try #require(chmod(cli.env.path, 0o644) == 0)

            case .acl:
                let result = try runCommand(URL(fileURLWithPath: "/bin/chmod"), ["+a", "everyone allow read", cli.env.path])
                try #require(result.status == 0, "\(result.stderr)")

            case .symlink:
                let target = cli.auth.appending(path: "target")
                try FileManager.default.moveItem(at: cli.env, to: target)
                try FileManager.default.createSymbolicLink(at: cli.env, withDestinationURL: target)

            case .directory:
                try #require(chmod(cli.auth.path, 0o755) == 0)
                expected = "owned by you with permissions"

            case .token:
                try #require(chmod(cli.tokenFile.path, 0o644) == 0)
                expected = "owned by you with permissions"
        }
        try cli.run(["orders", "--json"]).checkFailure(expected)
        #expect(try cli.requests().isEmpty)
    }
}
