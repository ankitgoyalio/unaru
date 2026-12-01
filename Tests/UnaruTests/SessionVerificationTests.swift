//
//  SessionVerificationTests.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser
import Foundation
import Testing
@testable import Unaru

struct SessionVerificationTests {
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

        await expectAuthFailure("Could not open Kite in your default browser.") {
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

private func savedVerificationSession() throws -> MemoryAuthStore {
    let store = MemoryAuthStore()
    try store.saveCredentials(ApplicationCredentials(apiKey: "test-key", apiSecret: "test-secret"))
    try store.saveAccessToken("test-access")
    return store
}

private func runStatus(store: MemoryAuthStore, terminal: TestTerminal, kite: KiteSessionClient) async throws {
    let command = try #require(try Unaru.parseAsRoot(["auth", "status"]) as? Auth.Status)
    try await command.run(store: store, terminal: terminal, kite: kite)
}

private func expectAuthFailure(_ message: String, operation: () async throws -> Void) async {
    do {
        try await operation()
        Issue.record("Expected Auth command to fail.")
    } catch {
        #expect(Unaru.message(for: error) == message)
        #expect(Unaru.exitCode(for: error) != .success)
    }
}

private func profileClient(_ stub: ProfileStub.Type) -> KiteSessionClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [stub]
    return KiteSessionClient(session: URLSession(configuration: configuration))
}

private class ProfileStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func stopLoading() {}

    func respond(status: Int, body: String) {
        #expect(request.url?.absoluteString == "https://api.kite.trade/user/profile")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "token test-key:test-access")

        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private final class ActiveProfile: ProfileStub, @unchecked Sendable {
    override func startLoading() {
        respond(status: 200, body: """
        {"status":"success","data":{
            "user_id":"AB1234","user_type":"individual","email":"test@example.com",
            "user_name":"Test User","user_shortname":"Test","broker":"ZERODHA",
            "meta":{"demat_consent":""}
        }}
        """)
    }
}

private final class RejectedProfile: ProfileStub, @unchecked Sendable {
    override func startLoading() {
        respond(status: 403, body: """
        {"status":"error","error_type":"TokenException","message":"Rejected access token test-access"}
        """)
    }
}

private final class TimedOutProfile: ProfileStub, @unchecked Sendable {
    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
    }
}

private final class ForbiddenProfile: ProfileStub, @unchecked Sendable {
    override func startLoading() {
        respond(status: 403, body: """
        {"status":"error","error_type":"PermissionException","message":"Forbidden"}
        """)
    }
}

private final class UnexpectedProfile: ProfileStub, @unchecked Sendable {
    override func startLoading() {
        Issue.record("A signed-out operator has no session to verify.")
        client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
    }
}
