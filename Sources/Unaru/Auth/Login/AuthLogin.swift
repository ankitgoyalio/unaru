//
//  AuthLogin.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser
import Darwin
import Dispatch
import Foundation

extension Auth {
    struct Login: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Sign in to Kite in your browser.")

        func run() async throws {
            let lock = try AuthChangesLock.acquire()
            defer { lock.release() }
            try await run(
                store: AuthEnvironment.makeStore(),
                terminal: InteractiveAuthTerminal(),
                kite: AuthEnvironment.makeKiteClient(),
                allowPaste: true
            )
        }

        func run(
            store: any AuthStore,
            terminal: any AuthTerminal,
            kite: KiteSessionClient,
            allowPaste: Bool = false,
            timeout: Duration = .seconds(300)
        ) async throws {
            do {
                try await signIn(store: store, terminal: terminal, kite: kite, allowPaste: allowPaste, timeout: timeout)
            } catch is CancellationError {
                throw AuthFailure("Kite sign-in was cancelled.")
            }
        }

        private func signIn(
            store: any AuthStore,
            terminal: any AuthTerminal,
            kite: KiteSessionClient,
            allowPaste: Bool,
            timeout: Duration
        ) async throws {
            try Task.checkCancellation()

            if case let .active(userID) = try await verifySavedSession(in: store, using: kite) {
                terminal.write("Signed in as \(userID).")
                return
            }

            try Task.checkCancellation()
            let canPaste = allowPaste && isatty(STDIN_FILENO) == 1
            var listener: KiteCallbackListener?
            do {
                listener = try KiteCallbackListener()
            } catch {
                guard canPaste else {
                    throw AuthFailure("\(Unaru.message(for: error)) Run unaru auth login in an interactive terminal to paste the callback URL.")
                }
                listener = nil
            }
            defer { listener?.close() }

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
            let requestToken = try await receiveCallback(
                for: url, state: state, listener: listener, canPaste: canPaste, terminal: terminal, timeout: timeout
            )
            listener?.close()
            listener = nil

            try Task.checkCancellation()
            let session = try await kite.exchange(requestToken: requestToken, credentials: credentials)
            try Task.checkCancellation()
            try store.saveAccessToken(session.accessToken)
            terminal.write("Signed in as \(session.profile.userID).")
        }

        private func receiveCallback(
            for url: URL,
            state: String,
            listener: KiteCallbackListener?,
            canPaste: Bool,
            terminal: any AuthTerminal,
            timeout: Duration
        ) async throws -> String {
            let (interrupts, continuation) = AsyncStream<Void>.makeStream()
            let signals = canPaste ? [SIGINT, SIGTERM, SIGQUIT] : []
            let handlers = signals.map { number in
                let source = DispatchSource.makeSignalSource(signal: number)
                let previous = signal(number, SIG_IGN)
                source.setEventHandler { continuation.yield(()) }
                source.activate()
                return (number, source, previous)
            }
            defer {
                continuation.finish()
                for (number, source, previous) in handlers {
                    source.cancel()
                    signal(number, previous)
                }
            }

            let input = canPaste ? try? KiteCallbackInput() : nil
            defer { input?.restoreTerminal() }
            guard listener != nil || input != nil else { throw Self.noCallbackPath }

            if listener == nil {
                terminal.write("Unaru can’t listen on port 8765. Open the link on another device and paste the callback URL here.")
            }
            terminal.write("Open this link in your browser within five minutes. Press Control-C to cancel.")
            terminal.write(url.absoluteString)

            let deadline = ContinuousClock.now + timeout
            return try await withThrowingTaskGroup(of: String?.self) { group in
                defer { group.cancelAll() }
                if let listener {
                    group.addTask { try await listener.receiveRequestToken(state: state, deadline: deadline) }
                }
                if let input {
                    group.addTask {
                        let token = try await input.receiveRequestToken(state: state)
                        if token == nil, listener != nil {
                            print("Terminal input closed. Waiting for the browser callback.")
                            fflush(nil)
                        }
                        return token
                    }
                }
                if !handlers.isEmpty {
                    group.addTask {
                        var iterator = interrupts.makeAsyncIterator()
                        _ = await iterator.next()
                        throw CancellationError()
                    }
                }
                group.addTask {
                    try await Task.sleep(until: deadline, clock: .continuous)
                    throw AuthFailure("Kite sign-in timed out. Run unaru auth login to try again.")
                }

                let pathCount = (listener == nil ? 0 : 1) + (input == nil ? 0 : 1)
                for _ in 0 ..< pathCount {
                    if let result = try await group.next(), let token = result {
                        return token
                    }
                }
                if ContinuousClock.now >= deadline {
                    throw AuthFailure("Kite sign-in timed out. Run unaru auth login to try again.")
                }
                throw Self.noCallbackPath
            }
        }

        private static var noCallbackPath: AuthFailure {
            AuthFailure("Unaru can’t receive the Kite callback. Retry from an interactive terminal or free port 8765.")
        }
    }
}
