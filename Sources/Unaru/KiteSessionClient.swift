import Foundation
import KiteConnect

struct KiteSessionClient {
    let session: URLSession

    init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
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
