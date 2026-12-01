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
        let summaries = holdings.map(HoldingSummary.init)
        if json {
            let data: Data
            do {
                data = try JSONEncoder().encode(summaries)
            } catch {
                throw AuthFailure("Could not format Equity Holdings as JSON.")
            }
            print(String(decoding: data, as: UTF8.self))
        } else if summaries.isEmpty {
            print("No equity holdings found.")
        } else {
            printTable(summaries)
        }
    }

    private func printTable(_ holdings: [HoldingSummary]) {
        let header = ["Symbol", "Exchange", "Qty", "T1 Qty", "Avg Buy Price", "Last Price", "P&L"]
        let priceFormat = FloatingPointFormatStyle<Double>.number
            .locale(Locale(identifier: "en_US_POSIX"))
            .grouping(.never)
            .precision(.fractionLength(2...))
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
