// LoginProcessTests.swift

import Foundation
import Testing
@testable import Unaru

private let pastePrompt = "paste its full URL here and press Return"

private extension CLIFixture {
    func prepareLogin() throws {
        try saveCredentials()
        try success([
            "user_id": "AB1234", "user_name": "Test User", "user_shortname": "Test",
            "email": "test@example.com", "user_type": "individual", "broker": "ZERODHA",
            "exchanges": [], "products": [], "order_types": [],
            "api_key": Self.key, "access_token": Self.token, "public_token": "test-public",
            "login_time": "2026-12-01 12:00:00", "meta": ["demat_consent": ""]
        ] as Object)
    }

    func checkExchange() throws {
        #expect(try requests() == [["method": "POST", "url": "https://api.kite.trade/session/token"]])
    }

    func checkLogin(_ text: String) throws {
        #expect(Self.privateOutput(text, login: true))
        #expect(text.contains("Signed in as AB1234."))
        try checkExchange()
        try checkSession()
    }

    func checkBusy(_ command: String, input: FileHandle = .nullDevice) throws {
        let result = try run(["auth", command], input: input)
        #expect(result.status == 1)
        result.checkFailure("Another Unaru auth command is running.")
    }
}

private func callback(_ text: String) throws -> String {
    let link = try #require(text.split(whereSeparator: \.isNewline).first { $0.hasPrefix(CLIFixture.link) })
    let query = try #require(URLComponents(string: String(link))?.queryItems)
    let redirects = query.filter { $0.name == "redirect_params" }
    try #require(redirects.count == 1)
    let params = try #require(redirects.first?.value)
    let states = try #require(URLComponents(string: "?\(params)")?.queryItems?.filter { $0.name == "state" })
    try #require(states.count == 1)
    let state = try #require(states.first?.value)
    return "http://127.0.0.1:8765/kite/callback?request_token=\(CLIFixture.requestToken)&status=success&state=\(state)"
}

private func visitCallback(_ text: String) async throws {
    let url = try #require(URL(string: callback(text)))
    let (_, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 5))
    #expect((response as? HTTPURLResponse)?.statusCode == 200)
}

extension LoginTests {
    @Test
    func loginHidesCredentialsAndControlCReleasesPortAndLock() throws {
        let cli = try CLIFixture()
        let terminal = try LoginTerminal(cli)
        try terminal.output.read(until: "Kite Connect API key: ")
        #expect(try !terminal.echo())
        try terminal.send(CLIFixture.key + "\n")
        try terminal.output.read(until: "Kite Connect API secret: ")
        #expect(try !terminal.echo())
        try terminal.send(CLIFixture.secret + "\n")
        try terminal.output.read(until: pastePrompt)
        #expect(try !terminal.echo())
        try cli.checkBusy("status")
        try terminal.send("\u{03}")
        try terminal.finish(status: 1)
        #expect(try terminal.echo())
        #expect(terminal.output.text.contains("Kite sign-in was cancelled."))
        #expect(try String(contentsOf: cli.env, encoding: .utf8) == CLIFixture.credentials)
        #expect(try permissions(cli.auth) == 0o700)
        #expect(try permissions(cli.env) == 0o600)
        let listener = try KiteCallbackListener()
        defer { listener.close() }
        let busy = try cli.run(["auth", "login"])
        #expect(busy.status == 1)
        busy.checkFailure("Port 8765 is already in use.")
        let status = try cli.run(["auth", "status"])
        #expect(status.status == 1)
        status.checkFailure("Signed out.")
        #expect(try cli.output(["auth", "logout"]) == "No Kite Session is saved.\n")
    }

    @Test
    func loginPrivacyExemptsOnlyThePublicKeyOnTheLink() {
        let link = CLIFixture.link + "api_key=" + CLIFixture.key
        #expect(CLIFixture.privateOutput(link + "\nSigned in.\n", login: true))
        for secret in [CLIFixture.secret, CLIFixture.token, CLIFixture.requestToken] {
            #expect(!CLIFixture.privateOutput(link + "&extra=" + secret, login: true))
        }
        #expect(!CLIFixture.privateOutput(link + "\n" + CLIFixture.key, login: true))
    }

    @Test
    func loginRejectsInvalidAndStalePastesThenAcceptsLongCallback() throws {
        let cli = try CLIFixture()
        try cli.prepareLogin()
        let terminal = try LoginTerminal(cli)
        try terminal.output.read(until: pastePrompt)
        #expect(try !terminal.echo())
        let url = try callback(terminal.output.text)
        for invalid in [url.replacing("127.0.0.1", with: "localhost"), url + "&state=duplicate",
                        url.replacing("state=", with: "state=old-"), CLIFixture.link + "v=3"] {
            let start = terminal.output.text.endIndex
            try terminal.send(invalid + "\n")
            try terminal.output.read(until: "That URL does not match this sign-in attempt.")
            #expect(try cli.requests().isEmpty)
            #expect(!terminal.output.text[start...].contains(invalid))
        }
        try terminal.send(url + "&extra=" + String(repeating: "a", count: 1800) + "\n")
        try terminal.finish(status: 0)
        try cli.checkLogin(terminal.output.text)
    }

    @Test(arguments: [false, true])
    func loginAcceptsLoopbackWhilePromptIsOpenOrAfterEOF(closeInput: Bool) async throws {
        let cli = try CLIFixture()
        try cli.prepareLogin()
        let terminal = try LoginTerminal(cli)
        try terminal.output.read(until: pastePrompt)
        if closeInput {
            try terminal.send("\u{04}")
            try terminal.output.read(until: "Waiting for the browser callback")
        }
        try await visitCallback(terminal.output.text)
        try terminal.finish(status: 0)
        try cli.checkLogin(terminal.output.text)
    }

    @Test(arguments: [false, true])
    func loginFallsBackToPasteOnBusyPort(closeInput: Bool) throws {
        let listener = try KiteCallbackListener()
        defer { listener.close() }
        let cli = try CLIFixture()
        try cli.prepareLogin()
        let terminal = try LoginTerminal(cli)
        try terminal.output.read(until: pastePrompt)
        #expect(terminal.output.text.contains("Open the link on another device"))
        #expect(try !terminal.echo())
        if closeInput {
            try terminal.send("\u{04}")
            try terminal.finish(status: 1)
            #expect(terminal.output.text.contains("Retry from an interactive terminal or free port 8765"))
            #expect(try cli.requests().isEmpty)
        } else {
            try terminal.send(callback(terminal.output.text) + "\n")
            try terminal.finish(status: 0)
            try cli.checkLogin(terminal.output.text)
        }
    }

    @Test
    func loginAcceptsLoopbackWithRedirectedInput() async throws {
        let cli = try CLIFixture()
        try cli.prepareLogin()
        let login = try PipedAuth(cli, command: "login")
        try login.output.read(until: CLIFixture.link)
        if !login.output.text.hasSuffix("\n") { try login.output.read(until: "\n") }
        try await visitCallback(login.output.text)
        let result = try login.finish()
        #expect(result.status == 0)
        #expect(result.stderr.isEmpty)
        #expect(!result.stdout.contains(pastePrompt))
        try cli.checkLogin(result.stdout)
    }

    @Test
    func loginRequiresFreshAttemptAfterFailedExchange() throws {
        let cli = try CLIFixture()
        try cli.saveCredentials()
        try cli.respond(["status": "error", "error_type": "TokenException", "message": CLIFixture.requestToken], status: 403)
        let terminal = try LoginTerminal(cli)
        try terminal.output.read(until: pastePrompt)
        try terminal.send(callback(terminal.output.text) + "\n")
        try terminal.finish(status: 1)
        #expect(terminal.output.text.contains("Run unaru auth login to try again."))
        try cli.checkExchange()
        #expect(!FileManager.default.fileExists(atPath: cli.tokenFile.path))
    }

    @Test
    func loginRejectsRemovedNoBrowserOption() throws {
        try CLIFixture().run(["auth", "login", "--no-browser"]).checkFailure("Unknown option '--no-browser'")
    }

    @Test(arguments: ["status", "logout"])
    func pendingKiteResponseExcludesOtherAuthCommands(_ command: String) throws {
        let cli = try CLIFixture()
        try cli.saveSession()
        let pending = try PipedAuth(cli, command: command)
        try pending.output.read(until: "Kite fixture received request.")
        for competing in ["status", "logout", "login"] { try cli.checkBusy(competing) }
        var master: Int32 = -1, slave: Int32 = -1
        try #require(openpty(&master, &slave, nil, nil, nil) == 0)
        defer { close(master); close(slave) }
        try cli.checkBusy("setup", input: FileHandle(fileDescriptor: slave))
        try pending.respond()
        let result = try pending.finish()
        let text = result.stdout + result.stderr
        #expect(CLIFixture.privateOutput(text))
        #expect(result.status == (command == "status" ? 1 : 0))
        #expect(text.contains(command == "status" ? "Kite Session expired or is invalid." : "Signed out of Kite."))
        let signedOut = try cli.run(["auth", "status"])
        #expect(signedOut.status == 1)
        signedOut.checkFailure("Signed out.")
    }
}
