// Auth.swift

import ArgumentParser

struct Auth: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Manage your Kite Connect Application and Kite Session.",
        subcommands: [Setup.self, Login.self, Status.self, Logout.self]
    )
}
