//
//  LoginSessionTests.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser
import Testing
@testable import Unaru

extension LoginTests {
    @Test func loginReusesVerifiedSessionWithoutOpeningBrowser() async throws {
        let store = try savedVerificationSession()
        let terminal = TestTerminal()
        let command = try #require(try Unaru.parseAsRoot(["auth", "login"]) as? Auth.Login)

        try await command.run(
            store: store,
            terminal: terminal,
            kite: profileClient(ActiveProfile.self),
            openBrowser: { _ in
                Issue.record("A verified Kite Session should skip browser sign-in.")
                return false
            }
        )
        try await runStatus(store: store, terminal: terminal, kite: profileClient(ActiveProfile.self))

        #expect(terminal.output == ["Signed in as AB1234.", "Signed in as AB1234."])
    }

    @Test func loginStartsBrowserSignInAfterKiteRejectsTheSavedSession() async throws {
        let store = try savedVerificationSession()
        let terminal = TestTerminal()
        let command = try #require(try Unaru.parseAsRoot(["auth", "login"]) as? Auth.Login)

        await expectAuthFailure(
            "Could not open Kite in your default browser. Run unaru auth login --no-browser to open the link yourself."
        ) {
            try await command.run(
                store: store,
                terminal: terminal,
                kite: profileClient(RejectedProfile.self),
                openBrowser: { url in
                    #expect(url.host == "kite.zerodha.com")
                    return false
                }
            )
        }
        await expectAuthFailure("Signed out. Run unaru auth login to sign in.") {
            try await runStatus(store: store, terminal: terminal, kite: profileClient(UnexpectedProfile.self))
        }
    }

    @Test func loginPreservesTheSessionAndSkipsTheBrowserWhenVerificationIsInconclusive() async throws {
        let store = try savedVerificationSession()
        let terminal = TestTerminal()
        let command = try #require(try Unaru.parseAsRoot(["auth", "login"]) as? Auth.Login)

        await expectAuthFailure("Could not verify the Kite Session. Try again.") {
            try await command.run(
                store: store,
                terminal: terminal,
                kite: profileClient(ForbiddenProfile.self),
                openBrowser: { _ in
                    Issue.record("An inconclusive verification should skip browser sign-in.")
                    return false
                }
            )
        }
        #expect(terminal.output.isEmpty)

        try await runStatus(store: store, terminal: terminal, kite: profileClient(ActiveProfile.self))
        #expect(terminal.output == ["Signed in as AB1234."])
    }
}
