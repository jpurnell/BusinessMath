//
//  WeightedCommunity.swift
//  BusinessMath
//

import Foundation

/// Community detection and core decomposition.
public enum Community {

	/// Modularity of a partition — how much better than chance it is.
	///
	/// Deliberately written independently of ``louvain(_:resolution:maxPasses:)``
	/// and sharing no code with it. A search that scores its own results with
	/// its own objective function cannot be checked; scoring them with a
	/// separately written function can.
	///
	/// - Parameters:
	///   - graph: The graph.
	///   - partition: The community assignment to score.
	/// - Returns: Modularity, conventionally between -0.5 and 1. Zero for a graph with no edge weight.
	///
	/// ## What it refuses
	///
	/// The partition must cover exactly the graph's nodes. A node the partition leaves out, or a
	/// node it mentions that the graph does not have, throws
	/// ``GraphMeasureError/partitionDoesNotMatchGraph(missing:unknown:)`` naming each. Before
	/// ADR-009 a missing node was skipped as if it were not in the graph and a foreign one was not
	/// noticed, so a partial partition scored as a whole; the unweighted `Graph.modularity(of:)`
	/// returned `nil` for both. An edgeless graph with a matching partition still scores zero, and
	/// the check comes first, so a wrong partition of one is refused too.
	///
	/// - Throws: ``GraphMeasureError/partitionDoesNotMatchGraph(missing:unknown:)``.
	///
	/// ```swift
	/// let graph = WeightedGraph(unweightedEdges: [("a", "b"), ("c", "d"), ("b", "c")])
	/// let split = NodePartition(["a": 0, "b": 0, "c": 1, "d": 1])
	/// print(try Community.modularity(graph, partition: split))   // 0.1666...
	/// ```
	public static func modularity<Node: Hashable & Comparable & Sendable>(
		_ graph: WeightedGraph<Node>, partition: NodePartition<Node>
	) throws -> Double {
		// Validate before anything else, so an edgeless graph with a wrong partition is refused too.
		var missing: [String] = []
		for node in graph.nodes where partition[node] == nil {
			missing.append(String(describing: node))
		}
		var unknown: [Node] = []
		for node in partition.communities.keys where graph.indexOf[node] == nil {
			unknown.append(node)
		}
		guard missing.isEmpty, unknown.isEmpty else {
			throw GraphMeasureError.partitionDoesNotMatchGraph(
				missing: missing, unknown: unknown.sorted().map { String(describing: $0) })
		}

		// Renumber the partition densely, keeping the ascending order the sums are added in.
		let distinct = Set(graph.nodes.compactMap { partition[$0] }).sorted()
		var rank: [Int: Int] = [:]
		for (offset, community) in distinct.enumerated() { rank[community] = offset }
		let dense = graph.nodes.map { node in partition[node].flatMap { rank[$0] } ?? 0 }
		// An edgeless graph has no structure to be better than chance about: the kernel returns zero.
		return AdjacencyKernels.modularity(
			graph, communities: dense, communityCount: distinct.count, total: graph.totalWeight, resolution: 1)
	}

	/// Louvain community detection.
	///
	/// Greedy modularity optimisation: repeatedly move each node to the
	/// neighbouring community that most improves modularity, then collapse
	/// communities into nodes and repeat.
	///
	/// Node order is fixed rather than shuffled, so the same graph always
	/// yields the same partition. Louvain is order-sensitive, and a metric that
	/// silently returns a different answer each run cannot be compared across
	/// years — which is the whole point of keeping the results.
	///
	/// - Parameters:
	///   - graph: The graph.
	///   - resolution: Above 1 favours smaller communities, below 1 larger.
	///   - maxPasses: Ceiling on collapse rounds. A value below one is treated as one.
	/// - Returns: The partition, every node in exactly one community; communities are numbered
	///   in order of the lowest node they contain. A graph with no edge weight puts every node
	///   in its own community.
	///
	/// ```swift
	/// let graph = WeightedGraph(unweightedEdges: [
	///     ("a", "b"), ("b", "c"), ("a", "c"),
	///     ("x", "y"), ("y", "z"), ("x", "z"),
	///     ("c", "x"),
	/// ])
	/// let partition = Community.louvain(graph)
	/// print(partition.communityCount)   // 2
	/// ```
	public static func louvain<Node: Hashable & Comparable & Sendable>(
		_ graph: WeightedGraph<Node>, resolution: Double = 1.0, maxPasses: Int = 20
	) -> NodePartition<Node> {
		// No edges: every node is its own community, the honest answer rather than one arbitrary
		// lump. Louvain is order-sensitive, so the kernel's visiting order is fixed (see its notes).
		let assignment = AdjacencyKernels.louvain(
			graph, resolution: resolution, maxPasses: maxPasses, total: graph.totalWeight)
		var result: [Node: Int] = [:]
		for (index, node) in graph.nodes.enumerated() { result[node] = assignment[index] }
		return NodePartition(result)
	}

	/// k-core decomposition — the largest `k` for which a node survives
	/// repeatedly peeling away everyone with fewer than `k` neighbours.
	///
	/// **This is the underserved measure.** A low core number means a person's
	/// ties are thin *and* their neighbours' ties are thin — a peripheral
	/// pocket rather than one isolated individual. A low score is evidence of silence
	/// in the records, not evidence of isolation.
	///
	/// Weights are ignored: a node's degree is its number of neighbours, so a zero-weight tie
	/// counts as an edge here (ADR-007).
	///
	/// ```swift
	/// let graph = WeightedGraph(unweightedEdges: [
	///     ("a", "b"), ("b", "c"), ("a", "c"), ("c", "d"),
	/// ])
	/// let cores = Community.kCore(graph)
	/// print(cores["a"] ?? 0)   // 2.0
	/// print(cores["d"] ?? 0)   // 1.0
	/// ```
	///
	/// - Parameter graph: The graph.
	/// - Returns: The core number of every node.
	public static func kCore<Node: Hashable & Comparable & Sendable>(_ graph: WeightedGraph<Node>) -> NodeScores<Node> {
		let core = AdjacencyKernels.kCore(graph)
		var scores: [Node: Double] = [:]
		for (index, node) in graph.nodes.enumerated() {
			scores[node] = Double(core[index])
		}
		return NodeScores(scores)
	}
}

extension Community {

	/// Connected components — which classmates can reach each other at all.
	///
	/// Distinct from Louvain: a community is a *denser* region of a connected
	/// graph, whereas a component is a piece with no path to the rest. Both are
	/// worth knowing, and conflating them is how a hundred people with no
	/// recorded tie end up described as a community.
	///
	/// A zero-weight tie connects its endpoints here (ADR-007).
	///
	/// ```swift
	/// let graph = WeightedGraph(unweightedEdges: [("a", "b")], isolatedNodes: ["x"])
	/// let components = Community.connectedComponents(graph)
	/// print(components.communityCount)   // 2
	/// ```
	///
	/// - Parameter graph: The graph.
	/// - Returns: The component of every node, numbered in order of the lowest node it contains.
	public static func connectedComponents<Node: Hashable & Comparable & Sendable>(_ graph: WeightedGraph<Node>) -> NodePartition<Node> {
		let component = AdjacencyKernels.connectedComponents(graph)
		var result: [Node: Int] = [:]
		for (index, node) in graph.nodes.enumerated() { result[node] = component[index] }
		return NodePartition(result)
	}
}
