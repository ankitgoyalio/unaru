//
//  SavedSessionRead.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/12/01.
//
//  Copyright (c) 2026 Ankit Goyal
//

func readSavedSession<Value>(
    _ read: (KiteSessionClient, KiteSession) async throws -> Value?
) async throws -> Value {
    let store = AuthEnvironment.makeStore()
    guard let accessToken = try store.loadAccessToken(),
          let credentials = try store.loadCredentials()
    else { throw AuthFailure("Signed out. Run unaru auth login to sign in.") }

    let session = KiteSession(apiKey: credentials.apiKey, accessToken: accessToken)
    let client = AuthEnvironment.makeKiteClient()
    guard let result = try await read(client, session) else {
        throw AuthFailure("Kite Session expired or is invalid. Run unaru auth login to sign in.")
    }
    return result
}
