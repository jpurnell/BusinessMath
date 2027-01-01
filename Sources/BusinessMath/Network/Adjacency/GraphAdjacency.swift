//
//  GraphAdjacency.swift
//  BusinessMath
//

import Foundation

/// Which way to read a directed adjacency: the edges that leave a node, or the edges that reach it.
///
/// An undirected adjacency ignores it: every edge is read from both ends either way.
public enum AdjacencyDirection: Sendable, Hashable {
	/// The edges whose source is the node.
	case outgoing
	/// The edges whose target is the node.
	case incoming
}

/// A graph the algorithms can read: nodes are `0..<nodeCount`, and each node's neighbours come as
/// `(index, weight)` pairs.
///
/// Every algorithm in `Network` that takes an `adjacency:` argument is written once over this
/// protocol, so the same code answers for a ``WeightedGraph`` of a thousand nodes, a ``CSRGraph``
/// of millions, and any other store that can list a node's neighbours in place, such as a graph
/// database's snapshot, without copying it first.
///
/// ```swift
/// let graph = try CSRGraph(
///     nodeCount: 3,
///     edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 1)],
///     directed: false)
/// var seen: [Int] = []
/// graph.forEachNeighbour(of: 1, direction: .outgoing) { neighbour, _ in
///     seen.append(neighbour)
///     return true
/// }
/// print(seen)   // [0, 2]
/// ```
///
/// ## What a conforming type promises
///
/// - **Order.** A node's neighbours come ascending by index, each once (duplicate edges merged).
///   The algorithms add in the order they are given, so this order is what makes a result the
///   same, to the bit, on every run and on every conforming type that holds the same graph.
/// - **Weights** are finite and not negative. Zero is allowed: a recorded tie that carries no
///   strength. An unweighted graph gives every edge weight one.
/// - **No self-loops.** A tie to oneself is not a tie, as in ``WeightedGraph``.
/// - **Direction.** When ``isDirected`` is `false`, every edge is listed from both ends and the
///   direction argument is ignored.
///
/// ## Failures
///
/// An in-memory graph cannot fail to read, so its ``ReadFailure`` is `Never` and the algorithms
/// run over it without `try`. A store that reads from a file or charges a budget names its own
/// failure, and ``algorithmError(from:)`` says how it is reported as an ``AlgorithmError``.
/// Reading does not throw from inside the walk: a store that fails part-way through a node's
/// neighbours stops the walk and throws after it.
public protocol GraphAdjacency: Sendable {
	/// What reading the adjacency can throw. `Never` for a graph held in memory.
	associatedtype ReadFailure: Error = Never

	/// How many nodes; they are numbered `0..<nodeCount`.
	var nodeCount: Int { get }

	/// Whether each edge is read only from its source (`true`) or from both ends (`false`).
	var isDirected: Bool { get }

	/// Calls `body` with each of `node`'s neighbours in `direction`, ascending by neighbour, with
	/// the edge's weight. Returning `false` from `body` stops the walk.
	///
	/// - Parameters:
	///   - node: A node in `0..<nodeCount`.
	///   - direction: Which edges to read; ignored when the adjacency is undirected.
	///   - body: Receives each neighbour and weight; returns whether to go on.
	func forEachNeighbour(
		of node: Int, direction: AdjacencyDirection,
		_ body: (_ neighbour: Int, _ weight: Double) -> Bool
	) throws(ReadFailure)

	/// How many neighbours `node` has in `direction`, and the sum of their weights added in
	/// neighbour order.
	///
	/// The default visits the neighbours. A type that keeps an offset table answers the count
	/// without visiting, and may keep the sums too, as long as they were added in neighbour order.
	func degree(of node: Int, direction: AdjacencyDirection) throws(ReadFailure) -> (count: Int, weight: Double)

	/// The sum of every edge's weight, each edge counted once.
	///
	/// The default adds each node's outgoing weight in node order (halved when undirected, since
	/// each edge is listed from both ends). A type that already holds the total returns it, so
	/// that measures scaled by it (modularity, the eigenvector shift) keep its bits.
	func totalEdgeWeight() throws(ReadFailure) -> Double

	/// How a read failure is reported by the algorithms' `adjacency:` entries.
	///
	/// The default reports an ``AlgorithmError`` as it is and describes any other failure as
	/// ``AlgorithmError/adjacency(_:)``; a store implements it to say more.
	static func algorithmError(from failure: ReadFailure) -> AlgorithmError
}

extension GraphAdjacency {

	/// Visits the neighbours, counting them and adding their weights in neighbour order.
	@inlinable
	public func degree(of node: Int, direction: AdjacencyDirection) throws(ReadFailure) -> (count: Int, weight: Double) {
		var count = 0
		var weight = 0.0
		try forEachNeighbour(of: node, direction: direction) { _, edgeWeight in
			count += 1
			weight += edgeWeight
			return true
		}
		return (count, weight)
	}

	/// An ``AlgorithmError`` as it is; any other failure as ``AlgorithmError/adjacency(_:)``, described.
	@inlinable
	public static func algorithmError(from failure: ReadFailure) -> AlgorithmError {
		if let error = failure as? AlgorithmError { return error }
		return .adjacency(String(describing: failure))
	}

	/// Adds every node's outgoing weight in node order, halved when each edge is listed twice.
	@inlinable
	public func totalEdgeWeight() throws(ReadFailure) -> Double {
		var total = 0.0
		for node in 0..<nodeCount {
			total += try degree(of: node, direction: .outgoing).weight
		}
		return isDirected ? total : total / 2
	}
}

// MARK: - WeightedGraph

extension WeightedGraph: GraphAdjacency {

	/// Always `false`: a ``WeightedGraph`` is undirected.
	@inlinable
	public var isDirected: Bool { false }

	/// The node's ``adjacency`` row, in its stored order (ascending by neighbour). The direction is
	/// ignored, since the graph is undirected.
	///
	/// ```swift
	/// let graph = WeightedGraph(unweightedEdges: [("a", "b"), ("a", "c")])
	/// graph.forEachNeighbour(of: 0, direction: .outgoing) { neighbour, weight in
	///     print(neighbour, weight)   // 1 1.0, then 2 1.0
	///     return true
	/// }
	/// ```
	@inlinable
	public func forEachNeighbour(
		of node: Int, direction: AdjacencyDirection,
		_ body: (_ neighbour: Int, _ weight: Double) -> Bool
	) {
		guard node >= 0, node < adjacency.count else { return }
		for (neighbour, weight) in adjacency[node] {
			guard body(neighbour, weight) else { return }
		}
	}

	/// The node's ``neighbourCount(_:)`` and ``weightedDegree(_:)``, whatever the direction.
	@inlinable
	public func degree(of node: Int, direction: AdjacencyDirection) -> (count: Int, weight: Double) {
		guard node >= 0, node < adjacency.count else { return (0, 0) }
		return (neighbourCount(node), weightedDegree(node))
	}

	/// The stored ``totalWeight``.
	@inlinable
	public func totalEdgeWeight() -> Double { totalWeight }
}
