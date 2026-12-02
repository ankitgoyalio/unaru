//
//  HoldingDetails.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/12/01.
//
//  Copyright (c) 2026 Ankit Goyal
//

import KiteConnect

struct HoldingDetails: Encodable {
    let holding: Holding

    init(_ holding: Holding) {
        self.holding = holding
    }

    private enum CodingKeys: String, CodingKey {
        case isin, dayChange, dayChangePercentage
        case collateralQuantity, collateralType, authorisedQuantity, authorisedDate, authorisation, mtf
    }

    func encode(to encoder: any Encoder) throws {
        try HoldingSummary(holding).encode(to: encoder)
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(holding.isin, forKey: .isin)
        try fields.encode(holding.dayChange, forKey: .dayChange)
        try fields.encode(holding.dayChangePercentage, forKey: .dayChangePercentage)
        try fields.encode(holding.collateralQuantity, forKey: .collateralQuantity)
        try fields.encode(holding.availableCollateralType, forKey: .collateralType)
        try fields.encode(holding.authorisedQuantity, forKey: .authorisedQuantity)
        try fields.encode(holding.authorisedDate, forKey: .authorisedDate)
        try fields.encode(holding.authorisation, forKey: .authorisation)
        try fields.encode(holding.mtf.map(MarginTradingDetails.init), forKey: .mtf)
    }

    private struct MarginTradingDetails: Encodable {
        let quantity: Int64
        let usedQuantity: Int64
        let averagePrice: Double
        let value: Double
        let initialMargin: Double

        init(_ details: Holding.MarginTradingDetails) {
            quantity = details.quantity
            usedQuantity = details.usedQuantity
            averagePrice = details.averagePrice
            value = details.value
            initialMargin = details.initialMargin
        }
    }
}

extension Holding {
    var availableCollateralType: String? {
        guard let collateralType, !collateralType.isEmpty else { return nil }
        return collateralType
    }
}
