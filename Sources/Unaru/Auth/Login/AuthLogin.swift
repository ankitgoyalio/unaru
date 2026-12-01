//
//  AuthLogin.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser
import Foundation

extension Auth {
    struct Login: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Sign in to Kite in your browser.")

        @Flag(help: "Print the Kite sign-in link so you can open it yourself.")
        var noBrowser = false

        func run() async throws {
            let lock = try AuthChangesLock.acquire()
            defer { lock.release() }
            try await run(
                store: AuthEnvironment.makeStore(),
                terminal: InteractiveAuthTerminal(),
                kite: AuthEnvironment.makeKiteClient(),
                openBrowser: AuthEnvironment.openBrowser
            )
        }

        func run(
            store: any AuthStore,
            terminal: any AuthTerminal,
            kite: KiteSessionClient,
            openBrowser: (URL) throws -> Bool,
            timeout: Duration = .seconds(300)
        ) async throws {
            do {
                try await signIn(store: store, terminal: terminal, kite: kite, openBrowser: openBrowser, timeout: timeout)
            } catch is CancellationError {
                throw AuthFailure("Kite sign-in was cancelled.")
            }
        }

        private func signIn(
            store: any AuthStore,
            terminal: any AuthTerminal,
            kite: KiteSessionClient,
            openBrowser: (URL) throws -> Bool,
            timeout: Duration
        ) async throws {
            try Task.checkCancellation()

            if case let .active(userID) = try await verifySavedSession(in: store, using: kite) {
                terminal.write("Signed in as \(userID).")
                return
            }

            try Task.checkCancellation()
            let listener = try KiteCallbackListener()
            defer { listener.close() }

            let credentials: ApplicationCredentials
            if let saved = try store.loadCredentials() {
                credentials = saved
            } else {
                credentials = try terminal.readCredentials()
                try store.saveCredentials(credentials)
            }

            let state = UUID().uuidString
            var loginURL = URLComponents()
            loginURL.scheme = "https"
            loginURL.host = "kite.zerodha.com"
            loginURL.path = "/connect/login"
            loginURL.queryItems = [
                URLQueryItem(name: "v", value: "3"),
                URLQueryItem(name: "api_key", value: credentials.apiKey),
                URLQueryItem(name: "redirect_params", value: "state=\(state)"),
            ]

            try Task.checkCancellation()
            guard let url = loginURL.url else {
                throw AuthFailure("Could not create the Kite sign-in link.")
            }
            if noBrowser {
                terminal.write("Open this link in your browser within five minutes. Press Control-C to cancel.")
                terminal.write(url.absoluteString)
            } else {
                guard try openBrowser(url) else {
                    throw AuthFailure("Could not open Kite in your default browser. Run unaru auth login --no-browser to open the link yourself.")
                }
                terminal.write("Complete sign-in in your browser. Press Control-C to cancel.")
            }
            let requestToken = try await listener.receiveRequestToken(state: state, timeout: timeout)

            try Task.checkCancellation()
            let session = try await kite.exchange(requestToken: requestToken, credentials: credentials)
            try Task.checkCancellation()
            try store.saveAccessToken(session.accessToken)
            terminal.write("Signed in as \(session.profile.userID).")
        }
    }
}
