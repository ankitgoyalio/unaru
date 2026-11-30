import ArgumentParser

extension Auth {
    struct Logout: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Revoke your saved Kite Session.")

        func run() async throws {
            try await run(store: KeychainAuthStore(), terminal: InteractiveAuthTerminal(), kite: KiteSessionClient())
        }

        func run(store: any AuthStore, terminal: any AuthTerminal, kite: KiteSessionClient) async throws {
            guard let accessToken = try store.loadAccessToken() else {
                terminal.write("No Kite Session is saved.")
                return
            }
            guard let credentials = try store.loadCredentials() else {
                throw AuthFailure("Could not find the Kite Connect Application credentials for the saved session.")
            }

            try await kite.revoke(accessToken: accessToken, apiKey: credentials.apiKey)
            try store.clearAccessToken()
            terminal.write("Signed out of Kite.")
        }
    }
}
