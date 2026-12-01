//
//  Orders.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/12/01.
//
//  Copyright (c) 2026 Ankit Goyal
//

import ArgumentParser
import Foundation
import KiteConnect

struct Orders: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show today's Orders.")

    @Flag(help: "Output Orders as JSON.")
    var json = false

    func run() async throws {
        let store = AuthEnvironment.makeStore()
        guard let accessToken = try store.loadAccessToken(),
              let credentials = try store.loadCredentials()
        else { throw AuthFailure("Signed out. Run unaru auth login to sign in.") }

        let client = AuthEnvironment.makeKiteClient()
        guard let orders = try await client.orders(
            accessToken: accessToken,
            apiKey: credentials.apiKey
        ) else {
            throw AuthFailure("Kite Session expired or is invalid. Run unaru auth login to sign in.")
        }
        let summaries = orders.map(OrderSummary.init)
        if json {
            let data: Data
            do {
                data = try JSONEncoder().encode(summaries)
            } catch {
                throw AuthFailure("Could not format Orders as JSON.")
            }
            print(String(decoding: data, as: UTF8.self))
        } else if summaries.isEmpty {
            print("No orders found for today.")
        } else {
            printTable(summaries)
        }
    }

    private func printTable(_ orders: [OrderSummary]) {
        let header = ["Order ID", "Placement Time", "Symbol", "Exchange", "Side", "Status", "Qty", "Filled Qty"]
        let quantityFormat = FloatingPointFormatStyle<Double>.number
            .locale(Locale(identifier: "en_US_POSIX"))
            .grouping(.never)
            .precision(.fractionLength(0...))
        let rows = [header] + orders.map { order in
            [
                order.orderID, order.orderTimestamp, order.tradingSymbol, order.exchange,
                order.transactionType, order.status,
                order.quantity.formatted(quantityFormat), order.filledQuantity.formatted(quantityFormat),
            ]
        }
        let widths = header.indices.map { column in
            rows.map { $0[column].count }.max() ?? 0
        }
        for row in rows {
            let cells = row.enumerated().map { column, value in
                let padding = String(repeating: " ", count: widths[column] - value.count)
                return column < 6 ? value + padding : padding + value
            }
            print(cells.joined(separator: "  "))
        }
    }
}

private struct OrderSummary: Encodable {
    let orderID: String
    let orderTimestamp: String
    let tradingSymbol: String
    let exchange: String
    let transactionType: String
    let status: String
    let quantity: Double
    let filledQuantity: Double

    init(_ order: Order) {
        orderID = order.orderID
        orderTimestamp = order.orderTimestamp
        tradingSymbol = order.tradingSymbol
        exchange = order.exchange
        transactionType = order.transactionType.rawValue
        status = order.status.rawValue
        quantity = order.quantity
        filledQuantity = order.filledQuantity
    }
}
