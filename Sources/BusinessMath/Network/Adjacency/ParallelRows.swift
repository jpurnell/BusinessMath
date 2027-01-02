//
//  ParallelRows.swift
//  BusinessMath
//

import Foundation

/// Computes one value per node, in chunks, on up to `tasks` tasks, and assembles them in node order.
///
/// Each value is computed by `body` for its own node only, reading shared inputs that do not change
/// while it runs, so a node's value is the same whichever task computes it and however the nodes
/// are chunked. Nothing is added across nodes here: every reduction over nodes stays with the
/// caller, serial, in node order. That is what makes an algorithm's result the same, to the bit, at
/// any `maxParallelism`.
@usableFromInline
enum ParallelRows {

	/// Nodes below which the work runs on the calling task: a task costs more than a few thousand rows.
	@usableFromInline static let minimumChunk = 2_048

	/// `body(range)` for consecutive ranges covering `0..<count`, concatenated in order.
	///
	/// - Parameters:
	///   - count: How many nodes.
	///   - tasks: The most tasks to run at once; one runs everything on the calling task.
	///   - body: The values of the nodes in a range, in order; its count must be the range's.
	@inlinable
	static func map(
		count: Int, tasks: Int,
		_ body: @escaping @Sendable (Range<Int>) throws(AlgorithmError) -> [Double]
	) async throws(AlgorithmError) -> [Double] {
		guard tasks > 1, count > minimumChunk else { return try body(0..<count) }
		// Four chunks a task, so a slow chunk (a hub's row) does not leave the others idle.
		let chunk = max(minimumChunk, (count + tasks * 4 - 1) / (tasks * 4))
		let starts = Array(stride(from: 0, to: count, by: chunk))
		do {
			return try await withThrowingTaskGroup(of: (Int, [Double]).self) { group in
				// At most `tasks` chunks run at once: start that many, then one more as each finishes.
				var next = 0
				while next < starts.count && next < tasks {
					let start = starts[next]
					let range = start..<min(start + chunk, count)
					group.addTask { (start, try body(range)) }
					next += 1
				}
				var out = [Double](repeating: 0, count: count)
				while let (start, values) = try await group.next() {
					out.replaceSubrange(start..<(start + values.count), with: values)
					if next < starts.count {
						let following = starts[next]
						let range = following..<min(following + chunk, count)
						group.addTask { (following, try body(range)) }
						next += 1
					}
				}
				return out
			}
		} catch let error as AlgorithmError {
			throw error
		} catch {
			// A task group reports only what its tasks throw, and these throw AlgorithmError; a
			// CancellationError from the runtime means the same thing as our own check.
			throw error is CancellationError ? AlgorithmError.cancelled : AlgorithmError.adjacency(String(describing: error))
		}
	}
}
