import Testing
import Foundation
@testable import BusinessMath

/// Padding a value for display never removes any of it.
///
/// Measured on the code before this suite (`bondprobe`, arm64 macOS and x86_64 Linux, Swift 6.4.3,
/// identical): `paddingLeft(toLength:)` returned the *last* `toLength` characters of a longer string, so
/// `"1234567890123"` at 12 was `"234567890123"` and `"-1,234,567.89"` at 8 was `"4,567.89"`, real-looking
/// numbers with their leading digits and sign gone. `DataTable.formatTwoVariable` pads every cell with it
/// and every row label with Foundation's `padding(toLength:withPad:startingAt:)`, which truncates on the
/// right: a cell of 123456789012345.0 printed as `"56789012345.0"` run into the previous cell
/// (`"1.56789012345.0"`), and the row input 123456789.12345679 as `"123456789.123456"`.
@Suite("Padding keeps the whole value")
struct PaddingKeepsTheValueTests {

	@Test("paddingLeft pads a short string and leaves a long one whole")
	func paddingLeft() {
		#expect("42".paddingLeft(toLength: 5) == "   42")
		#expect("7".paddingLeft(toLength: 3, withPad: "0") == "007")
		#expect("1234567890123".paddingLeft(toLength: 12) == "1234567890123")
		#expect("-1,234,567.89".paddingLeft(toLength: 8) == "-1,234,567.89")
		#expect("exactly".paddingLeft(toLength: 7) == "exactly")
	}

	/// New on 2026-12-24 (it did not exist before; the library used Foundation's truncating padding).
	@Test("paddingRight pads a short string and leaves a long one whole")
	func paddingRight() {
		#expect("abc".paddingRight(toLength: 5) == "abc  ")
		#expect("Total Revenue:".paddingRight(toLength: 10) == "Total Revenue:")
		#expect("1,234,567".paddingRight(toLength: 4, withPad: ".") == "1,234,567")
	}

	@Test("A two-variable table keeps every value and label whole, and its columns apart")
	func dataTable() {
		let table: [[Double]] = [[1.5, 123456789012345.0], [2.0, 3.0]]
		let text = DataTable<Double, Double>.formatTwoVariable(table, rowInputs: [0.05, 123456789.123456789],
																columnInputs: [1.0, 2.0])
		let expected = [
			"                         1.0         2.0",
			"========================================",
			"0.05                     1.5 123456789012345.0",
			"123456789.12345679          2.0         3.0"
		].joined(separator: "\n")
		#expect(text == expected, "got\n\(text)")
		let formatted = DataTable<Double, Double>.formatTwoVariable(table, rowInputs: [0.05, 123456789.123456789],
																	 columnInputs: [1.0, 2.0], formatOutput: { "\($0)" })
		#expect(formatted == expected, "got\n\(formatted)")
	}
}
