//
//  AuthSetup.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser
import Darwin
import Foundation

extension Auth {
    struct Setup: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Set up your Kite Connect Application and save its credentials."
        )

        func run() throws {
            let terminal = InteractiveAuthTerminal()
            try terminal.requireInteractiveInput()
            let lock = try AuthChangesLock.acquire()
            defer { lock.release() }
            try run(
                store: AuthEnvironment.makeStore(),
                terminal: terminal,
                confirmReplacement: terminal.confirmCredentialReplacement,
                guide: { try Self.runWizard() }
            )
        }

        func run(
            store: any AuthStore,
            terminal: any AuthTerminal,
            confirmReplacement: () -> Bool,
            guide: () throws -> Void
        ) throws {
            guard try store.loadAccessToken() == nil else {
                throw AuthFailure("A Kite Session is saved. Run unaru auth logout before setting up your Kite Connect Application.")
            }
            if try store.loadCredentials() != nil, !confirmReplacement() {
                terminal.write("Kept the saved Kite Connect Application credentials.")
                return
            }

            try guide()
            let credentials = try terminal.readCredentials()
            try store.saveCredentials(credentials)
            terminal.write("Kite Connect Application credentials saved in ~/.unaru/.env. Run unaru auth login to sign in.")
        }

        static func runWizard(using launch: ([String]) throws -> Bool = launchWizard) throws {
            guard let script = Bundle.module.url(forResource: "kite-setup", withExtension: "sh") else {
                throw AuthFailure("Could not find the Kite Connect setup wizard.")
            }
            guard try launch(["/bin/bash", "-p", script.path, KiteCallbackListener.redirectURL]) else {
                throw AuthFailure("The Kite Connect setup wizard did not complete. Run unaru auth setup to try again.")
            }
        }

        private static func launchWizard(_ arguments: [String]) -> Bool {
            var argv = arguments.map { strdup($0) }
            defer { argv.forEach { free($0) } }
            guard argv.allSatisfy({ $0 != nil }) else { return false }
            argv.append(nil)

            // Inherit the foreground process group so Bash can read the terminal.
            var pid: pid_t = 0
            guard posix_spawn(&pid, arguments[0], nil, nil, &argv, environ) == 0 else { return false }

            var status: Int32 = 0
            var result: pid_t
            repeat {
                result = waitpid(pid, &status, 0)
            } while result == -1 && errno == EINTR
            return result == pid && status == 0
        }
    }
}
