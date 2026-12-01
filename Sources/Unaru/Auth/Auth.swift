//
//  Auth.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser

struct Auth: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Manage your Kite Connect Application and Kite Session.",
        subcommands: [Setup.self, Login.self, Status.self, Logout.self]
    )
}
