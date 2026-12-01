//
//  AuthStore.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import Foundation
import Security

struct ApplicationCredentials: Codable, Equatable {
    let apiKey: String
    let apiSecret: String
}

protocol AuthStore {
    func loadCredentials() throws -> ApplicationCredentials?
    func saveCredentials(_ credentials: ApplicationCredentials) throws
    func loadAccessToken() throws -> String?
    func saveAccessToken(_ accessToken: String) throws
    func clearAccessToken() throws
}

struct KeychainAuthStore: AuthStore {
    private static let service = "io.ankitgoyal.unaru.auth"
    private static let credentialsAccount = "application-credentials"
    private static let accessTokenAccount = "access-token"

    func loadCredentials() throws -> ApplicationCredentials? {
        guard let data = try load(account: Self.credentialsAccount) else { return nil }
        guard let credentials = try? JSONDecoder().decode(ApplicationCredentials.self, from: data) else {
            throw AuthFailure("Could not read the Kite Connect Application credentials in Keychain.")
        }
        return credentials
    }

    func saveCredentials(_ credentials: ApplicationCredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        try save(data, account: Self.credentialsAccount)
    }

    func loadAccessToken() throws -> String? {
        guard let data = try load(account: Self.accessTokenAccount) else { return nil }
        guard let token = String(data: data, encoding: .utf8), !token.isEmpty else {
            throw AuthFailure("Could not read the Kite Session in Keychain.")
        }
        return token
    }

    func saveAccessToken(_ accessToken: String) throws {
        try save(Data(accessToken.utf8), account: Self.accessTokenAccount)
    }

    func clearAccessToken() throws {
        let status = SecItemDelete(query(account: Self.accessTokenAccount) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AuthFailure("Could not clear the Kite Session from Keychain.")
        }
    }

    private func load(account: String) throws -> Data? {
        var attributes = query(account: account)
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = item as? Data else {
            throw AuthFailure("Could not read from Keychain.")
        }
        return data
    }

    private func save(_ data: Data, account: String) throws {
        let item = query(account: account)
        let value = [kSecValueData as String: data]
        let attributes = item.merging(value) { _, new in new }
        var status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(item as CFDictionary, value as CFDictionary)
        }
        guard status == errSecSuccess else {
            throw AuthFailure("Could not save to Keychain.")
        }
    }

    private func query(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
        ]
    }
}
