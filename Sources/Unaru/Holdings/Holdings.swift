//
//  Holdings.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/12/01.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser
import Foundation
import KiteConnect

struct Holdings: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show your Equity Holdings.")

    @Flag(help: "Output Equity Holdings as JSON.")
    var json = false

    @Flag(help: "Include additional Equity Holding details.")
    var details = false

    func run() async throws {
        let holdings = try await readSavedSession { client, accessToken, apiKey in
            try await client.holdings(accessToken: accessToken, apiKey: apiKey)
        }
        if json {
            let failureMessage = "Could not format Equity Holdings as JSON."
            if details {
                try ReadCommandOutput.printJSON(holdings.map(HoldingDetails.init), failureMessage: failureMessage)
            } else {
                try ReadCommandOutput.printJSON(holdings.map(HoldingSummary.init), failureMessage: failureMessage)
            }
        } else if holdings.isEmpty {
            print("No equity holdings found.")
        } else if details {
            for (index, holding) in holdings.enumerated() {
                if index > 0 {
                    print()
                }
                printTable([HoldingSummary(holding)])
                printDetails(holding)
            }
        } else {
            printTable(holdings.map(HoldingSummary.init))
        }
    }

    private var priceFormat: FloatingPointFormatStyle<Double> {
        ReadCommandOutput.numberFormat(minimumFractionDigits: 2)
    }

    private func printTable(_ holdings: [HoldingSummary]) {
        let header = ["Symbol", "Exchange", "Qty", "T1 Qty", "Avg Buy Price", "Last Price", "P&L"]
        let priceFormat = priceFormat
        let rows = holdings.map { holding in
            [
                holding.tradingSymbol, holding.exchange, String(holding.quantity), String(holding.t1Quantity),
                holding.averagePrice.formatted(priceFormat), holding.lastPrice.formatted(priceFormat),
                holding.pnl.formatted(priceFormat),
            ]
        }
        ReadCommandOutput.printTable(header: header, rows: rows, textColumns: 2)
    }

    private func printDetails(_ holding: Holding) {
        let unavailable = "Unavailable"
        let priceFormat = priceFormat
        let dayChange = holding.dayChange.map { $0.formatted(priceFormat) }
        let dayChangePercentage = holding.dayChangePercentage.map { $0.formatted(priceFormat) + "%" }
        print("""
          ISIN: \(holding.isin)
          Day change: \(dayChange ?? unavailable)
          Day change percentage: \(dayChangePercentage ?? unavailable)
          Collateral quantity: \(holding.collateralQuantity)
          Collateral type: \(holding.collateralType ?? unavailable)
          Authorised quantity: \(holding.authorisedQuantity)
          Authorised date: \(holding.authorisedDate ?? unavailable)
        """)
        if let authorisation = holding.authorisation {
            for (transferType, quantities) in authorisation.sorted(by: { $0.key < $1.key }) {
                for (timestamp, quantity) in quantities.sorted(by: { $0.key < $1.key }) {
                    print("    \(transferType) (\(timestamp)): \(quantity)")
                }
            }
        }
        if let mtf = holding.mtf {
            print("""
              MTF quantity: \(mtf.quantity)
              MTF used quantity: \(mtf.usedQuantity)
              MTF average price: \(mtf.averagePrice.formatted(priceFormat))
              MTF value: \(mtf.value.formatted(priceFormat))
              MTF initial margin: \(mtf.initialMargin.formatted(priceFormat))
            """)
        }
    }
}

/// The seven fields shared by the default table and the documented JSON summary.
struct HoldingSummary: Encodable {
    let tradingSymbol: String
    let exchange: String
    let quantity: Int64
    let t1Quantity: Int64
    let averagePrice: Double
    let lastPrice: Double
    let pnl: Double

    init(_ holding: Holding) {
        tradingSymbol = holding.tradingSymbol
        exchange = holding.exchange
        quantity = holding.quantity
        t1Quantity = holding.t1Quantity
        averagePrice = holding.averagePrice
        lastPrice = holding.lastPrice
        pnl = holding.pnl
    }
}
