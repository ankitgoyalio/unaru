//
//  Positions.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/12/01.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser
import Foundation
import KiteConnect

struct Positions: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show your Net Positions.")

    @Flag(help: "Output Net Positions as JSON.")
    var json = false

    func run() async throws {
        let store = AuthEnvironment.makeStore()
        guard let accessToken = try store.loadAccessToken(),
              let credentials = try store.loadCredentials()
        else { throw AuthFailure("Signed out. Run unaru auth login to sign in.") }

        let client = AuthEnvironment.makeKiteClient()
        guard let positions = try await client.netPositions(
            accessToken: accessToken,
            apiKey: credentials.apiKey
        ) else {
            throw AuthFailure("Kite Session expired or is invalid. Run unaru auth login to sign in.")
        }
        let summaries = positions.map(PositionSummary.init)
        if json {
            let data: Data
            do {
                data = try JSONEncoder().encode(summaries)
            } catch {
                throw AuthFailure("Could not format Net Positions as JSON.")
            }
            print(String(decoding: data, as: UTF8.self))
        } else if summaries.isEmpty {
            print("No net positions found.")
        } else {
            printTable(summaries)
        }
    }

    private func printTable(_ positions: [PositionSummary]) {
        let header = ["Symbol", "Exchange", "Product", "Qty", "Avg Price", "Last Price", "P&L"]
        let priceFormat = FloatingPointFormatStyle<Double>.number
            .locale(Locale(identifier: "en_US_POSIX"))
            .grouping(.never)
            .precision(.fractionLength(2...))
        let rows = [header] + positions.map { position in
            [
                position.tradingSymbol, position.exchange, position.product, String(position.quantity),
                position.averagePrice.formatted(priceFormat), position.lastPrice.formatted(priceFormat),
                position.pnl.formatted(priceFormat),
            ]
        }
        let widths = header.indices.map { column in
            rows.map { $0[column].count }.max() ?? 0
        }
        for row in rows {
            let cells = row.enumerated().map { column, value in
                let padding = String(repeating: " ", count: widths[column] - value.count)
                return column < 3 ? value + padding : padding + value
            }
            print(cells.joined(separator: "  "))
        }
    }
}

private struct PositionSummary: Encodable {
    let tradingSymbol: String
    let exchange: String
    let product: String
    let quantity: Int64
    let averagePrice: Double
    let lastPrice: Double
    let pnl: Double

    init(_ position: Position) {
        tradingSymbol = position.tradingSymbol
        exchange = position.exchange
        product = position.product
        quantity = position.quantity
        averagePrice = position.averagePrice
        lastPrice = position.lastPrice
        pnl = position.pnl
    }
}
