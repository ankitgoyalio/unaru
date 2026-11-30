import ArgumentParser
import Foundation
import Testing

@testable import Unaru

struct LogoutTests {
    @Test func logoutRevokesSavedSessionAndPreservesApplicationCredentials() async throws {
        let state = LogoutState(accessToken: "test-access")

        try await logout(state, respondingWith: KiteLogoutStub.self)

        #expect(try state.loadAccessToken() == nil)
        #expect(try state.loadCredentials() == ApplicationCredentials(apiKey: "test-key", apiSecret: "test-secret"))
        #expect(state.output == ["Signed out of Kite."])
    }

    @Test func repeatedLogoutSucceedsWithoutContactingKite() async throws {
        let state = LogoutState(accessToken: "test-access")
        try await logout(state, respondingWith: KiteLogoutStub.self)

        try await logout(state, respondingWith: UnexpectedLogoutRequest.self)

        #expect(state.output == ["Signed out of Kite.", "No Kite Session is saved."])
    }

    @Test func tokenExceptionClearsAlreadyInvalidSession() async throws {
        let state = LogoutState(accessToken: "test-access")

        try await logout(state, respondingWith: InvalidTokenStub.self)

        #expect(try state.loadAccessToken() == nil)
        #expect(state.output == ["Signed out of Kite."])
    }

    @Test(arguments: [TimedOutLogoutStub.self, UnconfirmedLogoutStub.self, ForbiddenLogoutStub.self] as [URLProtocol.Type])
    func unconfirmedLogoutKeepsSavedSessionForRetry(stub: URLProtocol.Type) async throws {
        let state = LogoutState(accessToken: "test-access")

        do {
            try await logout(state, respondingWith: stub)
            Issue.record("Expected logout to fail without confirmation from Kite.")
        } catch {
            #expect(Unaru.exitCode(for: error) != .success)
            #expect(Unaru.message(for: error) == "Kite could not confirm logout. Run unaru auth logout to retry.")
        }
        #expect(try state.loadAccessToken() == "test-access")
        #expect(state.output.isEmpty)

        try await logout(state, respondingWith: KiteLogoutStub.self)

        #expect(try state.loadAccessToken() == nil)
        #expect(state.output == ["Signed out of Kite."])
    }

    private func logout(_ state: LogoutState, respondingWith stub: URLProtocol.Type) async throws {
        let command = try #require(try Unaru.parseAsRoot(["auth", "logout"]) as? Auth.Logout)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [stub]
        let kite = KiteSessionClient(session: URLSession(configuration: configuration))
        try await command.run(store: state, terminal: state, kite: kite)
    }
}

private final class LogoutState: AuthStore, AuthTerminal {
    private var credentials = ApplicationCredentials(apiKey: "test-key", apiSecret: "test-secret")
    private var accessToken: String?
    private(set) var output: [String] = []

    init(accessToken: String?) {
        self.accessToken = accessToken
    }

    func loadCredentials() throws -> ApplicationCredentials? { credentials }
    func saveCredentials(_ credentials: ApplicationCredentials) throws { self.credentials = credentials }
    func loadAccessToken() throws -> String? { accessToken }
    func saveAccessToken(_ accessToken: String) throws { self.accessToken = accessToken }
    func clearAccessToken() throws { accessToken = nil }

    func readCredentials() throws -> ApplicationCredentials {
        Issue.record("Logout must not prompt for application credentials.")
        throw AuthFailure("Unexpected credential prompt.")
    }

    func write(_ message: String) { output.append(message) }
}

private class KiteLogoutStub: URLProtocol, @unchecked Sendable {
    class var response: (status: Int, body: String) { (200, #"{"status":"success","data":true}"#) }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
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

        let (status, body) = type(of: self).response
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private final class InvalidTokenStub: KiteLogoutStub, @unchecked Sendable {
    override class var response: (status: Int, body: String) {
        (403, #"{"status":"error","error_type":"TokenException","message":"Incorrect api_key or access_token."}"#)
    }
}

private final class UnconfirmedLogoutStub: KiteLogoutStub, @unchecked Sendable {
    override class var response: (status: Int, body: String) { (200, #"{"status":"success","data":false}"#) }
}

private final class ForbiddenLogoutStub: KiteLogoutStub, @unchecked Sendable {
    override class var response: (status: Int, body: String) {
        (403, #"{"status":"error","error_type":"UserException","message":"Could not revoke test-access."}"#)
    }
}

private final class TimedOutLogoutStub: KiteLogoutStub, @unchecked Sendable {
    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
    }
}

private final class UnexpectedLogoutRequest: KiteLogoutStub, @unchecked Sendable {
    override func startLoading() {
        Issue.record("Logout without a saved Access Token must not contact Kite.")
        client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
    }
}
