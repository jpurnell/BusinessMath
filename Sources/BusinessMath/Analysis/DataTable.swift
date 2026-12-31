//
//  DataTable.swift
//  BusinessMath
//
//  Created on November 23, 2025.
//

import Foundation

/// A utility for generating data tables with one or two variable inputs.
///
/// Data tables are commonly used in financial analysis to show how changes in input
/// variables affect calculated outputs. This is similar to Excel's "What-If Analysis"
/// data table feature.
///
/// ## Use Cases
///
/// - **Sensitivity Analysis**: See how NPV changes with different discount rates
/// - **Scenario Planning**: Calculate profit under various price/volume combinations
/// - **Loan Analysis**: Generate payment schedules for different rates and terms
///
/// ## Example - One Variable Table
///
/// ```swift
/// let periods = Period.documentationQuarters
/// // Calculate loan payments for different interest rates
/// let rates = [0.03, 0.04, 0.05, 0.06, 0.07]
/// let table = DataTable.oneVariable(
///     inputs: rates,
///     calculate: { rate in
///         payment(presentValue: 100_000, rate: rate / 12, periods: 360)
///     }
/// )
///
/// for (rate, payment) in table {
///     print("Rate: \(rate * 100)%, Payment: $\(payment)")
/// }
/// ```
///
/// ## Example - Two Variable Table
///
/// ```swift
/// // Calculate profit for different price/volume combinations
/// let prices = [10.0, 12.0, 14.0, 16.0]
/// let volumes = [100.0, 200.0, 300.0, 400.0, 500.0]
/// let fixedCosts = 500.0
///
/// let table = DataTable.twoVariable(
///     rowInputs: prices,
///     columnInputs: volumes,
///     calculate: { price, volume in
///         price * volume - fixedCosts
///     }
/// )
///
/// // table[0][0] = profit at price $10, volume 100
/// // table[3][4] = profit at price $16, volume 500
/// ```
public struct DataTable<Input, Output> {

    /// Generates a one-variable data table.
    ///
    /// Creates a table showing how the output changes as a single input variable changes.
    /// Each row in the result contains an input value and its corresponding output.
    ///
    /// - Parameters:
    ///   - inputs: Array of input values to test
    ///   - calculate: Function that calculates the output for each input
    ///
    /// - Returns: Array of tuples containing (input, output) pairs
    ///
    /// - Complexity: O(n) where n is the number of inputs
    public static func oneVariable(
        inputs: [Input],
        calculate: (Input) -> Output
    ) -> [(input: Input, output: Output)] {
        return inputs.map { input in
            (input: input, output: calculate(input))
        }
    }

    /// Generates a two-variable data table.
    ///
    /// Creates a matrix showing how the output changes as two input variables change.
    /// The result is a 2D array where:
    /// - Rows correspond to `rowInputs`
    /// - Columns correspond to `columnInputs`
    /// - `result[i][j]` = output for `rowInputs[i]` and `columnInputs[j]`
    ///
    /// - Parameters:
    ///   - rowInputs: Array of values for the first variable (rows)
    ///   - columnInputs: Array of values for the second variable (columns)
    ///   - calculate: Function that calculates the output for each input combination
    ///
    /// - Returns: 2D array of outputs, indexed by [row][column]
    ///
    /// - Complexity: O(m × n) where m is row count and n is column count
    public static func twoVariable(
        rowInputs: [Input],
        columnInputs: [Input],
        calculate: (Input, Input) -> Output
    ) -> [[Output]] {
        return rowInputs.map { rowInput in
            columnInputs.map { columnInput in
                calculate(rowInput, columnInput)
            }
        }
    }

    /// Generates a two-variable data table with different input types for rows and columns.
    ///
    /// This variant allows different types for row and column inputs, useful when
    /// analyzing combinations of different variable types (e.g., interest rates and periods).
    ///
    /// - Parameters:
    ///   - rowInputs: Array of values for the first variable (rows)
    ///   - columnInputs: Array of values for the second variable (columns)
    ///   - calculate: Function that calculates the output for each input combination
    ///
    /// - Returns: 2D array of outputs, indexed by [row][column]
    public static func twoVariableMixed<RowInput, ColumnInput>(
        rowInputs: [RowInput],
        columnInputs: [ColumnInput],
        calculate: (RowInput, ColumnInput) -> Output
    ) -> [[Output]] {
        return rowInputs.map { rowInput in
            columnInputs.map { columnInput in
                calculate(rowInput, columnInput)
            }
        }
    }
}

/// Extension providing formatted output for data tables
extension DataTable where Output: CustomStringConvertible {

    /// Formats a one-variable table as a string with aligned columns.
    ///
    /// - Parameters:
    ///   - table: The one-variable table to format
    ///   - inputHeader: Header text for the input column
    ///   - outputHeader: Header text for the output column
    ///
    /// - Returns: Formatted table as a string
    public static func formatOneVariable(
        _ table: [(input: Input, output: Output)],
        inputHeader: String = "Input",
        outputHeader: String = "Output"
    ) -> String where Input: CustomStringConvertible {
        var lines: [String] = []

        // Header
        lines.append("\(inputHeader)\t\(outputHeader)")
        lines.append(String(repeating: "-", count: 40))

        // Data rows
        for (input, output) in table {
            lines.append("\(input)\t\(output)")
        }

        return lines.joined(separator: "\n")
    }

    /// A value right-aligned in a 12-character column, whole, and never run into the column before it.
    ///
    /// A value of 12 characters or more is written whole after one space. Until 2026-12-24 it was cut
    /// to its last 12 characters, so 123456789012345.0 printed as `"56789012345.0"` and read as part of
    /// the previous cell.
    static func column(_ text: String) -> String {
        text.count < 12 ? text.paddingLeft(toLength: 12) : " " + text
    }

    /// A row label left-aligned in a 16-character column, whole, followed by at least one space when
    /// it fills the column. Foundation's `padding(toLength:withPad:startingAt:)` truncated it.
    static func rowLabel(_ text: String) -> String {
        text.count < 16 ? text.paddingRight(toLength: 16) : text + " "
    }

    /// Formats a two-variable table as a matrix with row and column headers.
    ///
    /// - Parameters:
    ///   - table: The two-variable table to format
    ///   - rowInputs: Row input values for labeling
    ///   - columnInputs: Column input values for labeling
    ///
    /// - Returns: Formatted table as a string
    public static func formatTwoVariable(
        _ table: [[Output]],
        rowInputs: [Input],
        columnInputs: [Input]
    ) -> String where Input: CustomStringConvertible {
        var lines: [String] = []

        // Header row with column labels
		var headerRow = " ".paddingRight(toLength: 16)
        for colInput in columnInputs {
			headerRow += Self.column("\(colInput)")
        }
        lines.append(headerRow)
		lines.append(String(repeating: "=", count: columnInputs.count * 12 + 16))

        // Data rows with row labels
        for (rowIndex, rowInput) in rowInputs.enumerated() {
			var row = Self.rowLabel("\(rowInput)")
            for colIndex in 0..<columnInputs.count {
				row += Self.column("\(table[rowIndex][colIndex])")
            }
            lines.append(row)
        }

        return lines.joined(separator: "\n")
    }

    /// Formats a two-variable table with custom output formatting.
    ///
    /// Allows you to specify how each output value should be formatted, enabling
    /// control over decimal places, currency formatting, percentages, etc.
    ///
    /// ## Example
    ///
    /// ```swift
    /// let prices = [100.0, 102.5, 99.0, 105.0]
    /// let volumes = [100.0, 200.0, 300.0]
    /// let costMatrix = prices.map { price in volumes.map { volume in price * volume } }
    ///
    /// // Format as currency with 2 decimal places
    /// let formatted = DataTable<Double, Double>.formatTwoVariable(
    ///     costMatrix,
    ///     rowInputs: prices,
    ///     columnInputs: volumes,
    ///     formatOutput: { $0.number(4) }  // 4 decimal places
    /// )
    /// ```
    ///
    /// - Parameters:
    ///   - table: The two-variable table to format
    ///   - rowInputs: Row input values for labeling
    ///   - columnInputs: Column input values for labeling
    ///   - formatOutput: Closure that formats each output value
    ///
    /// - Returns: Formatted table as a string
    public static func formatTwoVariable(
        _ table: [[Output]],
        rowInputs: [Input],
        columnInputs: [Input],
        formatOutput: (Output) -> String
    ) -> String where Input: CustomStringConvertible {
        var lines: [String] = []

        // Header row with column labels
        var headerRow = " ".paddingRight(toLength: 16)
        for colInput in columnInputs {
            headerRow += Self.column("\(colInput)")
        }
        lines.append(headerRow)
        lines.append(String(repeating: "=", count: columnInputs.count * 12 + 16))

        // Data rows with row labels
        for (rowIndex, rowInput) in rowInputs.enumerated() {
            var row = Self.rowLabel("\(rowInput)")
            for colIndex in 0..<columnInputs.count {
                let formattedValue = formatOutput(table[rowIndex][colIndex])
                row += Self.column(formattedValue)
            }
            lines.append(row)
        }

        return lines.joined(separator: "\n")
    }
}

/// Extension for CSV export of data tables
extension DataTable {

    /// Exports a one-variable table to CSV format.
    ///
    /// - Parameters:
    ///   - table: The one-variable table to export
    ///   - inputHeader: Header for the input column
    ///   - outputHeader: Header for the output column
    ///
    /// - Returns: CSV formatted string
    public static func toCSV(
        _ table: [(input: Input, output: Output)],
        inputHeader: String = "Input",
        outputHeader: String = "Output"
    ) -> String where Input: CustomStringConvertible, Output: CustomStringConvertible {
        var csv = "\(inputHeader),\(outputHeader)\n"

        for (input, output) in table {
            csv += "\(input),\(output)\n"
        }

        return csv
    }

    /// Exports a two-variable table to CSV format.
    ///
    /// - Parameters:
    ///   - table: The two-variable table to export
    ///   - rowInputs: Row input values for labeling
    ///   - columnInputs: Column input values for labeling
    ///
    /// - Returns: CSV formatted string
    public static func toCSV(
        _ table: [[Output]],
        rowInputs: [Input],
        columnInputs: [Input]
    ) -> String where Input: CustomStringConvertible, Output: CustomStringConvertible {
        var csv = ""

        // Header row
        csv += ","
        for colInput in columnInputs {
            csv += "\(colInput),"
        }
        csv += "\n"

        // Data rows
        for (rowIndex, rowInput) in rowInputs.enumerated() {
            csv += "\(rowInput),"
            for colIndex in 0..<columnInputs.count {
                csv += "\(table[rowIndex][colIndex]),"
            }
            csv += "\n"
        }

        return csv
    }
}
