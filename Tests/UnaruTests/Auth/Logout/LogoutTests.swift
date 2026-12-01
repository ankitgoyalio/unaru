//
//  LogoutTests.swift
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

struct LogoutTests {
    @Test func logoutRevokesSavedSessionAndPreservesApplicationCredentials() async throws {
        let store = try savedSession()
        let terminal = LogoutTerminal()

        try await logout(store: store, terminal: terminal, respondingWith: KiteLogoutStub.self)

        #expect(try store.loadAccessToken() == nil)
        #expect(try store.loadCredentials() == ApplicationCredentials(apiKey: "test-key", apiSecret: "test-secret"))
        #expect(terminal.output == ["Signed out of Kite."])
    }

    @Test func repeatedLogoutSucceedsWithoutContactingKite() async throws {
        let store = try savedSession()
        let terminal = LogoutTerminal()
        try await logout(store: store, terminal: terminal, respondingWith: KiteLogoutStub.self)

        try await logout(store: store, terminal: terminal, respondingWith: UnexpectedLogoutRequest.self)

        #expect(terminal.output == ["Signed out of Kite.", "No Kite Session is saved."])
    }

    @Test func tokenExceptionClearsAlreadyInvalidSession() async throws {
        let store = try savedSession()
        let terminal = LogoutTerminal()

        try await logout(store: store, terminal: terminal, respondingWith: InvalidTokenStub.self)

        #expect(try store.loadAccessToken() == nil)
        #expect(terminal.output == ["Signed out of Kite."])
    }

    @Test(arguments: [TimedOutLogoutStub.self, UnconfirmedLogoutStub.self, ForbiddenLogoutStub.self] as [URLProtocol.Type])
    func unconfirmedLogoutKeepsSavedSessionForRetry(stub: URLProtocol.Type) async throws {
        let store = try savedSession()
        let terminal = LogoutTerminal()

        do {
            try await logout(store: store, terminal: terminal, respondingWith: stub)
            Issue.record("Expected logout to fail without confirmation from Kite.")
        } catch {
            #expect(Unaru.exitCode(for: error) != .success)
            #expect(Unaru.message(for: error) == "Kite could not confirm logout. Run unaru auth logout to retry.")
        }
        #expect(try store.loadAccessToken() == "test-access")
        #expect(terminal.output.isEmpty)

        try await logout(store: store, terminal: terminal, respondingWith: KiteLogoutStub.self)

        #expect(try store.loadAccessToken() == nil)
        #expect(terminal.output == ["Signed out of Kite."])
    }

    private func savedSession() throws -> MemoryAuthStore {
        let store = MemoryAuthStore()
        try store.saveCredentials(ApplicationCredentials(apiKey: "test-key", apiSecret: "test-secret"))
        try store.saveAccessToken("test-access")
        return store
    }

    private func logout(
        store: MemoryAuthStore, terminal: LogoutTerminal, respondingWith stub: URLProtocol.Type
    ) async throws {
        let command = try #require(try Unaru.parseAsRoot(["auth", "logout"]) as? Auth.Logout)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [stub]
        let kite = KiteSessionClient(session: URLSession(configuration: configuration))
        try await command.run(store: store, terminal: terminal, kite: kite)
    }
}

private final class LogoutTerminal: AuthTerminal {
    private(set) var output: [String] = []

    func readCredentials() throws -> ApplicationCredentials {
        Issue.record("Logout must not prompt for application credentials.")
        throw AuthFailure("Unexpected credential prompt.")
    }

    func write(_ message: String) {
        output.append(message)
    }
}

private class KiteLogoutStub: URLProtocol, @unchecked Sendable {
    typealias Response = Result<(status: Int, body: String), URLError>

    class var response: Response {
        .success((200, #"{"status":"success","data":true}"#))
    }

    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func stopLoading() {}

    override final func startLoading() {
        guard let url = request.url else {
            Issue.record("Expected a Kite logout URL.")
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        #expect(url.scheme == "https")
        #expect(url.host == "api.kite.trade")
        #expect(url.path == "/session/token")
        #expect(request.httpMethod == "DELETE")
        #expect(request.value(forHTTPHeaderField: "X-Kite-Version") == "3")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        #expect(query?.count == 2)
        #expect(query?.contains(URLQueryItem(name: "api_key", value: "test-key")) == true)
        #expect(query?.contains(URLQueryItem(name: "access_token", value: "test-access")) == true)

        switch type(of: self).response {
        case .success(let (status, body)):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case let .failure(error):
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}

private final class InvalidTokenStub: KiteLogoutStub, @unchecked Sendable {
    override class var response: Response {
        .success((403, #"{"status":"error","error_type":"TokenException","message":"Incorrect api_key or access_token."}"#))
    }
}

private final class UnconfirmedLogoutStub: KiteLogoutStub, @unchecked Sendable {
    override class var response: Response {
        .success((200, #"{"status":"success","data":false}"#))
    }
}

private final class ForbiddenLogoutStub: KiteLogoutStub, @unchecked Sendable {
    override class var response: Response {
        .success((403, #"{"status":"error","error_type":"UserException","message":"Could not revoke test-access."}"#))
    }
}

private final class TimedOutLogoutStub: KiteLogoutStub, @unchecked Sendable {
    override class var response: Response {
        .failure(URLError(.timedOut))
    }
}

private final class UnexpectedLogoutRequest: URLProtocol, @unchecked Sendable {
    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func stopLoading() {}

    override func startLoading() {
        Issue.record("Logout without a saved Access Token must not contact Kite.")
        client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
    }
}
