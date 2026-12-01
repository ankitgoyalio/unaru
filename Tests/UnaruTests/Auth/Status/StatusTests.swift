//
//  StatusTests.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import Testing

struct StatusTests {
    @Test func statusDisplaysTheUserIDForAVerifiedSession() async throws {
        let store = try savedVerificationSession()
        let terminal = TestTerminal()

        try await runStatus(store: store, terminal: terminal, kite: profileClient(ActiveProfile.self))
        try await runStatus(store: store, terminal: terminal, kite: profileClient(ActiveProfile.self))

        #expect(terminal.output == ["Signed in as AB1234.", "Signed in as AB1234."])
    }

    @Test func statusReportsRejectedSessionThenReportsSignedOut() async throws {
        let store = try savedVerificationSession()
        let terminal = TestTerminal()

        await expectAuthFailure("Kite Session expired or is invalid. Run unaru auth login to sign in.") {
            try await runStatus(store: store, terminal: terminal, kite: profileClient(RejectedProfile.self))
        }
        await expectAuthFailure("Signed out. Run unaru auth login to sign in.") {
            try await runStatus(store: store, terminal: terminal, kite: profileClient(UnexpectedProfile.self))
        }
        #expect(terminal.output.isEmpty)
    }

    @Test func statusPreservesTheSessionWhenKiteTimesOut() async throws {
        let store = try savedVerificationSession()
        let terminal = TestTerminal()

        await expectAuthFailure("Could not verify the Kite Session. Try again.") {
            try await runStatus(store: store, terminal: terminal, kite: profileClient(TimedOutProfile.self))
        }
        #expect(terminal.output.isEmpty)

        try await runStatus(store: store, terminal: terminal, kite: profileClient(ActiveProfile.self))
        #expect(terminal.output == ["Signed in as AB1234."])
    }
}
