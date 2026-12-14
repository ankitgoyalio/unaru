// ReadTests.swift

import Foundation
import Testing

extension ReadContract {
    var endpoint: String {
        switch self {
            case .holdings, .details: "/portfolio/holdings"

            case .positions: "/portfolio/positions"

            case .funds: "/user/margins"

            case .orders: "/orders"
        }
    }

    func fixture<T>(_ type: T.Type) throws -> T {
        let url = try #require(Bundle.module.url(forResource: arguments[0], withExtension: "json", subdirectory: "Fixtures"))
        return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? T)
    }

    func read(_ cli: CLIFixture, _ data: Any, json: Bool = false) throws -> String {
        try cli.success(data)
        let output = try cli.output(arguments + (json ? ["--json"] : []))
        try cli.checkGET(endpoint)
        if json {
            #expect(validJSON(output))
        } else {
            #expect(validTable(output))
        }
        return output
    }

    func checkJSON(_ cli: CLIFixture, _ data: Any, _ expected: [Object]) throws {
        let output = try read(cli, data, json: true)
        let actual = try JSONSerialization.jsonObject(with: Data(output.utf8)) as? NSArray
        #expect(actual == expected as NSArray)
    }
}

private func cells(_ table: String) -> [[String]] {
    table.split(separator: "\n").map { $0.split(separator: /[ ]{2,}/).map(String.init) }
}

@Suite(.serialized)
struct ReadTests {
    let cli: CLIFixture
    init() throws { cli = try CLIFixture() }

    @Test(arguments: ReadContract.allCases)
    func helpWithoutSession(_ command: ReadContract) throws {
        let help = try cli.output(command.arguments + ["--help"])
        #expect(help.contains("unaru \(command.arguments[0])"))
        #expect(help.contains("--json"))
        switch command {
            case .positions: #expect(help.contains("Show your Net Positions."))

            case .orders: #expect(help.contains("Show today's Orders."))

            case .holdings, .details: #expect(help.contains("--details"))

            case .funds: #expect(help.contains("Available Funds and Used Margin"))
        }
    }

    @Test(arguments: ReadContract.allCases, [false, true])
    func signedOutMakesNoRequest(_ command: ReadContract, json: Bool) throws {
        try cli.saveCredentials()
        try cli.success([])
        try cli.run(command.arguments + (json ? ["--json"] : [])).checkFailure("unaru auth login")
        #expect(try cli.requests().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: cli.tokenFile.path))
        #expect(try String(contentsOf: cli.env, encoding: .utf8) == CLIFixture.credentials)
    }

    @Test(arguments: ReadContract.allCases, [false, true])
    func failuresArePrivateAndPreserveSession(_ command: ReadContract, json: Bool) throws {
        try cli.saveSession()
        let message = "Rejected \(CLIFixture.key):\(CLIFixture.token) with \(CLIFixture.secret)"
        let malformed: Any = command == .positions ? ["net": message] : [["order_id": message]]
        let cases: [(Int, Object)] = [
            (403, ["status": "error", "error_type": "TokenException", "message": message]),
            (503, ["status": "error", "error_type": "NetworkException", "message": message]),
            (403, ["message": message]), (200, ["status": "success", "data": malformed])
        ]
        for (status, body) in cases {
            try cli.respond(body, status: status)
            let result = try cli.run(command.arguments + (json ? ["--json"] : []))
            if body["error_type"] as? String == "TokenException" {
                result.checkFailure("unaru auth login")
            } else {
                result.checkFailure(command == .orders ? "Could not load Orders from Kite. Try again." : "Try again")
                #expect(!result.stderr.contains("unaru auth login"))
            }
            try cli.checkGET(command.endpoint)
        }
    }

    @Test(arguments: [ReadContract.positions, .orders, .holdings, .details])
    func emptyResults(_ command: ReadContract) throws {
        try cli.saveSession()
        var data: Any = []
        if command == .positions {
            var views = try command.fixture(Object.self)
            views["net"] = []
            data = views
        }
        let message = try #require(command.empty)
        #expect(try command.read(cli, data) == message + "\n")
        #expect(try command.read(cli, data, json: true) == "[]\n")
    }

    @Test
    func positionsPreserveSignedAndClosedNetRowsInKiteOrder() throws {
        try cli.saveSession()
        let command = ReadContract.positions
        let views = try command.fixture(Object.self)
        let table = try command.read(cli, views)
        #expect(cells(table) == [
            ["Symbol", "Exchange", "Product", "Qty", "Avg Price", "Last Price", "P&L"],
            ["TCS", "NSE", "MIS", "-3", "250.12345", "249.50", "1.87035"],
            ["INFY", "BSE", "CNC", "0", "0.00", "1500.00", "-7.20"],
            ["TCS", "NSE", "NRML", "6", "248.00", "249.50", "9.00"]
        ])
        try command.checkJSON(cli, views, [
            ["tradingSymbol": "TCS", "exchange": "NSE", "product": "MIS", "quantity": -3,
             "averagePrice": 250.12345, "lastPrice": 249.5, "pnl": 1.87035],
            ["tradingSymbol": "INFY", "exchange": "BSE", "product": "CNC", "quantity": 0,
             "averagePrice": 0, "lastPrice": 1500, "pnl": -7.2],
            ["tradingSymbol": "TCS", "exchange": "NSE", "product": "NRML", "quantity": 6,
             "averagePrice": 248, "lastPrice": 249.5, "pnl": 9]
        ])
    }

    @Test(arguments: [true, false])
    func fundsShowAvailableFundsAndUsedMargin(includeCommodity: Bool) throws {
        try cli.saveSession()
        let command = ReadContract.funds
        var data = try command.fixture(Object.self)
        var expected: [Object] = [["segment": "equity", "enabled": true, "availableFunds": 99725.05, "usedMargin": 106_716.2345]]
        var rows = [["Segment", "Enabled", "Available Funds", "Used Margin"], ["equity", "Yes", "99725.05", "106716.2345"]]
        if includeCommodity {
            expected.append(["segment": "commodity", "enabled": false, "availableFunds": 1500, "usedMargin": 25.5])
            rows.append(["commodity", "No", "1500.00", "25.50"])
        } else {
            data.removeValue(forKey: "commodity")
        }
        #expect(try cells(command.read(cli, data)) == rows)
        try command.checkJSON(cli, data, expected)
    }

    @Test
    func ordersPreservePlacementTimeStatusAndFractionalFills() throws {
        try cli.saveSession()
        let command = ReadContract.orders
        let data = try command.fixture([Object].self)
        let rows = [
            ["O-3", "2026-12-01 10:32:11", "INFY", "NSE", "BUY", "OPEN", "12", "3.125"],
            ["O-1", "2026-12-01 09:25:09", "TCS", "BSE", "SELL", "COMPLETE", "2", "2"],
            ["O-5", "2026-12-01 12:00:00", "INFY", "NSE", "BUY", "CANCELLED", "12", "0"],
            ["O-2", "2026-12-01 09:59:30", "INFY", "NSE", "BUY", "REJECTED", "12", "0"],
            ["O-4", "2026-12-01 11:01:02", "INFY", "NSE", "BUY", "REVIEW In Progress", "12", "0"]
        ]
        let header = ["Order ID", "Placement Time", "Symbol", "Exchange", "Side", "Status", "Qty", "Filled Qty"]
        #expect(try cells(command.read(cli, data)) == [header] + rows)
        try command.checkJSON(cli, data, rows.map { row in
            ["orderID": row[0], "orderTimestamp": row[1], "tradingSymbol": row[2], "exchange": row[3],
             "transactionType": row[4], "status": row[5], "quantity": Double(row[6])!, "filledQuantity": Double(row[7])!]
        })
    }
}
