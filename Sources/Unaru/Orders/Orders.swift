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
        let orders = try await readSavedSession { client, accessToken, apiKey in
            try await client.orders(accessToken: accessToken, apiKey: apiKey)
        }
        let summaries = orders.map(OrderSummary.init)
        if json {
            try ReadCommandOutput.printJSON(summaries, failureMessage: "Could not format Orders as JSON.")
        } else if summaries.isEmpty {
            print("No orders found for today.")
        } else {
            printTable(summaries)
        }
    }

    private func printTable(_ orders: [OrderSummary]) {
        let header = ["Order ID", "Placement Time", "Symbol", "Exchange", "Side", "Status", "Qty", "Filled Qty"]
        let quantityFormat = ReadCommandOutput.numberFormat(minimumFractionDigits: 0)
        let rows = orders.map { order in
            [
                order.orderID, order.orderTimestamp, order.tradingSymbol, order.exchange,
                order.transactionType, order.status,
                order.quantity.formatted(quantityFormat), order.filledQuantity.formatted(quantityFormat),
            ]
        }
        ReadCommandOutput.printTable(header: header, rows: rows, textColumns: 6)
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
