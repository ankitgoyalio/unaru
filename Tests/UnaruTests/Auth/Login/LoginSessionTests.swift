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
    @Test func loginReusesVerifiedSessionWithoutPrintingLink() async throws {
        let store = try savedVerificationSession()
        let terminal = TestTerminal()
        let command = try #require(try Unaru.parseAsRoot(["auth", "login"]) as? Auth.Login)

        try await command.run(
            store: store,
            terminal: terminal,
            kite: profileClient(ActiveProfile.self)
        )
        try await runStatus(store: store, terminal: terminal, kite: profileClient(ActiveProfile.self))

        #expect(terminal.output == ["Signed in as AB1234.", "Signed in as AB1234."])
    }

    @Test func loginPrintsSignInLinkAfterKiteRejectsTheSavedSession() async throws {
        let store = try savedVerificationSession()
        let terminal = TestTerminal()
        let command = try #require(try Unaru.parseAsRoot(["auth", "login"]) as? Auth.Login)

        await expectAuthFailure("Kite sign-in timed out. Run unaru auth login to try again.") {
            try await command.run(
                store: store,
                terminal: terminal,
                kite: profileClient(RejectedProfile.self),
                timeout: .milliseconds(100)
            )
        }
        #expect(terminal.output.contains { $0.hasPrefix("https://kite.zerodha.com/connect/login?") })
        await expectAuthFailure("Signed out. Run unaru auth login to sign in.") {
            try await runStatus(store: store, terminal: terminal, kite: profileClient(UnexpectedProfile.self))
        }
    }

    @Test func loginPreservesTheSessionAndSkipsTheSignInLinkWhenVerificationIsInconclusive() async throws {
        let store = try savedVerificationSession()
        let terminal = TestTerminal()
        let command = try #require(try Unaru.parseAsRoot(["auth", "login"]) as? Auth.Login)

        await expectAuthFailure("Could not verify the Kite Session. Try again.") {
            try await command.run(
                store: store,
                terminal: terminal,
                kite: profileClient(ForbiddenProfile.self)
            )
        }
        #expect(terminal.output.isEmpty)

        try await runStatus(store: store, terminal: terminal, kite: profileClient(ActiveProfile.self))
        #expect(terminal.output == ["Signed in as AB1234."])
    }
}
