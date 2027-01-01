//
//  CSRGraph.swift
//  BusinessMath
//

import Foundation

/// A graph in compressed-sparse-row form, built once and read by every `adjacency:` algorithm.
///
/// Each node's neighbours sit in one contiguous run of a shared array, ascending, with their
/// weights beside them and each node's strength (its total weight) kept, so a degree costs
/// nothing. A directed graph keeps a second copy of the rows, reversed, for the incoming
/// direction. Nodes are numbered `0..<nodeCount`; neighbour numbers are stored in 32 bits, so a
/// graph has at most 2,147,483,647 nodes.
///
/// ```swift
/// let graph = try CSRGraph(
///     nodeCount: 3,
///     edges: [(from: 0, to: 1, weight: 2), (from: 1, to: 2, weight: 1)],
///     directed: true)
/// print(graph.edgeCount)                                  // 2
/// print(graph.degree(of: 1, direction: .incoming))        // (count: 1, weight: 2.0)
/// ```
///
/// ## What building does to the edges
///
/// The same rules as ``WeightedGraph``: a weight must be finite and not negative (zero is a
/// recorded tie that carries no strength); duplicate edges are merged by adding their weights in
/// the order given; self-loops are dropped, because a tie to oneself is not a tie. Sums that
/// overflow are refused.
public struct CSRGraph: GraphAdjacency, Sendable {

	/// One direction's rows.
	@usableFromInline
	struct Rows: Sendable {
		/// `offsets[i]..<offsets[i + 1]` indexes node `i`'s run; `nodeCount + 1` entries.
		@usableFromInline let offsets: [Int]
		@usableFromInline let neighbours: [Int32]
		@usableFromInline let weights: [Double]
		/// Each node's weights added in neighbour order.
		@usableFromInline let strengths: [Double]

		@inlinable
		init(offsets: [Int], neighbours: [Int32], weights: [Double], strengths: [Double]) {
			self.offsets = offsets
			self.neighbours = neighbours
			self.weights = weights
			self.strengths = strengths
		}

		static let empty = Rows(offsets: [0], neighbours: [], weights: [], strengths: [])
	}

	/// How many nodes.
	public let nodeCount: Int

	/// Whether edges are read only from their source.
	public let isDirected: Bool

	/// How many distinct edges after merging, an undirected edge counted once.
	public let edgeCount: Int

	@usableFromInline let outgoing: Rows
	@usableFromInline let incoming: Rows
	@usableFromInline let total: Double

	/// The largest node count the 32-bit neighbour numbers allow.
	public static let maximumNodeCount = Int(Int32.max)

	/// Builds a graph from edges between node numbers.
	///
	/// - Parameters:
	///   - nodeCount: How many nodes; an edge's ends must lie in `0..<nodeCount`. Nodes no edge
	///     mentions are isolated.
	///   - edges: `(from, to, weight)`; for an undirected graph the order of the ends does not matter.
	///   - directed: Whether each edge is read only from `from`.
	/// - Throws: ``AlgorithmError/invalidParameter(_:)`` for a negative or too large `nodeCount`,
	///   an end outside the nodes, a weight that is `NaN`, infinite or negative, or weights whose
	///   sums overflow.
	public init(nodeCount: Int, edges: [(from: Int, to: Int, weight: Double)], directed: Bool) throws(AlgorithmError) {
		try Self.checkNodeCount(nodeCount)
		var forward: [(from: Int, to: Int, weight: Double)] = []
		forward.reserveCapacity(directed ? edges.count : edges.count * 2)
		for edge in edges {
			guard edge.from >= 0, edge.from < nodeCount, edge.to >= 0, edge.to < nodeCount else {
				throw AlgorithmError.invalidParameter(
					"edge \(edge.from) → \(edge.to) has an end outside the \(nodeCount) nodes")
			}
			guard edge.weight.isFinite, edge.weight >= 0 else {
				throw AlgorithmError.invalidParameter(
					"edge \(edge.from) → \(edge.to) has weight \(edge.weight); weights must be finite and not negative")
			}
			guard edge.from != edge.to else { continue }
			forward.append(edge)
			if !directed { forward.append((from: edge.to, to: edge.from, weight: edge.weight)) }
		}
		let out = try Self.rows(nodeCount: nodeCount, entries: forward)
		let into = directed
			? try Self.rows(nodeCount: nodeCount, entries: forward.map { (from: $0.to, to: $0.from, weight: $0.weight) })
			: out
		var sum = 0.0
		for strength in out.strengths { sum += strength }
		let total = directed ? sum : sum / 2
		guard total.isFinite else {
			throw AlgorithmError.invalidParameter("the edge weights sum past the largest finite number")
		}
		self.nodeCount = nodeCount
		self.isDirected = directed
		self.edgeCount = directed ? out.neighbours.count : out.neighbours.count / 2
		self.outgoing = out
		self.incoming = into
		self.total = total
	}

	/// The same rows as a ``WeightedGraph``, with its degrees and its total weight to the bit.
	///
	/// - Throws: ``AlgorithmError/invalidParameter(_:)`` if the graph has more than
	///   ``maximumNodeCount`` nodes.
	public init<Node: Hashable & Comparable & Sendable>(_ graph: WeightedGraph<Node>) throws(AlgorithmError) {
		try Self.checkNodeCount(graph.nodeCount)
		var offsets = [Int](repeating: 0, count: graph.nodeCount + 1)
		var neighbours: [Int32] = []
		var weights: [Double] = []
		var strengths: [Double] = []
		neighbours.reserveCapacity(graph.edgeCount * 2)
		weights.reserveCapacity(graph.edgeCount * 2)
		strengths.reserveCapacity(graph.nodeCount)
		for node in 0..<graph.nodeCount {
			for (neighbour, weight) in graph.adjacency[node] {
				neighbours.append(Int32(truncatingIfNeeded: neighbour))
				weights.append(weight)
			}
			offsets[node + 1] = neighbours.count
			strengths.append(graph.weightedDegree(node))
		}
		let rows = Rows(offsets: offsets, neighbours: neighbours, weights: weights, strengths: strengths)
		self.nodeCount = graph.nodeCount
		self.isDirected = false
		self.edgeCount = graph.edgeCount
		self.outgoing = rows
		self.incoming = rows
		self.total = graph.totalWeight
	}

	/// A directed ``Graph``, every edge weighing one, its nodes numbered in ``Graph/nodes`` order.
	///
	/// ```swift
	/// let graph = try CSRGraph(Graph(adjacency: ["a": ["b"], "b": ["c"]]))
	/// print(graph.isDirected, graph.edgeCount)   // true 2
	/// ```
	///
	/// - Throws: ``AlgorithmError/invalidParameter(_:)`` if the graph has more than
	///   ``maximumNodeCount`` nodes.
	public init<Node: Hashable & Comparable & Sendable>(_ graph: Graph<Node>) throws(AlgorithmError) {
		try Self.checkNodeCount(graph.nodeCount)
		var position: [Node: Int] = [:]
		position.reserveCapacity(graph.nodeCount)
		for (offset, node) in graph.nodes.enumerated() { position[node] = offset }
		var edges: [(from: Int, to: Int, weight: Double)] = []
		for (offset, node) in graph.nodes.enumerated() {
			for target in graph.neighbors(of: node) {
				guard let to = position[target] else { continue }
				edges.append((from: offset, to: to, weight: 1))
			}
		}
		try self.init(nodeCount: graph.nodeCount, edges: edges, directed: true)
	}

	/// Calls `body` with each neighbour in `direction` (ignored when undirected), ascending.
	@inlinable
	public func forEachNeighbour(
		of node: Int, direction: AdjacencyDirection,
		_ body: (_ neighbour: Int, _ weight: Double) -> Bool
	) {
		guard node >= 0, node < nodeCount else { return }
		let rows = direction == .incoming ? incoming : outgoing
		for slot in rows.offsets[node]..<rows.offsets[node + 1] {
			guard body(Int(rows.neighbours[slot]), rows.weights[slot]) else { return }
		}
	}

	/// The count from the offset table and the strength kept at build, without visiting.
	@inlinable
	public func degree(of node: Int, direction: AdjacencyDirection) -> (count: Int, weight: Double) {
		guard node >= 0, node < nodeCount else { return (0, 0) }
		let rows = direction == .incoming ? incoming : outgoing
		return (rows.offsets[node + 1] - rows.offsets[node], rows.strengths[node])
	}

	/// The total kept at build: the ``WeightedGraph``'s own when built from one.
	@inlinable
	public func totalEdgeWeight() -> Double { total }

	// MARK: - Building

	private static func checkNodeCount(_ count: Int) throws(AlgorithmError) {
		guard count >= 0, count <= maximumNodeCount else {
			throw AlgorithmError.invalidParameter(
				"a CSRGraph holds 0 to \(maximumNodeCount) nodes, not \(count)")
		}
	}

	/// Groups directed entries by source, sorts each run by target (keeping the given order among
	/// equal targets) and merges duplicates by adding their weights in that order.
	private static func rows(
		nodeCount: Int, entries: [(from: Int, to: Int, weight: Double)]
	) throws(AlgorithmError) -> Rows {
		guard nodeCount > 0 else { return .empty }
		var starts = [Int](repeating: 0, count: nodeCount + 1)
		for entry in entries { starts[entry.from + 1] += 1 }
		for node in 0..<nodeCount { starts[node + 1] += starts[node] }
		var fill = starts
		var order = [Int](repeating: 0, count: entries.count)
		for (index, entry) in entries.enumerated() {
			order[fill[entry.from]] = index
			fill[entry.from] += 1
		}

		var offsets = [Int](repeating: 0, count: nodeCount + 1)
		var neighbours: [Int32] = []
		var weights: [Double] = []
		var strengths = [Double](repeating: 0, count: nodeCount)
		neighbours.reserveCapacity(entries.count)
		weights.reserveCapacity(entries.count)
		for node in 0..<nodeCount {
			// Sorting the entry numbers by (target, entry number) keeps the given order among equal targets.
			let run = order[starts[node]..<starts[node + 1]].sorted {
				let left = entries[$0].to, right = entries[$1].to
				return left != right ? left < right : $0 < $1
			}
			var strength = 0.0
			var previous = -1
			for index in run {
				let entry = entries[index]
				if entry.to == previous, let last = weights.indices.last {
					weights[last] += entry.weight
				} else {
					neighbours.append(Int32(truncatingIfNeeded: entry.to))
					// Started from zero, as WeightedGraph's merge starts, so a -0.0 weight sums alike.
					weights.append(0 + entry.weight)
					previous = entry.to
				}
			}
			for slot in offsets[node]..<neighbours.count {
				guard weights[slot].isFinite else {
					throw AlgorithmError.invalidParameter("the edge weights sum past the largest finite number")
				}
				strength += weights[slot]
			}
			guard strength.isFinite else {
				throw AlgorithmError.invalidParameter("the edge weights sum past the largest finite number")
			}
			strengths[node] = strength
			offsets[node + 1] = neighbours.count
		}
		return Rows(offsets: offsets, neighbours: neighbours, weights: weights, strengths: strengths)
	}
}
