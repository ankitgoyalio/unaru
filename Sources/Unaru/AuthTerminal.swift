import Darwin
import Foundation

protocol AuthTerminal {
    func readCredentials() throws -> ApplicationCredentials
    func write(_ message: String)
}

struct InteractiveAuthTerminal: AuthTerminal {
    func readCredentials() throws -> ApplicationCredentials {
        guard isatty(STDIN_FILENO) == 1 else {
            throw AuthFailure("Open an interactive terminal to enter your Kite Connect Application credentials.")
        }

        let apiKey = try readCredential("Kite Connect API key: ", flags: RPP_ECHO_ON)
        let apiSecret = try readCredential("Kite Connect API secret: ", flags: RPP_ECHO_OFF)
        return ApplicationCredentials(apiKey: apiKey, apiSecret: apiSecret)
    }

    func write(_ message: String) {
        print(message)
    }

    private func readCredential(_ prompt: String, flags: Int32) throws -> String {
        var buffer = [CChar](repeating: 0, count: 1024)
        return try buffer.withUnsafeMutableBufferPointer { chars in
            defer { _ = memset_s(chars.baseAddress!, chars.count, 0, chars.count) }
            guard readpassphrase(prompt, chars.baseAddress!, chars.count, flags | RPP_REQUIRE_TTY) != nil,
                  let value = String(validatingCString: chars.baseAddress!),
                  !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  value.utf8.count < chars.count - 1
            else {
                throw AuthFailure("Could not read the Kite Connect Application credentials.")
            }
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
