import KiteConnect

enum SavedSessionStatus {
    case signedOut
    case active(userID: String)
    case rejected
}

extension KiteSessionClient {
    func verifySavedSession(in store: any AuthStore) async throws -> SavedSessionStatus {
        guard let accessToken = try store.loadAccessToken() else { return .signedOut }
        let verificationFailure = AuthFailure("Could not verify the Kite Session. Try again.")
        guard let credentials = try store.loadCredentials() else { throw verificationFailure }

        let client = KiteConnectClient(apiKey: credentials.apiKey, accessToken: accessToken, session: session)
        let profile: UserProfile
        do {
            profile = try await client.profile()
        } catch KiteError.service(let error) where error.isSessionExpired {
            try store.clearAccessToken()
            return .rejected
        } catch {
            try Task.checkCancellation()
            throw verificationFailure
        }

        guard !profile.userID.isEmpty else { throw verificationFailure }
        return .active(userID: profile.userID)
    }
}
