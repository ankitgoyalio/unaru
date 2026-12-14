// ReadContract.swift

import Foundation

typealias Object = [String: Any]

private indirect enum Field {
    case string, integer, number, boolean, optional(Field), object([String: Field]), dictionary(Field)

    func accepts(_ value: Any) -> Bool {
        switch self {
            case .string: return value is String

            case .integer, .number, .boolean:
                guard let n = value as? NSNumber else { return false }
                let boolean = CFGetTypeID(n) == CFBooleanGetTypeID()
                switch self {
                    case .integer: return !boolean && n is Int && !["d", "f"].contains(String(cString: n.objCType))

                    case .number: return !boolean && n.doubleValue.isFinite

                    default: return boolean
                }

            case let .optional(field): return value is NSNull || field.accepts(value)

            case let .object(fields):
                guard let row = value as? Object, row.count == fields.count else { return false }
                return fields.allSatisfy { key, field in row[key].map(field.accepts) == true }

            case let .dictionary(field):
                guard let dictionary = value as? Object else { return false }
                return dictionary.values.allSatisfy(field.accepts)
        }
    }
}

enum ReadContract: String, CaseIterable {
    case holdings, details, positions, funds, orders

    var arguments: [String] {
        self == .details ? ["holdings", "--details"] : [rawValue]
    }

    var empty: String? {
        switch self {
            case .holdings, .details: "No equity holdings found."

            case .positions: "No net positions found."

            case .orders: "No orders found for today."

            case .funds: nil
        }
    }

    private var fields: [String: Field] {
        switch self {
            case .holdings:
                return ["tradingSymbol": .string, "exchange": .string, "quantity": .integer, "t1Quantity": .integer,
                        "averagePrice": .number, "lastPrice": .number, "pnl": .number]

            case .details:
                return Self.holdings.fields.merging([
                    "isin": .string, "dayChange": .optional(.number), "dayChangePercentage": .optional(.number),
                    "collateralQuantity": .integer, "collateralType": .optional(.string),
                    "authorisedQuantity": .integer, "authorisedDate": .optional(.string),
                    "authorisation": .optional(.dictionary(.dictionary(.integer))),
                    "mtf": .optional(.object(["quantity": .integer, "usedQuantity": .integer,
                                              "averagePrice": .number, "value": .number, "initialMargin": .number]))
                ]) { _, new in new }

            case .positions:
                return ["tradingSymbol": .string, "exchange": .string, "product": .string, "quantity": .integer,
                        "averagePrice": .number, "lastPrice": .number, "pnl": .number]

            case .funds:
                return ["segment": .string, "enabled": .boolean, "availableFunds": .number, "usedMargin": .number]

            case .orders:
                return ["orderID": .string, "orderTimestamp": .string, "tradingSymbol": .string,
                        "exchange": .string, "transactionType": .string, "status": .string,
                        "quantity": .number, "filledQuantity": .number]
        }
    }

    func validJSON(_ output: String) -> Bool {
        guard let rows = try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [Object],
              rows.allSatisfy(Field.object(fields).accepts) else { return false }
        return self != .funds || validSegments(rows.compactMap { $0["segment"] as? String })
    }

    private func validSegments(_ names: [String]) -> Bool {
        names == ["equity"] || names == ["equity", "commodity"]
    }

    private var columns: (String, [String]) {
        let integer = #"-?[0-9]+"#
        let quantity = #"-?[0-9]+(?:\.[0-9]*[1-9])?"#
        switch self {
            case .holdings, .details:
                return ("Symbol  Exchange  Qty  T1 Qty  Avg Buy Price  Last Price  P&L", [integer, integer, amount, amount, amount])

            case .positions:
                return ("Symbol  Exchange  Product  Qty  Avg Price  Last Price  P&L", [integer, amount, amount, amount])

            case .funds:
                return ("Segment  Enabled  Available Funds  Used Margin", [amount, amount])

            case .orders:
                return ("Order ID  Placement Time  Symbol  Exchange  Side  Status  Qty  Filled Qty", [quantity, quantity])
        }
    }

    func validTable(_ output: String) -> Bool {
        if output.trimmingCharacters(in: .whitespacesAndNewlines) == empty { return true }
        let blocks = output.trimmingCharacters(in: .newlines).components(separatedBy: "\n\n")
        guard self == .details || blocks.count == 1 else { return false }
        return blocks.allSatisfy { block in
            let lines = block.components(separatedBy: "\n")
            if self == .details {
                return validRows(Array(lines.prefix(2))) && validDetails(Array(lines.dropFirst(2)))
            }
            return validRows(lines)
        }
    }

    private func validRows(_ lines: [String]) -> Bool {
        let (header, numbers) = columns
        let labels = header.components(separatedBy: "  ")
        guard lines.count > 1, lines[0].split(separator: /[ ]{2,}/).map(String.init) == labels else { return false }
        let gaps = lines[0].matches(of: /[ ]{2,}/)
        let starts = [0] + gaps.map { lines[0].distance(from: lines[0].startIndex, to: $0.range.upperBound) }
        let numericStart = labels.count - numbers.count
        let numericEnds = zip(starts, labels).map { $0 + $1.count }.suffix(numbers.count)
        var segments = [String]()
        for line in lines.dropFirst() {
            guard line.count == lines[0].count else { return false }
            let chars = Array(line)
            for i in 0 ..< numericStart - 1 {
                let next = starts[i + 1]
                guard chars[(next - 2) ..< next].allSatisfy({ $0 == " " }) else { return false }
                let field = String(chars[starts[i] ..< next]).trimmingCharacters(in: .whitespaces)
                if field.isEmpty && !(self == .orders && i == 1) { return false }
                if self == .funds { segments.append(field) }
            }
            var end = chars.count
            for (boundary, pattern) in zip(numericEnds, numbers).reversed() {
                guard end == boundary else { return false }
                let value = String(chars[..<end].reversed().prefix { $0 != " " }.reversed())
                guard matches(value, pattern) else { return false }
                let before = end - value.count
                end = chars[..<before].lastIndex(where: { $0 != " " }).map { $0 + 1 } ?? 0
                guard before - end >= 2 else { return false }
            }
            guard end > starts[numericStart - 1] else { return false }
            let last = String(chars[starts[numericStart - 1] ..< end])
            if self == .funds && !["Yes", "No"].contains(last) { return false }
        }
        return self != .funds || validSegments(segments)
    }
}

private let amount = #"-?[0-9]+\.[0-9]{2,}"#

private func matches(_ value: String, _ pattern: String) -> Bool {
    value.range(of: "\\A(?:\(pattern))\\z", options: .regularExpression) != nil
}

private func validDetails(_ lines: [String]) -> Bool {
    let required = [
        "  ISIN: .+", "  Day change: (\(amount)|Unavailable)", "  Day change percentage: (\(amount)%|Unavailable)",
        "  Collateral quantity: -?[0-9]+", "  Collateral type: .+", "  Authorised quantity: -?[0-9]+", "  Authorised date: .*"
    ]
    let mtf = ["  MTF quantity: -?[0-9]+", "  MTF used quantity: -?[0-9]+", "  MTF average price: \(amount)",
               "  MTF value: \(amount)", "  MTF initial margin: \(amount)"]
    guard lines.count >= required.count, zip(lines, required).allSatisfy(matches) else { return false }
    let rest = lines.dropFirst(required.count).drop(while: { matches($0, #"    .+ \(.+\): -?[0-9]+"#) })
    return rest.isEmpty || (rest.count == mtf.count && zip(rest, mtf).allSatisfy(matches))
}
