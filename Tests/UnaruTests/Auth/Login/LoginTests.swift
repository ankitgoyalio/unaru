//
//  LoginTests.swift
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

@Suite(.serialized)
struct LoginTests {
    @Test func loginExchangesMatchingCallbackAndSavesSession() async throws {
        let store = MemoryAuthStore()
        let terminal = TestTerminal()
        let command = try #require(try Unaru.parseAsRoot(["auth", "login"]) as? Auth.Login)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [KiteExchangeStub.self]

        try await command.run(
            store: store,
            terminal: terminal,
            kite: KiteSessionClient(session: URLSession(configuration: configuration)),
            openBrowser: { url in
                try completeSignIn(using: url)
                return true
            },
            timeout: .seconds(2)
        )

        #expect(try store.loadCredentials() == ApplicationCredentials(apiKey: "test-key", apiSecret: "test-secret"))
        #expect(try store.loadAccessToken() == "test-access")
        #expect(terminal.output == ["Complete sign-in in your browser. Press Control-C to cancel.", "Signed in as AB1234."])
    }

    @Test func noBrowserLoginPrintsLinkAndSavesKiteSession() async throws {
        let command = try #require(try Unaru.parseAsRoot(["auth", "login", "--no-browser"]) as? Auth.Login)
        let store = MemoryAuthStore()
        let terminal = TestTerminal { line in
            guard let url = URL(string: line), url.scheme == "https" else { return }
            do {
                try completeSignIn(using: url)
            } catch {
                Issue.record(error)
            }
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [KiteExchangeStub.self]

        try await command.run(
            store: store,
            terminal: terminal,
            kite: KiteSessionClient(session: URLSession(configuration: configuration)),
            openBrowser: { _ in
                Issue.record("Manual sign-in must skip the browser launcher.")
                return false
            },
            timeout: .seconds(2)
        )

        #expect(terminal.output.count == 3)
        #expect(terminal.output.last == "Signed in as AB1234.")
        #expect(!terminal.output.contains { $0.contains("test-secret") || $0.contains("test-access") })
        #expect(try store.loadAccessToken() == "test-access")
    }

    @Test func occupiedPortStopsLoginBeforeOpeningBrowser() async throws {
        let listener = try KiteCallbackListener()
        defer { listener.close() }
        let command = try #require(try Unaru.parseAsRoot(["auth", "login"]) as? Auth.Login)
        let store = MemoryAuthStore()
        let terminal = TestTerminal()

        await expectLoginError("Port 8765 is already in use.") {
            try await command.run(
                store: store,
                terminal: terminal,
                kite: rejectKiteRequests(),
                openBrowser: { _ in
                    Issue.record("A busy port must prevent browser navigation.")
                    return false
                }
            )
        }

        #expect(try store.loadAccessToken() == nil)
    }

    @Test func mismatchedCallbackLeavesCurrentAttemptWaitingForKite() async throws {
        let command = try #require(try Unaru.parseAsRoot(["auth", "login"]) as? Auth.Login)
        let store = MemoryAuthStore()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [KiteExchangeStub.self]

        try await command.run(
            store: store,
            terminal: TestTerminal(),
            kite: KiteSessionClient(session: URLSession(configuration: configuration)),
            openBrowser: { url in
                let state = try loginState(in: url)
                Task {
                    do {
                        let rejected = try await sendCallback("state=old-attempt&request_token=wrong-request")
                        #expect(rejected == 400)
                        let accepted = try await sendCallback("state=\(state)&request_token=test-request")
                        #expect(accepted == 200)
                    } catch {
                        Issue.record(error)
                    }
                }
                return true
            },
            timeout: .seconds(2)
        )

        #expect(try store.loadAccessToken() == "test-access")
    }

    @Test func callbackTimeoutReleasesPortForNextLogin() async throws {
        let command = try #require(try Unaru.parseAsRoot(["auth", "login"]) as? Auth.Login)
        let store = MemoryAuthStore()

        await expectLoginError("Kite sign-in timed out.") {
            try await command.run(
                store: store,
                terminal: TestTerminal(),
                kite: rejectKiteRequests(),
                openBrowser: { _ in true },
                timeout: .milliseconds(100)
            )
        }

        #expect(try store.loadAccessToken() == nil)
        let listener = try KiteCallbackListener()
        listener.close()
    }

    @Test func cancelledLoginReleasesPortAndKeepsSavedCredentials() async throws {
        let (opening, notification) = AsyncStream<Void>.makeStream()

        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                do {
                    let command = try #require(try Unaru.parseAsRoot(["auth", "login"]) as? Auth.Login)
                    let store = MemoryAuthStore()
                    await expectLoginError("Kite sign-in was cancelled.") {
                        try await command.run(
                            store: store,
                            terminal: TestTerminal(),
                            kite: rejectKiteRequests(),
                            openBrowser: { _ in
                                notification.yield(())
                                return true
                            },
                            timeout: .seconds(2)
                        )
                    }

                    #expect(try store.loadCredentials() != nil)
                    #expect(try store.loadAccessToken() == nil)
                } catch {
                    Issue.record(error)
                }
                notification.finish()
            }

            var browser = opening.makeAsyncIterator()
            let didOpen: Void? = await browser.next()
            #expect(didOpen != nil)
            group.cancelAll()
        }

        let listener = try KiteCallbackListener()
        listener.close()
    }
}

private func completeSignIn(using url: URL) throws {
    let state = try loginState(in: url)
    Task {
        do {
            let status = try await sendCallback("state=\(state)&request_token=test-request&status=success")
            #expect(status == 200)
        } catch {
            Issue.record(error)
        }
    }
}

private func loginState(in url: URL) throws -> String {
    let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    #expect(url.host == "kite.zerodha.com")
    #expect(query.first { $0.name == "api_key" }?.value == "test-key")
    let params = try #require(query.first { $0.name == "redirect_params" }?.value)
    let state = try #require(URLComponents(string: "?\(params)")?.queryItems?.first { $0.name == "state" }?.value)
    #expect(!state.isEmpty)
    return state
}

private func sendCallback(_ query: String) async throws -> Int {
    let url = try #require(URL(string: "http://127.0.0.1:8765/kite/callback?\(query)"))
    let (_, response) = try await URLSession.shared.data(from: url)
    return try #require((response as? HTTPURLResponse)?.statusCode)
}

private final class KiteExchangeStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func stopLoading() {}

    override func startLoading() {
        #expect(request.url?.absoluteString == "https://api.kite.trade/session/token")
        #expect(request.httpMethod == "POST")
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("""
        {"status":"success","data":{
            "user_id":"AB1234","user_name":"Test User","user_shortname":"Test","email":"test@example.com",
            "user_type":"individual","broker":"ZERODHA","exchanges":[],"products":[],"order_types":[],
            "api_key":"test-key","access_token":"test-access","public_token":"test-public",
            "login_time":"2026-11-30 09:00:00","meta":{"demat_consent":""}
        }}
        """.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private func expectLoginError(
    _ message: String,
    operation: () async throws -> Void
) async {
    do {
        try await operation()
        Issue.record("Expected a failed sign-in.")
    } catch {
        #expect(Unaru.message(for: error).contains(message))
        #expect(Unaru.exitCode(for: error) != .success)
    }
}

private func rejectKiteRequests() -> KiteSessionClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [UnexpectedKiteRequest.self]
    return KiteSessionClient(session: URLSession(configuration: configuration))
}

private final class UnexpectedKiteRequest: URLProtocol, @unchecked Sendable {
    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func stopLoading() {}

    override func startLoading() {
        Issue.record("This login must not contact Kite.")
        client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
    }
}
