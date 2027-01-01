//
//  GraphAdjacencyTests.swift
//  BusinessMath
//
//  The adjacency protocol, the compressed-row graph, the work limits, and the algorithms over an
//  adjacency checked against values worked by hand (each derivation is in the test's comment).
//

import Foundation
import Testing
@testable import BusinessMath

/// The neighbours of `node`, as the protocol yields them.
private func row<G: GraphAdjacency>(_ graph: G, _ node: Int, _ direction: AdjacencyDirection = .outgoing)
	throws(G.ReadFailure) -> [(Int, Double)]
{
	var out: [(Int, Double)] = []
	try graph.forEachNeighbour(of: node, direction: direction) { neighbour, weight in
		out.append((neighbour, weight))
		return true
	}
	return out
}

private func pairs(_ values: [(Int, Double)]) -> [String] { values.map { "\($0.0):\($0.1)" } }

@Suite("GraphAdjacency: WeightedGraph's conformance")
struct WeightedGraphAdjacencyTests {

	@Test("A WeightedGraph reads as its own adjacency, in its own order, with its own sums")
	func conformance() throws {
		let graph = try WeightedGraph(edges: [("a", "b", 1.5), ("b", "c", 0.25), ("a", "c", 2.0)],
									  isolatedNodes: ["z"])
		#expect(graph.isDirected == false)
		#expect(graph.nodeCount == 4)
		for index in 0..<graph.nodeCount {
			#expect(pairs(row(graph, index)) == pairs(graph.adjacency[index].map { ($0.neighbour, $0.weight) }))
			// Undirected: the direction is ignored.
			#expect(pairs(row(graph, index, .incoming)) == pairs(row(graph, index)))
			let degree = graph.degree(of: index, direction: .outgoing)
			#expect(degree.count == graph.neighbourCount(index))
			#expect(degree.weight.bitPattern == graph.weightedDegree(index).bitPattern)
		}
		#expect(graph.totalEdgeWeight().bitPattern == graph.totalWeight.bitPattern)
	}

	@Test("Returning false from the body stops the walk")
	func stops() {
		let graph = WeightedGraph(unweightedEdges: [("hub", "a"), ("hub", "b"), ("hub", "c")])
		let hub = graph.indexOf["hub"] ?? -1
		var seen = 0
		graph.forEachNeighbour(of: hub, direction: .outgoing) { _, _ in
			seen += 1
			return seen < 2
		}
		#expect(seen == 2)
	}

	@Test("Today's WeightedGraph entries keep their node-keyed results in an async context, without await")
	func overloadsStayPut() async throws {
		let graph = WeightedGraph(unweightedEdges: [("a", "b"), ("b", "c")])
		// These lines compile only if the WeightedGraph overloads win over the adjacency entries.
		let rank: NodeScores<String> = try Centrality.pageRank(graph)
		let between: NodeScores<String> = Centrality.betweenness(graph)
		let split: NodePartition<String> = Community.louvain(graph)
		#expect(rank.scores.count == 3)
		#expect(between.scores.count == 3)
		#expect(split.communities.count == 3)
	}
}

@Suite("CSRGraph")
struct CSRGraphTests {

	@Test("Undirected: duplicates merge by summing, self-loops drop, rows ascend, both ends read the edge")
	func undirected() throws {
		let graph = try CSRGraph(
			nodeCount: 4,
			edges: [(from: 2, to: 0, weight: 1), (from: 0, to: 1, weight: 2), (from: 1, to: 0, weight: 0.5),
					(from: 3, to: 3, weight: 9)],
			directed: false)
		#expect(graph.isDirected == false)
		#expect(graph.edgeCount == 2)
		#expect(pairs(row(graph, 0)) == ["1:2.5", "2:1.0"])
		#expect(pairs(row(graph, 1)) == ["0:2.5"])
		#expect(pairs(row(graph, 2)) == ["0:1.0"])
		#expect(row(graph, 3).isEmpty)
		#expect(graph.degree(of: 0, direction: .outgoing) == (count: 2, weight: 3.5))
		#expect(graph.totalEdgeWeight().isEqual(to: 3.5))   // 2.5 + 1.0, exact
	}

	@Test("Directed: outgoing and incoming rows are separate, each ascending")
	func directed() throws {
		let graph = try CSRGraph(
			nodeCount: 3,
			edges: [(from: 0, to: 2, weight: 1), (from: 0, to: 1, weight: 3), (from: 2, to: 1, weight: 4)],
			directed: true)
		#expect(graph.isDirected)
		#expect(graph.edgeCount == 3)
		#expect(pairs(row(graph, 0, .outgoing)) == ["1:3.0", "2:1.0"])
		#expect(row(graph, 0, .incoming).isEmpty)
		#expect(pairs(row(graph, 1, .incoming)) == ["0:3.0", "2:4.0"])
		#expect(graph.degree(of: 1, direction: .incoming) == (count: 2, weight: 7.0))
		#expect(graph.degree(of: 1, direction: .outgoing) == (count: 0, weight: 0.0))
		#expect(graph.totalEdgeWeight().isEqual(to: 8.0))   // 3 + 1 + 4, exact
	}

	@Test("Refused: a NaN, infinite or negative weight; an endpoint outside the nodes; weights that overflow")
	func refusals() {
		for weight in [Double.nan, .infinity, -1] {
			#expect(throws: AlgorithmError.self) {
				try CSRGraph(nodeCount: 2, edges: [(from: 0, to: 1, weight: weight)], directed: false)
			}
		}
		#expect(throws: AlgorithmError.self) {
			try CSRGraph(nodeCount: 2, edges: [(from: 0, to: 2, weight: 1)], directed: true)
		}
		#expect(throws: AlgorithmError.self) {
			try CSRGraph(nodeCount: 2, edges: [(from: -1, to: 0, weight: 1)], directed: true)
		}
		#expect(throws: AlgorithmError.self) {
			try CSRGraph(nodeCount: 2, edges: [(from: 0, to: 1, weight: .greatestFiniteMagnitude),
											   (from: 1, to: 0, weight: .greatestFiniteMagnitude)], directed: false)
		}
		#expect(throws: AlgorithmError.self) {
			try CSRGraph(nodeCount: -1, edges: [], directed: false)
		}
	}

	@Test("From a WeightedGraph: the same rows, the same sums, to the bit")
	func fromWeighted() throws {
		let source = try WeightedGraph(edges: [("a", "b", 0.1), ("b", "c", 0.2), ("a", "c", 0.3), ("c", "d", 0.7)])
		let graph = try CSRGraph(source)
		#expect(graph.nodeCount == source.nodeCount)
		#expect(graph.edgeCount == source.edgeCount)
		for index in 0..<source.nodeCount {
			#expect(pairs(row(graph, index)) == pairs(row(source, index)))
			#expect(graph.degree(of: index, direction: .outgoing).weight.bitPattern
					== source.weightedDegree(index).bitPattern)
		}
		#expect(graph.totalEdgeWeight().bitPattern == source.totalWeight.bitPattern)
	}

	@Test("From a Graph: directed, weight one, nodes in the Graph's sorted order")
	func fromGraph() throws {
		let source = Graph(adjacency: ["b": ["a", "c"], "c": ["a"]])
		let graph = try CSRGraph(source)
		#expect(graph.isDirected)
		#expect(graph.nodeCount == 3)   // a, b, c
		#expect(pairs(row(graph, 1, .outgoing)) == ["0:1.0", "2:1.0"])
		#expect(pairs(row(graph, 0, .incoming)) == ["1:1.0", "2:1.0"])
	}
}

@Suite("AlgorithmLimits: cancellation and deadlines")
struct AlgorithmLimitsTests {

	static func ring(_ count: Int) throws -> CSRGraph {
		try CSRGraph(nodeCount: count, edges: (0..<count).map { (from: $0, to: ($0 + 1) % count, weight: 1.0) },
					 directed: false)
	}

	@Test("A cancelled task stops with cancelled")
	func cancelled() async throws {
		let graph = try Self.ring(2_000)
		let limits = AlgorithmLimits(checkEvery: 1)
		let outcome = await Task {
			withUnsafeCurrentTask { $0?.cancel() }
			do {
				_ = try await Centrality.pageRank(adjacency: graph, limits: limits)
				return "finished"
			} catch {
				return "\(error)"
			}
		}.value
		#expect(outcome == "\(AlgorithmError.cancelled)")
	}

	@Test("A deadline already past stops with deadlineExceeded, for every algorithm")
	func deadline() async throws {
		let graph = try Self.ring(64)
		let past = AlgorithmLimits(deadline: .now - .seconds(1), checkEvery: 1)
		await #expect(throws: AlgorithmError.deadlineExceeded) { try await Centrality.pageRank(adjacency: graph, limits: past) }
		await #expect(throws: AlgorithmError.deadlineExceeded) { try await Centrality.eigenvector(adjacency: graph, limits: past) }
		await #expect(throws: AlgorithmError.deadlineExceeded) { try await Centrality.degree(adjacency: graph, limits: past) }
		await #expect(throws: AlgorithmError.deadlineExceeded) { try await Centrality.betweenness(adjacency: graph, limits: past) }
		await #expect(throws: AlgorithmError.deadlineExceeded) { try await Centrality.closeness(adjacency: graph, limits: past) }
		await #expect(throws: AlgorithmError.deadlineExceeded) { try await Centrality.harmonic(adjacency: graph, limits: past) }
		await #expect(throws: AlgorithmError.deadlineExceeded) { try await Centrality.clustering(adjacency: graph, limits: past) }
		await #expect(throws: AlgorithmError.deadlineExceeded) { try await Community.louvain(adjacency: graph, limits: past) }
		await #expect(throws: AlgorithmError.deadlineExceeded) {
			try await Community.modularity(adjacency: graph, of: [Int32](repeating: 0, count: 64), limits: past)
		}
		await #expect(throws: AlgorithmError.deadlineExceeded) { try await Community.kCore(adjacency: graph, limits: past) }
		await #expect(throws: AlgorithmError.deadlineExceeded) { try await Community.connectedComponents(adjacency: graph, limits: past) }
		await #expect(throws: AlgorithmError.deadlineExceeded) { try await Brokerage.constraint(adjacency: graph, limits: past) }
	}

	@Test("Unlimited runs to the end; checkEvery below one is refused")
	func unlimited() async throws {
		let graph = try Self.ring(64)
		let run = try await Centrality.pageRank(adjacency: graph)
		#expect(run.scores.count == 64)
		await #expect(throws: AlgorithmError.self) {
			try await Centrality.pageRank(adjacency: graph, limits: AlgorithmLimits(checkEvery: 0))
		}
	}
}

@Suite("Algorithms over an adjacency: values worked by hand")
struct AdjacencyClosedFormTests {

	@Test("PageRank on a directed 3-cycle is 1/3 each: the chain is doubly stochastic")
	func threeCycle() async throws {
		let graph = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 1),
													   (from: 2, to: 0, weight: 1)], directed: true)
		let run = try await Centrality.pageRank(adjacency: graph)
		for score in run.scores { #expect(abs(score - 1.0 / 3.0) < 1e-15) }
		#expect(run.convergence.converged)
	}

	@Test("PageRank on a → b at d = 0.85, dangling mass spread uniformly: 20/57 and 37/57")
	func twoNodes() async throws {
		// x_a = 0.075 + 0.425 x_b and x_b = 0.075 + 0.85 x_a + 0.425 x_b with x_a + x_b = 1
		// give x_a = 20/57 and x_b = 37/57.
		let graph = try CSRGraph(nodeCount: 2, edges: [(from: 0, to: 1, weight: 1)], directed: true)
		let run = try await Centrality.pageRank(adjacency: graph)
		#expect(abs(run.scores[0] - 20.0 / 57.0) < 1e-12)
		#expect(abs(run.scores[1] - 37.0 / 57.0) < 1e-12)
	}

	@Test("Eigenvector on a path of 3 is (1/√2, 1, 1/√2); on a star of 3 leaves the leaves score 1/√3")
	func eigenvector() async throws {
		let path = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 1)],
								directed: false)
		let onPath = try await Centrality.eigenvector(adjacency: path)
		#expect(abs(onPath.scores[0] - 0.5.squareRoot()) < 1e-9)
		#expect(onPath.scores[1] == 1)
		#expect(abs(onPath.scores[2] - 0.5.squareRoot()) < 1e-9)

		let star = try CSRGraph(nodeCount: 4, edges: (1...3).map { (from: 0, to: $0, weight: 1.0) }, directed: false)
		let onStar = try await Centrality.eigenvector(adjacency: star)
		#expect(onStar.scores[0] == 1)
		for leaf in 1...3 { #expect(abs(onStar.scores[leaf] - 1 / 3.0.squareRoot()) < 1e-9) }
	}

	@Test("Eigenvector on a disconnected adjacency is refused, as on a WeightedGraph")
	func eigenvectorDisconnected() async throws {
		let graph = try CSRGraph(nodeCount: 4, edges: [(from: 0, to: 1, weight: 1), (from: 2, to: 3, weight: 1)],
								 directed: false)
		await #expect(throws: AlgorithmError.measure(.disconnectedGraph(components: 2))) {
			try await Centrality.eigenvector(adjacency: graph)
		}
	}

	@Test("Betweenness on a path of 5: 0, 3, 4, 3, 0 raw; divided by (n-1)(n-2)/2 = 6 when normalized")
	func betweenness() async throws {
		let graph = try CSRGraph(nodeCount: 5, edges: (0..<4).map { (from: $0, to: $0 + 1, weight: 1.0) },
								 directed: false)
		#expect(try await Centrality.betweenness(adjacency: graph, normalized: false) == [0, 3, 4, 3, 0])
		let normalized = try await Centrality.betweenness(adjacency: graph)
		for (value, expected) in zip(normalized, [0, 0.5, 4.0 / 6.0, 0.5, 0]) { #expect(abs(value - expected) < 1e-15) }
	}

	@Test("Directed betweenness on a → b → c: b lies on the one path, a to c")
	func directedBetweenness() async throws {
		// Ordered pairs (n-1)(n-2) = 2 when normalized; only (a, c) passes through b.
		let graph = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 1)],
								 directed: true)
		#expect(try await Centrality.betweenness(adjacency: graph, normalized: false) == [0, 1, 0])
		#expect(try await Centrality.betweenness(adjacency: graph) == [0, 0.5, 0])
	}

	@Test("Modularity of two triangles joined by a bridge, split at the bridge: 5/14")
	func modularity() async throws {
		// m = 7; each triangle has 3 internal edges and a degree sum of 7: Q = 2 (3/7 - (7/14)^2) = 5/14.
		let graph = try CSRGraph(
			nodeCount: 6,
			edges: [(0, 1), (1, 2), (0, 2), (3, 4), (4, 5), (3, 5), (2, 3)].map { (from: $0.0, to: $0.1, weight: 1.0) },
			directed: false)
		let q = try await Community.modularity(adjacency: graph, of: [0, 0, 0, 1, 1, 1])
		#expect(abs(q - 5.0 / 14.0) < 1e-15)
		let found = try await Community.louvain(adjacency: graph)
		#expect(found.communities == [0, 0, 0, 1, 1, 1])
		#expect(abs(found.modularity - 5.0 / 14.0) < 1e-15)
	}

	@Test("k-core of a 4-clique with a pendant: 3 for the clique, 1 for the pendant")
	func kCore() async throws {
		var edges: [(from: Int, to: Int, weight: Double)] = []
		for a in 0..<4 { for b in (a + 1)..<4 { edges.append((from: a, to: b, weight: 1)) } }
		edges.append((from: 3, to: 4, weight: 1))
		let graph = try CSRGraph(nodeCount: 5, edges: edges, directed: false)
		#expect(try await Community.kCore(adjacency: graph) == [3, 3, 3, 3, 1])
	}

	@Test("Measures defined on undirected graphs refuse a directed adjacency")
	func directedRefusals() async throws {
		let graph = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1), (from: 1, to: 2, weight: 1)],
								 directed: true)
		await #expect(throws: AlgorithmError.self) { try await Centrality.clustering(adjacency: graph) }
		await #expect(throws: AlgorithmError.self) { try await Community.louvain(adjacency: graph) }
		await #expect(throws: AlgorithmError.self) { try await Community.modularity(adjacency: graph, of: [0, 0, 0]) }
		await #expect(throws: AlgorithmError.self) { try await Community.kCore(adjacency: graph) }
		await #expect(throws: AlgorithmError.self) { try await Brokerage.constraint(adjacency: graph) }
	}

	@Test("Modularity refuses a partition of the wrong length or with a negative community")
	func modularityRefusals() async throws {
		let graph = try CSRGraph(nodeCount: 3, edges: [(from: 0, to: 1, weight: 1)], directed: false)
		await #expect(throws: AlgorithmError.self) { try await Community.modularity(adjacency: graph, of: [0, 0]) }
		await #expect(throws: AlgorithmError.self) { try await Community.modularity(adjacency: graph, of: [0, -1, 0]) }
	}

	@Test("Weak components of a directed adjacency read edges from both ends")
	func weakComponents() async throws {
		let graph = try CSRGraph(nodeCount: 4, edges: [(from: 1, to: 0, weight: 1), (from: 2, to: 3, weight: 1)],
								 directed: true)
		#expect(try await Community.connectedComponents(adjacency: graph) == [0, 0, 1, 1])
	}

	@Test("Directed PageRank over a Graph agrees with Graph.pageRank to its tolerance")
	func graphPageRank() async throws {
		let source = Graph(adjacency: ["a": ["b", "c"], "b": ["c"], "c": ["a"], "d": ["c"]])
		let expected = try #require(source.pageRank())
		let run = try await Centrality.pageRank(adjacency: CSRGraph(source))
		for (offset, node) in source.nodes.enumerated() {
			let want = try #require(expected[node])
			#expect(abs(run.scores[offset] - want) < 1e-10)
		}
	}

	@Test("DiffusionGraph from an adjacency holds what it holds from the WeightedGraph")
	func diffusion() throws {
		let source = try WeightedGraph(edges: [("a", "b", 0.5), ("b", "c", 0.25), ("a", "d", 1)])
		let fromWeighted = DiffusionGraph(source)
		let fromAdjacency = try DiffusionGraph(adjacency: CSRGraph(source))
		#expect(fromAdjacency.offsets == fromWeighted.offsets)
		#expect(fromAdjacency.targets == fromWeighted.targets)
		#expect(fromAdjacency.weights == fromWeighted.weights)
		#expect(fromAdjacency.weightedDegree == fromWeighted.weightedDegree)
		#expect(fromAdjacency.maxWeight == fromWeighted.maxWeight)
	}
}

/// A WeightedGraph that reports twice its total weight: nothing else differs.
private struct DoubledTotal: GraphAdjacency {
	let base: WeightedGraph<String>
	var nodeCount: Int { base.nodeCount }
	var isDirected: Bool { false }
	func forEachNeighbour(of node: Int, direction: AdjacencyDirection, _ body: (Int, Double) -> Bool) {
		base.forEachNeighbour(of: node, direction: direction, body)
	}
	func totalEdgeWeight() -> Double { 2 * base.totalWeight }
}

@Suite("The adjacency's own total weight is what the measures scale by")
struct TotalEdgeWeightContractTests {

	@Test("The eigenvector shift and modularity read totalEdgeWeight(), not a sum of degrees")
	func readsTheTotal() async throws {
		// WeightedGraph.totalWeight is added in dictionary order, so a sum of degrees can differ from
		// it in the last bits; the entries must use the adjacency's figure to keep stored bits.
		let graph = WeightedGraph(unweightedEdges: [("a", "b"), ("b", "c"), ("c", "d"), ("a", "c")])
		let doubled = DoubledTotal(base: graph)
		let plain = try await Centrality.eigenvector(adjacency: graph)
		let shifted = try await Centrality.eigenvector(adjacency: doubled)
		#expect(plain.convergence.iterations != shifted.convergence.iterations
				|| plain.convergence.residual.bitPattern != shifted.convergence.residual.bitPattern)
		let split: [Int32] = [0, 0, 1, 1]
		let q = try await Community.modularity(adjacency: graph, of: split)
		let qDoubled = try await Community.modularity(adjacency: doubled, of: split)
		#expect(q != qDoubled)
	}
}
