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
        let positions = try await readSavedSession { client, accessToken, apiKey in
            try await client.netPositions(accessToken: accessToken, apiKey: apiKey)
        }
        let summaries = positions.map(PositionSummary.init)
        if json {
            try ReadCommandOutput.printJSON(summaries, failureMessage: "Could not format Net Positions as JSON.")
        } else if summaries.isEmpty {
            print("No net positions found.")
        } else {
            printTable(summaries)
        }
    }

    private func printTable(_ positions: [PositionSummary]) {
        let header = ["Symbol", "Exchange", "Product", "Qty", "Avg Price", "Last Price", "P&L"]
        let priceFormat = ReadCommandOutput.numberFormat(minimumFractionDigits: 2)
        let rows = positions.map { position in
            [
                position.tradingSymbol, position.exchange, position.product, String(position.quantity),
                position.averagePrice.formatted(priceFormat), position.lastPrice.formatted(priceFormat),
                position.pnl.formatted(priceFormat),
            ]
        }
        ReadCommandOutput.printTable(header: header, rows: rows, textColumns: 3)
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
