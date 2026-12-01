//
//  AuthStore.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import Darwin
import Foundation

struct ApplicationCredentials: Equatable {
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

struct FileAuthStore: AuthStore {
    private static let credentialsFile = ".env"
    private static let accessTokenFile = "access-token"
    private static let apiKey = "KITE_API_KEY"
    private static let apiSecret = "KITE_API_SECRET"
    private static let maxFileBytes = 16 * 1024

    let directory: URL

    func loadCredentials() throws -> ApplicationCredentials? {
        guard let data = try load(Self.credentialsFile) else { return nil }
        let invalid = AuthFailure("Invalid Unaru .env. Set KITE_API_KEY and KITE_API_SECRET once each, or move the file aside and run unaru auth setup.")
        guard let contents = String(data: data, encoding: .utf8) else { throw invalid }

        var values: [String: String] = [:]
        for line in contents.split(whereSeparator: \.isNewline) {
            let entry = line.trimmingCharacters(in: .whitespaces)
            if entry.isEmpty || entry.hasPrefix("#") {
                continue
            }

            let pair = entry.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else { throw invalid }
            let key = pair[0].trimmingCharacters(in: .whitespaces)
            let value = pair[1].trimmingCharacters(in: .whitespaces)
            guard key == Self.apiKey || key == Self.apiSecret,
                  Self.isValid(value), values.updateValue(value, forKey: key) == nil
            else { throw invalid }
        }

        guard let apiKey = values[Self.apiKey], let apiSecret = values[Self.apiSecret] else { throw invalid }
        return ApplicationCredentials(apiKey: apiKey, apiSecret: apiSecret)
    }

    func saveCredentials(_ credentials: ApplicationCredentials) throws {
        guard Self.isValid(credentials.apiKey), Self.isValid(credentials.apiSecret) else {
            throw AuthFailure("Kite Connect Application credentials must each be a non-empty single line.")
        }
        let contents = "\(Self.apiKey)=\(credentials.apiKey)\n\(Self.apiSecret)=\(credentials.apiSecret)\n"
        try save(Data(contents.utf8), as: Self.credentialsFile)
    }

    func loadAccessToken() throws -> String? {
        guard let data = try load(Self.accessTokenFile) else { return nil }
        guard let token = String(data: data, encoding: .utf8), Self.isValid(token) else {
            throw AuthFailure("Invalid Unaru access-token file. Move the file aside and run unaru auth login.")
        }
        return token
    }

    func saveAccessToken(_ accessToken: String) throws {
        guard Self.isValid(accessToken) else { throw AuthFailure("Kite returned an invalid Access Token.") }
        try save(Data(accessToken.utf8), as: Self.accessTokenFile)
    }

    func clearAccessToken() throws {
        try withDirectory(missing: ()) { descriptor in
            guard unlinkat(descriptor, Self.accessTokenFile, 0) == 0 || errno == ENOENT else {
                throw AuthFailure("Could not clear the saved Kite Session.")
            }
        }
    }

    private static func isValid(_ value: String) -> Bool {
        !value.isEmpty && value == value.trimmingCharacters(in: .whitespacesAndNewlines)
            && value.rangeOfCharacter(from: CharacterSet.controlCharacters.union(.newlines)) == nil
    }

    private func load(_ name: String) throws -> Data? {
        try withDirectory(missing: nil) { directory in
            let descriptor = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            if descriptor == -1, errno == ENOENT {
                return nil
            }
            let failure = AuthFailure("Could not read Unaru’s \(name). Use a regular file owned by you with permissions 600 and no extended ACL.")
            guard descriptor >= 0 else { throw failure }
            let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            defer { try? file.close() }

            var metadata = stat()
            guard Self.isPrivate(descriptor, kind: S_IFREG, metadata: &metadata),
                  metadata.st_size <= Self.maxFileBytes
            else { throw failure }
            do {
                let data = try file.read(upToCount: Self.maxFileBytes + 1) ?? Data()
                guard data.count <= Self.maxFileBytes else { throw failure }
                return data
            } catch {
                throw failure
            }
        }
    }

    private func save(_ data: Data, as name: String) throws {
        let failure = AuthFailure("Could not save Unaru’s \(name).")
        guard data.count <= Self.maxFileBytes else { throw failure }
        try withDirectory(create: true, missing: ()) { directory in
            let temporaryName = ".unaru-\(UUID().uuidString)"
            let descriptor = openat(directory, temporaryName, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
            guard descriptor >= 0 else { throw failure }
            let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            defer {
                try? file.close()
                unlinkat(directory, temporaryName, 0)
            }
            var metadata = stat()
            guard fchmod(descriptor, 0o600) == 0,
                  Self.isPrivate(descriptor, kind: S_IFREG, metadata: &metadata)
            else { throw failure }
            do {
                try file.write(contentsOf: data)
                try file.synchronize()
            } catch {
                throw failure
            }
            guard renameat(directory, temporaryName, directory, name) == 0 else { throw failure }
        }
    }

    private func withDirectory<Value>(
        create: Bool = false,
        missing: Value,
        _ operation: (Int32) throws -> Value
    ) throws -> Value {
        let failure = AuthFailure("Could not access ~/.unaru. Use a directory owned by you with permissions 700 and no extended ACL.")
        let path = directory.path
        if create, mkdir(path, 0o700) != 0, errno != EEXIST {
            throw failure
        }
        let descriptor = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if !create, descriptor == -1, errno == ENOENT {
            return missing
        }
        guard descriptor >= 0 else { throw failure }
        defer { close(descriptor) }

        var metadata = stat()
        guard Self.isPrivate(descriptor, kind: S_IFDIR, metadata: &metadata) else { throw failure }
        return try operation(descriptor)
    }

    private static func isPrivate(_ descriptor: Int32, kind: mode_t, metadata: inout stat) -> Bool {
        guard fstat(descriptor, &metadata) == 0, metadata.st_uid == geteuid(),
              metadata.st_mode & S_IFMT == kind, metadata.st_mode & 0o077 == 0
        else { return false }
        if let acl = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED) {
            // An ACL can grant access beyond the POSIX mode bits.
            acl_free(UnsafeMutableRawPointer(acl))
            return false
        }
        return errno == ENOENT
    }
}
