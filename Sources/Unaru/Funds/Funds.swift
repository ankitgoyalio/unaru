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
        let store = AuthEnvironment.makeStore()
        guard let accessToken = try store.loadAccessToken(),
              let credentials = try store.loadCredentials()
        else { throw AuthFailure("Signed out. Run unaru auth login to sign in.") }

        let client = AuthEnvironment.makeKiteClient()
        guard let margins = try await client.margins(
            accessToken: accessToken,
            apiKey: credentials.apiKey
        ) else {
            throw AuthFailure("Kite Session expired or is invalid. Run unaru auth login to sign in.")
        }

        var balances = [SegmentBalance(segment: .equity, margins: margins.equity)]
        if let commodity = margins.commodity {
            balances.append(SegmentBalance(segment: .commodity, margins: commodity))
        }
        if json {
            let data: Data
            do {
                data = try JSONEncoder().encode(balances)
            } catch {
                throw AuthFailure("Could not format funds as JSON.")
            }
            print(String(decoding: data, as: UTF8.self))
        } else {
            printTable(balances)
        }
    }

    private func printTable(_ balances: [SegmentBalance]) {
        let header = ["Segment", "Enabled", "Available Funds", "Used Margin"]
        let amountFormat = FloatingPointFormatStyle<Double>.number
            .locale(Locale(identifier: "en_US_POSIX"))
            .grouping(.never)
            .precision(.fractionLength(2...))
        let rows = [header] + balances.map { balance in
            [
                balance.segment, balance.enabled ? "Yes" : "No",
                balance.availableFunds.formatted(amountFormat), balance.usedMargin.formatted(amountFormat),
            ]
        }
        let widths = header.indices.map { column in
            rows.map { $0[column].count }.max() ?? 0
        }
        for row in rows {
            let cells = row.enumerated().map { column, value in
                let padding = String(repeating: " ", count: widths[column] - value.count)
                return column < 2 ? value + padding : padding + value
            }
            print(cells.joined(separator: "  "))
        }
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
