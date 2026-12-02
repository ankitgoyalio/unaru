//
//  KiteSessionClient.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import Foundation
import KiteConnect

struct KiteSession {
    let apiKey: String
    let accessToken: String
}

struct KiteSessionClient {
    private let session: URLSession

    init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
    }

    private func authenticatedClient(for kiteSession: KiteSession) -> KiteConnectClient {
        KiteConnectClient(apiKey: kiteSession.apiKey, accessToken: kiteSession.accessToken, session: session)
    }

    private func read<Value>(
        using kiteSession: KiteSession,
        failure: AuthFailure,
        _ request: (KiteConnectClient) async throws -> Value
    ) async throws -> Value? {
        let client = authenticatedClient(for: kiteSession)
        do {
            return try await request(client)
        } catch let KiteError.service(error) where error.isSessionExpired {
            return nil
        } catch {
            try Task.checkCancellation()
            throw failure
        }
    }

    func holdings(using kiteSession: KiteSession) async throws -> [Holding]? {
        try await read(
            using: kiteSession,
            failure: AuthFailure("Could not load Equity Holdings from Kite. Try again.")
        ) { client in
            try await client.holdings()
        }
    }

    func verifiedUserID(using kiteSession: KiteSession) async throws -> String? {
        let verificationFailure = AuthFailure("Could not verify the Kite Session. Try again.")
        let profile = try await read(using: kiteSession, failure: verificationFailure) { client in
            try await client.profile()
        }
        guard let profile else { return nil }

        guard !profile.userID.isEmpty else { throw verificationFailure }
        return profile.userID
    }

    func margins(using kiteSession: KiteSession) async throws -> AccountMargins? {
        try await read(
            using: kiteSession,
            failure: AuthFailure("Could not load funds from Kite. Try again.")
        ) { client in
            try await client.margins()
        }
    }

    func revoke(using kiteSession: KiteSession) async throws {
        let client = authenticatedClient(for: kiteSession)
        let unconfirmed = AuthFailure("Kite could not confirm logout. Run unaru auth logout to retry.")
        let revoked: Bool
        do {
            revoked = try await client.invalidateAccessToken()
        } catch let KiteError.service(error) where error.isSessionExpired {
            return
        } catch {
            throw unconfirmed
        }
        guard revoked else { throw unconfirmed }
    }

    func netPositions(using kiteSession: KiteSession) async throws -> [Position]? {
        try await read(
            using: kiteSession,
            failure: AuthFailure("Could not load Net Positions from Kite. Try again.")
        ) { client in
            try await client.positions().net
        }
    }

    func orders(using kiteSession: KiteSession) async throws -> [Order]? {
        try await read(
            using: kiteSession,
            failure: AuthFailure("Could not load Orders from Kite. Try again.")
        ) { client in
            try await client.orders()
        }
    }

    func exchange(requestToken: String, credentials: ApplicationCredentials) async throws -> UserSession {
        let result: UserSession
        do {
            result = try await KiteConnectClient.exchangeRequestToken(
                requestToken,
                apiKey: credentials.apiKey,
                apiSecret: credentials.apiSecret,
                session: session
            )
        } catch {
            try Task.checkCancellation()
            throw AuthFailure("Could not exchange the request token with Kite. Run unaru auth login to try again.")
        }
        guard !result.accessToken.isEmpty, !result.profile.userID.isEmpty else {
            throw AuthFailure("Kite returned incomplete session details. Run unaru auth login to try again.")
        }
        return result
    }
}
