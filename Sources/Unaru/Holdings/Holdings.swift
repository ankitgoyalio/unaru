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
        let store = AuthEnvironment.makeStore()
        guard let accessToken = try store.loadAccessToken(),
              let credentials = try store.loadCredentials()
        else { throw AuthFailure("Signed out. Run unaru auth login to sign in.") }

        let client = AuthEnvironment.makeKiteClient().authenticatedClient(
            accessToken: accessToken,
            apiKey: credentials.apiKey
        )
        let rejectedSession = AuthFailure("Kite Session expired or is invalid. Run unaru auth login to sign in.")
        let holdings: [Holding]
        do {
            holdings = try await client.holdings()
        } catch let KiteError.service(error) where error.isSessionExpired {
            throw rejectedSession
        } catch KiteError.http(statusCode: 403) {
            throw rejectedSession
        } catch {
            try Task.checkCancellation()
            throw AuthFailure("Could not load Equity Holdings from Kite. Try again.")
        }
        if json {
            let data: Data
            let encoder = JSONEncoder()
            do {
                data = try details
                    ? encoder.encode(holdings.map(HoldingDetails.init))
                    : encoder.encode(holdings.map(HoldingSummary.init))
            } catch {
                throw AuthFailure("Could not format Equity Holdings as JSON.")
            }
            print(String(decoding: data, as: UTF8.self))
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
        .number
            .locale(Locale(identifier: "en_US_POSIX"))
            .grouping(.never)
            .precision(.fractionLength(2...))
    }

    private func printTable(_ holdings: [HoldingSummary]) {
        let header = ["Symbol", "Exchange", "Qty", "T1 Qty", "Avg Buy Price", "Last Price", "P&L"]
        let priceFormat = priceFormat
        let rows = [header] + holdings.map { holding in
            [
                holding.tradingSymbol, holding.exchange, String(holding.quantity), String(holding.t1Quantity),
                holding.averagePrice.formatted(priceFormat), holding.lastPrice.formatted(priceFormat),
                holding.pnl.formatted(priceFormat),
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

    private func printDetails(_ holding: Holding) {
        let unavailable = "Unavailable"
        let priceFormat = priceFormat
        let dayChange = holding.dayChange.map { $0.formatted(priceFormat) }
        let dayChangePercentage = holding.dayChangePercentage.map { $0.formatted(priceFormat) + "%" }
        print("""
          Instrument token: \(holding.instrumentToken)
          ISIN: \(holding.isin)
          Product: \(holding.product)
          Price: \(holding.price.formatted(priceFormat))
          Used quantity: \(holding.usedQuantity)
          Realised quantity: \(holding.realisedQuantity)
          Opening quantity: \(holding.openingQuantity)
          Short quantity: \(holding.shortQuantity.map(String.init) ?? unavailable)
          Discrepancy: \(holding.discrepancy ? "Yes" : "No")
          Close price: \(holding.closePrice.formatted(priceFormat))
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
