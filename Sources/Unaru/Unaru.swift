//
//  Unaru.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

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
            Orders.self,
        ]
    )
}
