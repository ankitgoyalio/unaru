//
//  SavedSessionVerification.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

enum SavedSessionStatus {
    case signedOut
    case active(userID: String)
    case rejected
}

func verifySavedSession(in store: any AuthStore, using kite: KiteSessionClient) async throws -> SavedSessionStatus {
    guard let accessToken = try store.loadAccessToken() else { return .signedOut }
    guard let credentials = try store.loadCredentials() else {
        throw AuthFailure("Could not verify the Kite Session. Try again.")
    }

    let session = KiteSession(apiKey: credentials.apiKey, accessToken: accessToken)
    if let userID = try await kite.verifiedUserID(using: session) {
        return .active(userID: userID)
    }
    try store.clearAccessToken()
    return .rejected
}
