//
//  SessionVerificationFixtures.swift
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

func savedVerificationSession() throws -> MemoryAuthStore {
    let store = MemoryAuthStore()
    try store.saveCredentials(ApplicationCredentials(apiKey: "test-key", apiSecret: "test-secret"))
    try store.saveAccessToken("test-access")
    return store
}

func runStatus(store: MemoryAuthStore, terminal: TestTerminal, kite: KiteSessionClient) async throws {
    let command = try #require(try Unaru.parseAsRoot(["auth", "status"]) as? Auth.Status)
    try await command.run(store: store, terminal: terminal, kite: kite)
}

func expectAuthFailure(_ message: String, operation: () async throws -> Void) async {
    do {
        try await operation()
        Issue.record("Expected Auth command to fail.")
    } catch {
        #expect(Unaru.message(for: error) == message)
        #expect(Unaru.exitCode(for: error) != .success)
    }
}

func profileClient(_ stub: ProfileStub.Type) -> KiteSessionClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [stub]
    return KiteSessionClient(session: URLSession(configuration: configuration))
}

class ProfileStub: URLProtocol, @unchecked Sendable {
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

final class ActiveProfile: ProfileStub, @unchecked Sendable {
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

final class RejectedProfile: ProfileStub, @unchecked Sendable {
    override func startLoading() {
        respond(status: 403, body: """
        {"status":"error","error_type":"TokenException","message":"Rejected access token test-access"}
        """)
    }
}

final class TimedOutProfile: ProfileStub, @unchecked Sendable {
    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
    }
}

final class ForbiddenProfile: ProfileStub, @unchecked Sendable {
    override func startLoading() {
        respond(status: 403, body: """
        {"status":"error","error_type":"PermissionException","message":"Forbidden"}
        """)
    }
}

final class UnexpectedProfile: ProfileStub, @unchecked Sendable {
    override func startLoading() {
        Issue.record("A signed-out operator has no session to verify.")
        client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
    }
}
