//
//  extensionString.swift
//  BusinessMath
//
//  Created by Justin Purnell on 12/2/25.
//

/// Padding for display that never removes any of the value.
extension StringProtocol {
	/// Returns the string padded on the left to at least `toLength` characters.
	///
	/// A string shorter than `toLength` has `character` prepended until it is `toLength` long; a
	/// string as long or longer is returned whole. Until 2026-12-24 a longer string was cut to its
	/// last `toLength` characters, so `"-1,234,567.89"` padded to 8 read `"4,567.89"`: a
	/// real-looking number with its sign and leading digits gone.
	///
	/// - Parameters:
	///   - toLength: The minimum length of the result.
	///   - character: The character used for padding. Defaults to space.
	/// - Returns: The padded string, never shorter than the original.
	public func paddingLeft(toLength: Int, withPad character: Character = " ") -> String {
		let stringLength = self.count
		guard stringLength < toLength else { return String(self) }
		return String(repeatElement(character, count: toLength - stringLength)) + self
	}

	/// Returns the string padded on the right to at least `toLength` characters.
	///
	/// The counterpart of ``paddingLeft(toLength:withPad:)``, and unlike Foundation's
	/// `padding(toLength:withPad:startingAt:)`, which truncates a longer string on the right, a
	/// string as long or longer is returned whole.
	///
	/// - Parameters:
	///   - toLength: The minimum length of the result.
	///   - character: The character used for padding. Defaults to space.
	/// - Returns: The padded string, never shorter than the original.
	public func paddingRight(toLength: Int, withPad character: Character = " ") -> String {
		let stringLength = self.count
		guard stringLength < toLength else { return String(self) }
		return self + String(repeatElement(character, count: toLength - stringLength))
	}
}
