//
//  AuthChangesLock.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import Darwin
import Foundation

/// Hold across each Auth command, including Kite requests and browser sign-in.
/// A delayed response for an older session must never clear a newer token.
struct AuthChangesLock {
    private let descriptor: Int32

    static func acquire() throws -> Self {
        let failure = AuthFailure("Could not lock the saved Unaru auth state.")
        guard let directory = AuthEnvironment.lockDirectory() else { throw failure }
        let path = directory.appendingPathComponent("io.ankitgoyal.unaru.auth.lock").path
        let descriptor = open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw failure }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let busy = errno == EWOULDBLOCK
            close(descriptor)
            if busy {
                throw AuthFailure("Another Unaru auth command is running. Finish it and try again.")
            }
            throw failure
        }
        return Self(descriptor: descriptor)
    }

    func release() {
        close(descriptor)
    }
}
