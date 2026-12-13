// AuthFailure.swift

import Foundation

struct AuthFailure: LocalizedError {
    let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }
}
