//
//  Funds.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/12/01.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser
import Foundation
import KiteConnect

struct Funds: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Show your Available Funds and Used Margin by segment."
    )

    @Flag(help: "Output Available Funds and Used Margin as JSON.")
    var json = false

    func run() async throws {
        let margins = try await readSavedSession { client, accessToken, apiKey in
            try await client.margins(accessToken: accessToken, apiKey: apiKey)
        }

        var balances = [SegmentBalance(segment: .equity, margins: margins.equity)]
        if let commodity = margins.commodity {
            balances.append(SegmentBalance(segment: .commodity, margins: commodity))
        }
        if json {
            try ReadCommandOutput.printJSON(balances, failureMessage: "Could not format funds as JSON.")
        } else {
            printTable(balances)
        }
    }

    private func printTable(_ balances: [SegmentBalance]) {
        let header = ["Segment", "Enabled", "Available Funds", "Used Margin"]
        let amountFormat = ReadCommandOutput.numberFormat(minimumFractionDigits: 2)
        let rows = balances.map { balance in
            [
                balance.segment, balance.enabled ? "Yes" : "No",
                balance.availableFunds.formatted(amountFormat), balance.usedMargin.formatted(amountFormat),
            ]
        }
        ReadCommandOutput.printTable(header: header, rows: rows, textColumns: 2)
    }
}

private struct SegmentBalance: Encodable {
    let segment: String
    let enabled: Bool
    let availableFunds: Double
    let usedMargin: Double

    init(segment: MarginSegment, margins: SegmentMargins) {
        self.segment = segment.rawValue
        enabled = margins.enabled
        availableFunds = margins.net
        usedMargin = margins.utilised.debits
    }
}
