//
//  WeightedPaths.swift
//  BusinessMath
//

import Foundation

/// Whether a shortest-path measure is computed from every node or estimated from a sample.
///
/// Betweenness, closeness and harmonic centrality run one breadth-first search per source, so
/// exact answers cost `n` searches. A sample of pivots costs as many searches as there are
/// pivots, with an error that shrinks as the sample grows (Brandes and Pich, 2007).
///
/// ```swift
/// let exact = PivotSampling.exact
/// let sampled = PivotSampling.pivots(256, seed: 42)
/// print(exact != sampled)   // true
/// ```
public enum PivotSampling: Sendable, Hashable {
	/// Every node is a source.
	case exact
	/// `count` sources drawn without replacement by SplitMix64(`seed`). The same seed draws the same
	/// pivots on every run and platform. A `count` at or above the node count is exact.
	case pivots(Int, seed: UInt64)
}

/// Shortest paths where an edge's weight is its length, by Dijkstra's algorithm.
///
/// Unlike betweenness and closeness, which count hops because their weights record strength,
/// these read a weight as a distance: a cost, a time, a length. Weights must not be negative.
///
/// ```swift
/// // a → b (1), b → c (2), a → c (5): the way through b is shorter.
/// let graph = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 2),
///                                                (from: 0, to: 2, weight: 5)], directed: true)
/// let route = try await WeightedPaths.shortestPath(adjacency: graph, from: 0, to: 2)
/// print(route?.path ?? [], route?.length ?? 0)   // [0, 1, 2] 3.0
/// ```
public enum WeightedPaths {

	/// Every node's distance from `source`, and its predecessor on a shortest path.
	///
	/// Ties between paths of equal length go to the smaller predecessor number, so the tree is the
	/// same on every run.
	///
	/// ```swift
	/// let graph = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 2)], directed: true)
	/// let tree = try await WeightedPaths.shortestDistances(adjacency: graph, from: 0)
	/// print(tree.distance)      // [0.0, 2.0, inf]
	/// print(tree.predecessor)   // [-1, 0, -1]
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency; its weights are lengths.
	///   - source: The node to measure from.
	///   - direction: Follow edges forwards (`.outgoing`, distances from `source`) or backwards
	///     (`.incoming`, distances to `source`).
	///   - limits: Deadline and cancellation checks.
	/// - Returns: For each node, its distance (`.infinity` if unreachable) and predecessor (-1 for the
	///   source and for unreachable nodes).
	/// - Throws: ``AlgorithmError/invalidParameter(_:)`` for a source outside the nodes, more nodes than
	///   32-bit numbers hold, or a weight that is negative or not finite; cancellation, the deadline,
	///   or the adjacency's own failure.
	@inlinable
	public static func shortestDistances<G: GraphAdjacency>(
		adjacency graph: G, from source: Int, direction: AdjacencyDirection = .outgoing,
		limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> (distance: [Double], predecessor: [Int32]) {
		guard source >= 0, source < graph.nodeCount else {
			throw AlgorithmError.invalidParameter("source \(source) is not one of the \(graph.nodeCount) nodes")
		}
		guard graph.nodeCount <= Int(Int32.max) else {
			throw AlgorithmError.invalidParameter("\(graph.nodeCount) nodes do not fit a 32-bit predecessor")
		}
		let metered = try MeteredAdjacency(graph, limits: limits)
		let tree = try Dijkstra.run(metered, from: source, direction: direction, stopAt: nil)
		return (tree.distance, tree.predecessor.map { Int32(truncatingIfNeeded: $0) })
	}

	/// A shortest path from `source` to `target`, or `nil` if there is none.
	///
	/// The search stops once `target` is settled. Among paths of equal length, each node's
	/// predecessor is the smallest number, as in ``shortestDistances(adjacency:from:direction:limits:)``.
	///
	/// ```swift
	/// let graph = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 1)],
	///                          directed: false)
	/// let route = try await WeightedPaths.shortestPath(adjacency: graph, from: 2, to: 0)
	/// print(route?.path ?? [])   // [2, 1, 0]
	/// ```
	///
	/// - Parameters:
	///   - graph: The adjacency; its weights are lengths.
	///   - source: Where the path starts.
	///   - target: Where it ends.
	///   - direction: Follow edges forwards or backwards.
	///   - limits: Deadline and cancellation checks.
	/// - Returns: The nodes from `source` to `target` inclusive and the path's length; `[source]` and
	///   zero when they are the same node.
	/// - Throws: As ``shortestDistances(adjacency:from:direction:limits:)``, and for a target outside the nodes.
	@inlinable
	public static func shortestPath<G: GraphAdjacency>(
		adjacency graph: G, from source: Int, to target: Int, direction: AdjacencyDirection = .outgoing,
		limits: AlgorithmLimits = .unlimited
	) async throws(AlgorithmError) -> (path: [Int32], length: Double)? {
		guard source >= 0, source < graph.nodeCount, target >= 0, target < graph.nodeCount else {
			throw AlgorithmError.invalidParameter(
				"the path's ends \(source) and \(target) must both be among the \(graph.nodeCount) nodes")
		}
		guard graph.nodeCount <= Int(Int32.max) else {
			throw AlgorithmError.invalidParameter("\(graph.nodeCount) nodes do not fit a 32-bit path")
		}
		let metered = try MeteredAdjacency(graph, limits: limits)
		let tree = try Dijkstra.run(metered, from: source, direction: direction, stopAt: target)
		guard tree.distance[target].isFinite else { return nil }
		var path = [Int32(truncatingIfNeeded: target)]
		var node = target
		while node != source {
			node = tree.predecessor[node]
			guard node >= 0 else { return nil }
			path.append(Int32(truncatingIfNeeded: node))
		}
		return (path.reversed(), tree.distance[target])
	}
}

/// Dijkstra's algorithm on a binary heap with lazy deletion.
@usableFromInline
enum Dijkstra {

	/// A min-heap of (distance, node), ties broken by the smaller node.
	@usableFromInline
	struct Heap {
		@usableFromInline var items: [(distance: Double, node: Int)] = []

		@inlinable init() {}

		@inlinable var isEmpty: Bool { items.isEmpty }

		@inlinable
		static func less(_ a: (distance: Double, node: Int), _ b: (distance: Double, node: Int)) -> Bool {
			a.distance != b.distance ? a.distance < b.distance : a.node < b.node
		}

		@inlinable
		mutating func push(_ item: (distance: Double, node: Int)) {
			items.append(item)
			var child = items.count - 1
			while child > 0 {
				let parent = (child - 1) / 2
				guard Self.less(items[child], items[parent]) else { break }
				items.swapAt(child, parent)
				child = parent
			}
		}

		@inlinable
		mutating func pop() -> (distance: Double, node: Int)? {
			guard let top = items.first else { return nil }
			let last = items.removeLast()
			guard !items.isEmpty else { return top }
			items[0] = last
			var parent = 0
			// Sift down while the node has a child; stop once it is no larger than its children.
			while 2 * parent + 1 < items.count {
				let left = 2 * parent + 1
				let right = left + 1
				var smallest = parent
				if left < items.count && Self.less(items[left], items[smallest]) { smallest = left }
				if right < items.count && Self.less(items[right], items[smallest]) { smallest = right }
				guard smallest != parent else { break }
				items.swapAt(parent, smallest)
				parent = smallest
			}
			return top
		}
	}

	/// Distances and predecessors from `source`; stops early once `stopAt` is settled.
	@inlinable
	static func run<Base: GraphAdjacency>(
		_ graph: MeteredAdjacency<Base>, from source: Int, direction: AdjacencyDirection, stopAt target: Int?
	) throws(AlgorithmError) -> (distance: [Double], predecessor: [Int]) {
		let count = graph.nodeCount
		var distance = [Double](repeating: .infinity, count: count)
		var predecessor = [Int](repeating: -1, count: count)
		var settled = [Bool](repeating: false, count: count)
		var heap = Heap()
		distance[source] = 0
		heap.push((0, source))
		var refused: AlgorithmError?
		// With an early stop, nodes at the target's own distance are still settled (they matter only
		// through zero-length edges, which can offer the target a smaller predecessor at equal length).
		var stopDistance = Double.infinity
		while let (reached, node) = heap.pop() {
			guard reached <= stopDistance else { break }
			guard !settled[node], reached == distance[node] else { continue }
			settled[node] = true
			if node == target { stopDistance = reached }
			try graph.forEachNeighbour(of: node, direction: direction) { neighbour, weight in
				guard weight.isFinite, weight >= 0 else {
					refused = .invalidParameter(
						"edge \(node) – \(neighbour) has length \(weight); Dijkstra needs finite lengths that are not negative")
					return false
				}
				let candidate = reached + weight
				if !settled[neighbour] && candidate < distance[neighbour] {
					distance[neighbour] = candidate
					predecessor[neighbour] = node
					heap.push((candidate, neighbour))
				} else if candidate == distance[neighbour] && node < predecessor[neighbour] {
					predecessor[neighbour] = node
				}
				return true
			}
			if let refused { throw refused }
		}
		return (distance, predecessor)
	}
}
