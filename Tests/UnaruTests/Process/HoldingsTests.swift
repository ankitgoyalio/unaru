// HoldingsTests.swift

import Foundation
import Testing

extension ReadTests {
    @Test(arguments: [ReadContract.holdings, .details])
    func holdingsShowSummaryAndOptionalDetails(_ command: ReadContract) throws {
        try cli.saveSession()
        let holdings = try command.fixture([Object].self)
        try #require(holdings.count == 2)
        let table = try command.read(cli, [holdings[0]])
        let lines = table.split(separator: "\n")
        try #require(lines.count >= 2)
        #expect(lines[0].split(separator: /[ ]{2,}/).map(String.init) ==
            ["Symbol", "Exchange", "Qty", "T1 Qty", "Avg Buy Price", "Last Price", "P&L"])
        #expect(lines[1].split(separator: " ").map(String.init) ==
            ["INFY", "NSE", "12", "3", "1456.2345", "1485.50", "-16.75"])
        let summary: Object = ["tradingSymbol": "INFY", "exchange": "NSE", "quantity": 12,
                               "t1Quantity": 3, "averagePrice": 1456.2345, "lastPrice": 1485.50, "pnl": -16.75]
        if command == .holdings {
            #expect(lines.count == 2)
            try command.checkJSON(cli, [holdings[0]], [summary])
            return
        }
        let expected = [
            "ISIN: INE009A01021", "Day change: 0.00", "Day change percentage: -1.25%",
            "Collateral quantity: 4", "Collateral type: pledged",
            "Authorised quantity: 5", "Authorised date: 2025-01-17 00:00:00",
            "debit (2025-01-16 00:00:00): 0", "debit (2025-01-17 00:00:00): 5",
            "MTF quantity: 6", "MTF used quantity: 1", "MTF average price: 1400.25",
            "MTF value: 8401.50", "MTF initial margin: 0.00"
        ]
        #expect(lines.dropFirst(2).map { $0.trimmingCharacters(in: .whitespaces) }.sorted() == expected.sorted())
        let extra: Object = [
            "isin": "INE009A01021", "dayChange": 0, "dayChangePercentage": -1.25,
            "collateralQuantity": 4, "collateralType": "pledged",
            "authorisedQuantity": 5, "authorisedDate": "2025-01-17 00:00:00",
            "authorisation": ["debit": ["2025-01-17 00:00:00": 5, "2025-01-16 00:00:00": 0]],
            "mtf": ["quantity": 6, "usedQuantity": 1, "averagePrice": 1400.25, "value": 8401.50, "initialMargin": 0]
        ]
        let populated = summary.merging(extra) { _, new in new }
        var sparse = populated
        for key in ["dayChange", "dayChangePercentage", "collateralType", "authorisedDate", "authorisation", "mtf"] {
            sparse[key] = NSNull()
        }
        sparse["collateralQuantity"] = 0
        sparse["authorisedQuantity"] = 0
        try command.checkJSON(cli, holdings, [populated, sparse])
    }

    @Test(arguments: ["", "   ", " \t "])
    func holdingsTreatBlankCollateralAsUnavailable(_ blank: String) throws {
        try cli.saveSession()
        let holdings = try ReadContract.details.fixture([Object].self)
        var holding = try #require(holdings.first)
        holding["collateral_quantity"] = 0
        holding["collateral_type"] = blank
        let table = try ReadContract.details.read(cli, [holding])
        #expect(table.contains("Collateral type: Unavailable"))
        let json = try ReadContract.details.read(cli, [holding], json: true)
        let rows = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [Object])
        #expect(rows.count == 1)
        #expect(rows.first?["collateralType"] is NSNull)
        #expect(rows.first?["collateralQuantity"] as? Int == 0)
    }

}
