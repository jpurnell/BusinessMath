//
//  AdjacencyAgreementTests.swift
//  BusinessMath
//
//  Every algorithm's adjacency entry, run on a WeightedGraph and on a CSRGraph built from it, gives
//  the same bits as the WeightedGraph entry that stored metric records were made with, on every
//  fixture of the golden measures. The golden measures pin the WeightedGraph entries to
//  SwiftGraphMetrics; this pins the adjacency entries to them.
//
//  Each helper returns the comparisons that failed, by name, so a failure says which measure
//  drifted and the test asserts that there are none.
//

import Foundation
import Testing
@testable import BusinessMath

private func bits(_ values: [Double]) -> [UInt64] { values.map(\.bitPattern) }

/// A node the scores omit reads as UInt64.max, which no Double's bits in these fixtures equal.
private func bits<Node>(_ scores: NodeScores<Node>, _ nodes: [Node]) -> [UInt64] {
	nodes.map { scores[$0].map(\.bitPattern) ?? UInt64.max }
}

private func bits(_ values: [Double?]) -> [UInt64] { values.map { $0.map(\.bitPattern) ?? UInt64.max } }

/// The partition's community numbers in node order; a node it leaves out reads as Int32.min.
private func numbers<Node>(_ partition: NodePartition<Node>, _ nodes: [Node]) -> [Int32] {
	nodes.map { partition[$0].map { Int32($0) } ?? Int32.min }
}

@Suite("Adjacency entries agree with the WeightedGraph entries, to the bit")
struct AdjacencyAgreementTests {

	static let names = GoldenMeasureData.cases.map(\.name)

	static func graph(_ name: String) throws -> WeightedGraph<String> {
		let golden = try #require(GoldenMeasureData.cases.first { $0.name == name })
		return try WeightedGraph(edges: golden.edges, isolatedNodes: golden.isolated)
	}

	@Test("Centrality", arguments: names)
	func centrality(_ name: String) async throws {
		let graph = try Self.graph(name)
		let overGraph = try await centralityMismatches(graph, against: graph)
		let overCSR = try await centralityMismatches(CSRGraph(graph), against: graph)
		#expect(overGraph.isEmpty, "\(name), over the WeightedGraph: \(overGraph)")
		#expect(overCSR.isEmpty, "\(name), over a CSRGraph: \(overCSR)")
	}

	@Test("Community", arguments: names)
	func community(_ name: String) async throws {
		let graph = try Self.graph(name)
		let overGraph = try await communityMismatches(graph, against: graph)
		let overCSR = try await communityMismatches(CSRGraph(graph), against: graph)
		#expect(overGraph.isEmpty, "\(name), over the WeightedGraph: \(overGraph)")
		#expect(overCSR.isEmpty, "\(name), over a CSRGraph: \(overCSR)")
	}

	private func centralityMismatches<G: GraphAdjacency>(
		_ adjacency: G, against graph: WeightedGraph<String>
	) async throws -> [String] {
		let nodes = graph.nodes
		var failed: [String] = []
		func compare(_ label: String, _ new: [UInt64], _ old: [UInt64]) { if new != old { failed.append(label) } }

		compare("degree", bits(try await Centrality.degree(adjacency: adjacency)), bits(Centrality.degree(graph), nodes))
		compare("betweenness", bits(try await Centrality.betweenness(adjacency: adjacency)),
				bits(Centrality.betweenness(graph), nodes))
		compare("betweenness raw", bits(try await Centrality.betweenness(adjacency: adjacency, normalized: false)),
				bits(Centrality.betweenness(graph, normalized: false), nodes))
		compare("closeness", bits(try await Centrality.closeness(adjacency: adjacency)), bits(Centrality.closeness(graph), nodes))
		compare("harmonic", bits(try await Centrality.harmonic(adjacency: adjacency)), bits(Centrality.harmonic(graph), nodes))
		compare("clustering", bits(try await Centrality.clustering(adjacency: adjacency)), bits(Centrality.clustering(graph), nodes))
		compare("constraint", bits(try await Brokerage.constraint(adjacency: adjacency)), bits(Brokerage.constraint(graph), nodes))

		for (damping, tolerance) in [(0.85, 1e-12), (0.5, 1e-3), (0.99, 1e-12)] {
			let label = "pageRank d=\(damping) tol=\(tolerance)"
			let old = try Centrality.pageRankConvergence(graph, damping: damping, tolerance: tolerance)
			let new = try await Centrality.pageRank(adjacency: adjacency, damping: damping, tolerance: tolerance)
			compare(label, bits(new.scores), bits(old.scores, nodes))
			compare(label + " report",
					[UInt64(new.convergence.iterations), new.convergence.converged ? 1 : 0, new.convergence.residual.bitPattern],
					[UInt64(old.iterations), old.converged ? 1 : 0, old.residual.bitPattern])
		}

		for (ceiling, tolerance) in [(200, 1e-10), (5, 1e-10), (200, 1e-3)] {
			let label = "eigenvector ceiling=\(ceiling) tol=\(tolerance)"
			let old: (iterations: Int, converged: Bool, residual: Double, scores: NodeScores<String>)
			do {
				old = try Centrality.eigenvectorConvergence(graph, maxIterations: ceiling, tolerance: tolerance)
			} catch let refusal as GraphMeasureError {
				do {
					_ = try await Centrality.eigenvector(adjacency: adjacency, maxIterations: ceiling, tolerance: tolerance)
					failed.append(label + ": answered where the WeightedGraph entry refused")
				} catch {
					if error != .measure(refusal) { failed.append(label + ": refused with \(error), not \(refusal)") }
				}
				continue
			}
			let new = try await Centrality.eigenvector(adjacency: adjacency, maxIterations: ceiling, tolerance: tolerance)
			compare(label, bits(new.scores), bits(old.scores, nodes))
			compare(label + " report",
					[UInt64(new.convergence.iterations), new.convergence.converged ? 1 : 0, new.convergence.residual.bitPattern],
					[UInt64(old.iterations), old.converged ? 1 : 0, old.residual.bitPattern])
		}
		return failed
	}

	private func communityMismatches<G: GraphAdjacency>(
		_ adjacency: G, against graph: WeightedGraph<String>
	) async throws -> [String] {
		let nodes = graph.nodes
		var failed: [String] = []
		if try await Community.connectedComponents(adjacency: adjacency)
			!= numbers(Community.connectedComponents(graph), nodes) { failed.append("components") }
		let cores = Community.kCore(graph)
		if try await Community.kCore(adjacency: adjacency) != nodes.map({ cores[$0].map { Int32($0) } ?? Int32.min }) {
			failed.append("k-core")
		}
		for resolution in [1.0, 0.5, 2.0] {
			let old = Community.louvain(graph, resolution: resolution)
			let new = try await Community.louvain(adjacency: adjacency, resolution: resolution)
			if new.communities != numbers(old, nodes) { failed.append("louvain γ=\(resolution)") }
			let oldQ = try Community.modularity(graph, partition: old)
			// The stored modularity is at resolution 1, whatever the search's resolution.
			let newQ = try await Community.modularity(adjacency: adjacency, of: new.communities)
			if newQ.bitPattern != oldQ.bitPattern { failed.append("modularity of louvain γ=\(resolution)") }
			if resolution == 1, new.modularity.bitPattern != oldQ.bitPattern { failed.append("louvain's own modularity") }
		}
		return failed
	}
}
