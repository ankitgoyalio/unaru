import ArgumentParser

extension Auth {
    struct Status: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Check whether your saved Kite Session is active.")

        func run() async throws {
            try await run(store: KeychainAuthStore(), terminal: InteractiveAuthTerminal(), kite: KiteSessionClient())
        }

        func run(store: any AuthStore, terminal: any AuthTerminal, kite: KiteSessionClient) async throws {
            let session = try await kite.verifySavedSession(in: store)
            switch session {
            case .active(let userID):
                terminal.write("Signed in as \(userID).")
            case .signedOut:
                throw AuthFailure("Signed out. Run unaru auth login to sign in.")
            case .rejected:
                throw AuthFailure("Kite Session expired or is invalid. Run unaru auth login to sign in.")
            }
        }
    }
}
