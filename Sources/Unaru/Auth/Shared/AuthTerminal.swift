//
//  AuthTerminal.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import Darwin
import Foundation

protocol AuthTerminal {
    func readCredentials() throws -> ApplicationCredentials
    func write(_ message: String)
}

struct InteractiveAuthTerminal: AuthTerminal {
    func readCredentials() throws -> ApplicationCredentials {
        try requireInteractiveInput()

        let apiKey = try readCredential("Kite Connect API key: ")
        let apiSecret = try readCredential("Kite Connect API secret: ")
        return ApplicationCredentials(apiKey: apiKey, apiSecret: apiSecret)
    }

    func requireInteractiveInput() throws {
        guard isatty(STDIN_FILENO) == 1 else {
            throw AuthFailure("Open an interactive terminal to enter your Kite Connect Application credentials.")
        }
    }

    func confirmCredentialReplacement() -> Bool {
        print("Replace the saved Kite Connect Application credentials? [y/N] ", terminator: "")
        fflush(nil)
        let answer = readLine()?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return answer == "y" || answer == "yes"
    }

    func write(_ message: String) {
        print(message)
        fflush(nil)
    }

    private func readCredential(_ prompt: String) throws -> String {
        var buffer = [CChar](repeating: 0, count: 1024)
        return try buffer.withUnsafeMutableBufferPointer { chars in
            defer { _ = memset_s(chars.baseAddress!, chars.count, 0, chars.count) }
            guard readpassphrase(prompt, chars.baseAddress!, chars.count, RPP_ECHO_OFF | RPP_REQUIRE_TTY) != nil,
                  let value = String(validatingCString: chars.baseAddress!),
                  !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  value.utf8.count < chars.count - 1
            else {
                throw AuthFailure("Could not read the Kite Connect Application credentials.")
            }
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
