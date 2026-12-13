// Unaru.swift

import ArgumentParser

@main
struct Unaru: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "unaru",
        abstract: "Connect to Kite from the terminal.",
        subcommands: [
            Auth.self,
            Holdings.self,
            Funds.self,
            Positions.self,
            Orders.self
        ]
    )
}
