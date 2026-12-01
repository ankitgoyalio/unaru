//
//  AuthTestFixtures.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

@testable import Unaru

final class MemoryAuthStore: AuthStore {
    private var credentials: ApplicationCredentials?
    private var accessToken: String?

    func loadCredentials() throws -> ApplicationCredentials? {
        credentials
    }

    func saveCredentials(_ credentials: ApplicationCredentials) throws {
        self.credentials = credentials
    }

    func loadAccessToken() throws -> String? {
        accessToken
    }

    func saveAccessToken(_ accessToken: String) throws {
        self.accessToken = accessToken
    }

    func clearAccessToken() throws {
        accessToken = nil
    }
}

final class TestTerminal: AuthTerminal {
    private let onWrite: (String) -> Void
    private(set) var output: [String] = []

    init(onWrite: @escaping (String) -> Void = { _ in }) {
        self.onWrite = onWrite
    }

    func readCredentials() throws -> ApplicationCredentials {
        ApplicationCredentials(apiKey: "test-key", apiSecret: "test-secret")
    }

    func write(_ message: String) {
        output.append(message)
        onWrite(message)
    }
}
