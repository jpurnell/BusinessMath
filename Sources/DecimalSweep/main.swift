//
//  main.swift
//  DecimalSweep
//
//  Created by Justin Purnell on 2026-12-09.
//

import BusinessMathDecimal
import Foundation

/// Writes one line to standard output and flushes it, so a process reading `draws` answers
/// one request at a time instead of waiting for a full pipe buffer.
func writeLine(_ text: String) {
	FileHandle.standardOutput.write(Data((text + "\n").utf8))
}

if #available(anyAppleOS 26.0, *) {
	let code = DecimalSweepCommand.run(
		arguments: Array(CommandLine.arguments.dropFirst()),
		input: { readLine() },
		output: { writeLine($0) }
	)
	exit(code)
} else {
	FileHandle.standardError.write(Data("decimal-sweep needs anyAppleOS 26.0 or later\n".utf8))
	exit(1)
}
