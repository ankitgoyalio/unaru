//
//  ReadCommandOutput.swift
//  Unaru
//
//  Created by Ankit Goyal on 2026/12/01.
//
//  Copyright (c) 2026 Ankit Goyal
//

import Foundation

enum ReadCommandOutput {
    static func printTable(header: [String], rows: [[String]], textColumns: Int) {
        let allRows = [header] + rows
        let widths = header.indices.map { column in
            allRows.map { $0[column].count }.max() ?? 0
        }
        for row in allRows {
            let cells = row.enumerated().map { column, value in
                let padding = String(repeating: " ", count: widths[column] - value.count)
                return column < textColumns ? value + padding : padding + value
            }
            print(cells.joined(separator: "  "))
        }
    }

    static func numberFormat(minimumFractionDigits: Int) -> FloatingPointFormatStyle<Double> {
        .number
            .locale(Locale(identifier: "en_US_POSIX"))
            .grouping(.never)
            .precision(.fractionLength(minimumFractionDigits...))
    }

    static func printJSON(_ value: some Encodable, failureMessage: String) throws {
        let data: Data
        do {
            data = try JSONEncoder().encode(value)
        } catch {
            throw CLIError(errorDescription: failureMessage)
        }
        print(String(decoding: data, as: UTF8.self))
    }
}

private struct CLIError: LocalizedError {
    let errorDescription: String?
}
