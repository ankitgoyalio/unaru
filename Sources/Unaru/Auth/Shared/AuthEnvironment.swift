//
//  AuthEnvironment.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import Darwin
import Foundation

enum AuthEnvironment {
    static func makeStore() -> any AuthStore {
        let directory = FileManager.default
            .homeDirectoryForCurrentUser
            .appendingPathComponent(".unaru", isDirectory: true)
        return FileAuthStore(directory: directory)
    }

    static func makeKiteClient() -> KiteSessionClient {
        KiteSessionClient()
    }

    static func lockDirectory() -> URL? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let count = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        guard count > 0, count <= buffer.count,
              let directory = buffer.withUnsafeBufferPointer({ String(validatingCString: $0.baseAddress!) })
        else { return nil }
        return URL(fileURLWithPath: directory, isDirectory: true)
    }
}
