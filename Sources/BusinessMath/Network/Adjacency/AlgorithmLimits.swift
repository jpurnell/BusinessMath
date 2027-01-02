//
//  AlgorithmLimits.swift
//  BusinessMath
//

import Foundation

/// How long an algorithm over an adjacency may run, and how often it looks up to check.
///
/// Every `adjacency:` entry stops with ``AlgorithmError/cancelled`` when its task is cancelled,
/// and with ``AlgorithmError/deadlineExceeded`` once ``deadline`` has passed. It checks before it
/// starts, then as it reads: at every node whose number is a multiple of ``checkEvery``, and every
/// ``checkEvery`` neighbours within a node, so one very large node cannot hold a check off.
///
/// ```swift
/// let limits = AlgorithmLimits(deadline: .now + .seconds(30))
/// let graph = try CSRGraph(nodeCount: 2, edges: [(from: 0, to: 1, weight: 1)], directed: true)
/// let run = try await Centrality.pageRank(adjacency: graph, limits: limits)
/// print(run.scores.count)   // 2
/// ```
public struct AlgorithmLimits: Sendable, Hashable {

	/// When to give up, or `nil` for no deadline.
	public var deadline: ContinuousClock.Instant?

	/// How many tasks an algorithm may use. Results never depend on it: the same graph gives the
	/// same bits at any value. One (the default) runs serially.
	public var maxParallelism: Int

	/// How many nodes, and how many neighbours within one node, between checks of cancellation
	/// and the deadline. At least one; 4,096 by default.
	public var checkEvery: Int

	/// Creates limits.
	///
	/// - Parameters:
	///   - deadline: When to give up, or `nil` for none.
	///   - maxParallelism: How many tasks may be used; one runs serially.
	///   - checkEvery: Nodes, and neighbours within a node, between checks. Below one is refused
	///     by the algorithm with ``AlgorithmError/invalidParameter(_:)``.
	public init(deadline: ContinuousClock.Instant? = nil, maxParallelism: Int = 1, checkEvery: Int = 4_096) {
		self.deadline = deadline
		self.maxParallelism = maxParallelism
		self.checkEvery = checkEvery
	}

	/// No deadline, serial, checking cancellation every 4,096 nodes and neighbours.
	public static let unlimited = AlgorithmLimits()

	/// The limits as given, or the reason they cannot be used.
	@inlinable
	func validated() throws(AlgorithmError) -> AlgorithmLimits {
		guard checkEvery >= 1 else {
			throw AlgorithmError.invalidParameter("checkEvery must be at least 1, got \(checkEvery)")
		}
		guard maxParallelism >= 1 else {
			throw AlgorithmError.invalidParameter("maxParallelism must be at least 1, got \(maxParallelism)")
		}
		return self
	}

	/// Why the algorithm must stop now, or `nil` to go on.
	@inlinable
	func interruption() -> AlgorithmError? {
		if Task.isCancelled { return .cancelled }
		if let deadline, ContinuousClock.now >= deadline { return .deadlineExceeded }
		return nil
	}
}

/// Why an algorithm over an adjacency stopped without an answer.
///
/// ```swift
/// let graph = try CSRGraph(nodeCount: 2, edges: [], directed: false)
/// do {
///     _ = try await Centrality.pageRank(adjacency: graph, damping: 1.5)
/// } catch let error as AlgorithmError {
///     print(error == .measure(.invalidDamping(1.5)))   // true
/// }
/// ```
public enum AlgorithmError: Error, Sendable, Equatable {
	/// The task running the algorithm was cancelled.
	case cancelled
	/// The limits' deadline passed.
	case deadlineExceeded
	/// A parameter or an input the algorithm cannot use, described.
	case invalidParameter(String)
	/// A refusal the ``WeightedGraph`` entries make too, carried as they make it, so both kinds of
	/// entry refuse the same inputs for the same reasons.
	case measure(GraphMeasureError)
	/// The adjacency's own failure to read, described (a damaged file, a budget charged by the
	/// store). A store maps its failures here through ``GraphAdjacency/algorithmError(from:)``.
	case adjacency(String)
}

/// An adjacency that checks its limits as it is read, and reports the base's failures as
/// ``AlgorithmError``.
///
/// Every `adjacency:` entry runs its kernel over one of these, and every ``WeightedGraph`` entry
/// runs the same kernel over the graph itself, which cannot fail; so there is one kernel per
/// algorithm and the limits cost nothing to the old entries.
@usableFromInline
struct MeteredAdjacency<Base: GraphAdjacency>: GraphAdjacency {
	@usableFromInline typealias ReadFailure = AlgorithmError

	@usableFromInline let base: Base
	@usableFromInline let limits: AlgorithmLimits

	/// Wraps `base`, refusing unusable limits and checking them once before anything is read.
	@inlinable
	init(_ base: Base, limits: AlgorithmLimits) throws(AlgorithmError) {
		self.base = base
		self.limits = try limits.validated()
		if let reason = limits.interruption() { throw reason }
	}

	@inlinable var nodeCount: Int { base.nodeCount }
	@inlinable var isDirected: Bool { base.isDirected }

	@inlinable
	func forEachNeighbour(
		of node: Int, direction: AdjacencyDirection,
		_ body: (_ neighbour: Int, _ weight: Double) -> Bool
	) throws(AlgorithmError) {
		let every = limits.checkEvery
		if node % every == 0, let reason = limits.interruption() { throw reason }
		var seen = 0
		var stopped: AlgorithmError?
		do throws(Base.ReadFailure) {
			try base.forEachNeighbour(of: node, direction: direction) { neighbour, weight in
				seen += 1
				if seen % every == 0, let reason = limits.interruption() {
					stopped = reason
					return false
				}
				return body(neighbour, weight)
			}
		} catch {
			throw Base.algorithmError(from: error)
		}
		if let stopped { throw stopped }
	}

	@inlinable
	func degree(of node: Int, direction: AdjacencyDirection) throws(AlgorithmError) -> (count: Int, weight: Double) {
		if node % limits.checkEvery == 0, let reason = limits.interruption() { throw reason }
		do throws(Base.ReadFailure) {
			return try base.degree(of: node, direction: direction)
		} catch {
			throw Base.algorithmError(from: error)
		}
	}

	@inlinable
	func totalEdgeWeight() throws(AlgorithmError) -> Double {
		do throws(Base.ReadFailure) {
			return try base.totalEdgeWeight()
		} catch {
			throw Base.algorithmError(from: error)
		}
	}
}
