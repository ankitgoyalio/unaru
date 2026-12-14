// SmokeCheckTests.swift

import Foundation
import Testing

extension ReadTests {
    @Test(arguments: ReadContract.allCases)
    func smokeCheckRejectsMalformedTables(_ command: ReadContract) throws {
        try cli.saveSession()
        var fixture = try command.fixture(Any.self)
        if command == .orders {
            var orders = try #require(fixture as? [Object])
            var extra = try #require(orders.first)
            extra["order_timestamp"] = ""
            extra["status"] = "REVIEW  In Progress"
            orders.append(extra)
            fixture = orders
        }
        let output = try command.read(cli, fixture)
        var lines = output.components(separatedBy: "\n")
        try #require(lines.count >= 2)
        #expect(!command.validTable(lines[0] + "\nrow missing every column\n"))
        let original = lines[1]
        lines[1] += "  12.01"
        #expect(!command.validTable(lines.joined(separator: "\n")))
        lines[1] = original.replacing(/\S+$/, with: "invalid")
        #expect(!command.validTable(lines.joined(separator: "\n")))
        if command == .details {
            let blocks = output.components(separatedBy: "\n\n")
            try #require(blocks.count == 2)
            #expect(!command.validTable(blocks[0] + "\n\n" + blocks[1].replacing("  ISIN: ", with: "  Other: ")))
            #expect(!command.validTable(output.replacing(/[ ][ ]MTF value: .+\n/, with: "")))
        }
    }

    @Test(arguments: ReadContract.allCases)
    func smokeCheckRejectsMissingExtraAndMistypedJSONFields(_ command: ReadContract) throws {
        try cli.saveSession()
        let output = try command.read(cli, command.fixture(Any.self), json: true)
        let rows = try #require(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [Object])
        let first = try #require(rows.first)
        func reject(_ row: Object) throws {
            let data = try JSONSerialization.data(withJSONObject: [row])
            #expect(!command.validJSON(String(decoding: data, as: UTF8.self)))
        }
        var changed = first
        changed["unexpected"] = 1
        try reject(changed)
        for key in first.keys {
            changed = first
            changed.removeValue(forKey: key)
            try reject(changed)
        }
        changed = first
        switch command {
            case .funds: changed["enabled"] = 1

            case .orders: changed["filledQuantity"] = false

            case .positions, .holdings: changed["quantity"] = 1.25

            case .details: changed["mtf"] = ["quantity": "6"]
        }
        try reject(changed)
    }
}
