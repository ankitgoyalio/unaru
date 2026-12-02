//
//  AuthLogout.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser

extension Auth {
    struct Logout: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Revoke your saved Kite Session.")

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
            guard let accessToken = try store.loadAccessToken() else {
                terminal.write("No Kite Session is saved.")
                return
            }
            guard let credentials = try store.loadCredentials() else {
                throw AuthFailure("Could not find the Kite Connect Application credentials for the saved session.")
            }

            let session = KiteSession(apiKey: credentials.apiKey, accessToken: accessToken)
            try await kite.revoke(using: session)
            try store.clearAccessToken()
            terminal.write("Signed out of Kite.")
        }
    }
}
