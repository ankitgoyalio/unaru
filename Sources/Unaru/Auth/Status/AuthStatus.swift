//
//  AuthStatus.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser

extension Auth {
    struct Status: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Check whether your saved Kite Session is active.")

        func run() async throws {
            let lock = try AuthChangesLock.acquire()
            defer { lock.release() }
            try await run(
                store: AuthEnvironment.makeStore(),
                terminal: InteractiveAuthTerminal(),
                kite: AuthEnvironment.makeKiteClient()
            )
        }

        func run(store: any AuthStore, terminal: any AuthTerminal, kite: KiteSessionClient) async throws {
            let session = try await verifySavedSession(in: store, using: kite)
            switch session {
            case let .active(userID):
                terminal.write("Signed in as \(userID).")
            case .signedOut:
                throw AuthFailure("Signed out. Run unaru auth login to sign in.")
            case .rejected:
                throw AuthFailure("Kite Session expired or is invalid. Run unaru auth login to sign in.")
            }
        }
    }
}
