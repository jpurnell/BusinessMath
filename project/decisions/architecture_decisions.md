# Architecture Decisions — BusinessMath

This project's own decision log, extracted from the v1
`development-guidelines/rules/architecture_decisions.md` during the v2 migration.
The format is documented in `development-guidelines/rules/architecture_decisions.md`.


---

```yaml
id: ADR-001
date: 2026-09-04
status: accepted
category: api
title: Inverse transform is the distribution contract; other samplers are opt-outs
context: |
  DistributionRandom requires only next(). That is enough to run a simulation and not
  enough for anything else: a distribution cannot be checked against a reference CDF,
  cannot be inverted for an Excel-facing quantile, and cannot be handed a chosen point
  in the unit interval. The last of these blocks quasi-random sampling entirely, since
  a point set must be able to ask "what value sits at this coordinate".
decision: |
  ContinuousDistribution and DiscreteDistribution add cdf and quantile, and supply
  next(using:) by inverse transform. A conformer may override the sampler; doing so does
  NOT forfeit quasi-random eligibility, because the quasi-random path calls quantile
  directly and never consults next(using:).
rationale: |
  - The test template, the Excel quantile and the sampling seam are one requirement.
  - Eligibility becomes a compile-time property (does it conform?) rather than a
    convention (did it override a method?), so an unrelated refactor cannot break it.
  - Existing samplers keep their streams: DistributionNormal stays on Box-Muller and
    DistributionGamma on Marsaglia-Tsang rejection, and both remain eligible.
consequences: |
  Positive: 33 planned distributions are written against one contract and verified by one
  battery. Retrofitting the existing fifteen exposed four numerical defects.
  Negative: two new public protocols to support. Twelve of the fifteen needed new
  mathematics rather than a declaration, which was more work than the audit first
  suggested.
alternatives_rejected:
  - "Free functions only, no protocol: no seam for the point sets, and no generic battery."
  - "Put cdf/quantile on DistributionRandom: source-breaking for every conformer, and a
     lie for any distribution defined only by a sampling procedure."
  - "Generalise RandomNumberGenerator to a low-discrepancy source: silently wrong.
     Feeding successive Sobol coordinates to Box-Muller pairs dimension j with j+1 and
     destroys the equidistribution while producing numbers that look fine."
affected_files:
  - Sources/BusinessMath/Simulation/ContinuousDistribution.swift
  - Sources/BusinessMath/Simulation/DiscreteDistribution.swift
supersedes: null
amends: null
superseded_by: null
```

```yaml
id: ADR-002
date: 2026-09-04
status: accepted
category: architecture
title: Sobol uses Joe & Kuo (2008) direction numbers, vendored and capped at 256 dimensions
context: |
  Sobol sequences are not unique. Implementations differ by their primitive polynomials
  and initial direction numbers, and two that disagree produce entirely different point
  sets while both being valid. A sequence whose table is unstated cannot be reproduced
  against another tool, which is most of the reason to use a low-discrepancy sequence.
decision: |
  Vendor Joe & Kuo's new-joe-kuo-6.21201 as generated Swift source, capped at 256
  dimensions, generated from SciPy's bundled copy of the same table. State the choice in
  the type's documentation. Throw above the cap rather than reducing the dimension.
  Keep the origin: the half-cell offset every coordinate carries lifts it off zero, and
  skipping it would break the balance property over 2^m points.
rationale: |
  - Agreement with scipy.stats.qmc.Sobol becomes checkable, and is checked, against 1,984
    fixture cases.
  - Generated rather than typed: 256 polynomials and 4,608 direction numbers are not
    transcribed correctly by hand, and one wrong entry gives a sequence that still looks
    random.
  - A silently reduced dimension would answer a different question convincingly.
consequences: |
  Positive: reproducible against any tool using the same table. Roughly 20 KB of
  generated source.
  Negative: raising the cap means regenerating a file. The generator needs SciPy, though
  only at authoring time — CI never runs it.
alternatives_rejected:
  - "Vendor all 21,201 dimensions: megabytes of source for dimensions no financial model
     reaches."
  - "Compute direction numbers from first principles: the initial values are tabulated
     search results, not derivable."
  - "Skip the origin as SciPy advises: the offset already removes the infinity that
     advice exists for, and skipping costs the balance property."
affected_files:
  - Sources/BusinessMath/Simulation/Sampling/SobolSequence.swift
  - Sources/BusinessMath/Simulation/Sampling/SobolDirectionNumbers.swift
  - Scripts/reference-fixtures/generate_sobol_directions.py
supersedes: null
amends: null
superseded_by: null
```

```yaml
id: ADR-003
date: 2026-09-04
status: accepted
category: performance
title: Discrete sampling keeps two implementations, selected by sampling path
context: |
  Sampling an explicit pmf by inverting its CDF costs a search. Vose's alias method makes
  it O(1), and the obvious move is to use it everywhere.
decision: |
  The alias table serves the pseudo-random path through next(using:). The quasi-random
  path uses a monotone binary search through quantile(_:). Both are implemented; neither
  is used on the other's path.
rationale: |
  - The alias method is not monotone in its uniform: it maps the unit interval through a
    permuted table, so nearby uniforms land on distant outcomes.
  - The entire benefit of a stratified or low-discrepancy uniform is that a monotone
    transform carries the stratification through to the sample. Pushed through an alias
    table, the distribution is still correct and the variance reduction is gone — you pay
    for Sobol and receive pseudo-random convergence, with nothing in the output saying so.
  - O(log n) on a 1,000-outcome pmf is ten comparisons, which is not worth trading
    correctness for.
consequences: |
  Positive: O(1) on the default path, which is the common case, and correct convergence on
  the quasi-random one.
  Negative: two code paths per discrete distribution, and a rule a future contributor
  could break by "simplifying" quantile to use the table.
alternatives_rejected:
  - "Alias everywhere: silently forfeits the variance reduction under QMC."
  - "Binary search everywhere: pays O(log n) on the path where it buys nothing."
affected_files:
  - Sources/BusinessMath/Simulation/AliasTable.swift
  - Sources/BusinessMath/Simulation/DiscreteDistribution.swift
supersedes: null
amends: null
superseded_by: null
```

```yaml
id: ADR-004
date: 2026-09-04
status: accepted
category: testing
title: Reference fixtures are generated once, committed, and version-pinned
context: |
  Twenty-four of the planned distributions name scipy.stats as their authority, as do the
  quasi-random point sets. Generating those values ad hoc, per distribution, is how a
  parameterisation error becomes a passing test.
decision: |
  A committed generator script (Scripts/reference-fixtures/) produces JSON fixtures into
  the test bundle, with a MANIFEST recording the SciPy and NumPy versions and a sha256 per
  fixture. CI never executes Python. Parameter conversions are recorded as data inside the
  fixture. Every fixture with an independent authority also gets a spot-check against it.
rationale: |
  - A Swift suite that needs a working SciPy goes red for reasons unrelated to the library.
  - Distribution parameterisations change between SciPy releases — `reciprocal` became
    `loguniform` — and a version mismatch should be readable in a file, not debugged
    through a tolerance.
  - Writing a conversion in both the generator and the Swift implementation risks getting
    it wrong in the same direction twice, which is a green test and a wrong library.
    Recording it as data makes it reviewable in the diff.
consequences: |
  Positive: 2,680 reference cases with stated provenance. The convention extends to every
  remaining row of the coverage work list.
  Negative: regenerating requires a pinned Python environment; the test target gained a
  resources clause it did not have before.
alternatives_rejected:
  - "Call SciPy from the test suite: makes CI depend on a Python toolchain."
  - "Type expected values by hand: unreviewable, and the errors are invisible."
affected_files:
  - Scripts/reference-fixtures/
  - Tests/BusinessMathTests/Fixtures/
  - Tests/BusinessMathTests/Support/ReferenceFixture.swift
supersedes: null
amends: null
superseded_by: null
```

```yaml
id: ADR-005
date: 2026-09-04
status: accepted
category: architecture
title: Constants are derived where they can be derived, and deleted where they cannot
context: |
  Both special-function inverses opened with a textbook initial estimate — Wilson-Hilferty
  over a rational fit to the normal quantile, and Abramowitz & Stegun 26.5.22 — carrying
  nine decimal coefficients between them. Those are curve-fit output with nothing behind
  them, in a library whose other constants all have derivations.
decision: |
  A fitted constant whose only job is to seed a bracketed root-finder is deleted, and the
  bracket starts from a quantity the problem supplies — the distribution's mean. Format
  constants come from the format (a random draw's shift is
  UInt64.bitWidth - (significandBitCount + 1); its scale is ulpOfOne/2; iteration caps are
  the exponent range plus the significand width). A statistical critical value in a test is
  computed and then checked against the published table, so the table validates the
  derivation rather than substituting for it.
rationale: |
  - The fitted estimates bought a few iterations and cost several numbers no reader can
    check. All 344 SciPy reference cases still pass without them.
  - Derived format constants make the same code correct for Float.
  - A derived critical value can be asked for a different significance level; a quoted one
    requires another table.
consequences: |
  Positive: no unexplainable numbers in the new code. The Kolmogorov and chi-square
  derivations reproduce the published tables (1.22, 1.36, 1.52, 1.63, 1.95; 6.635 through
  50.892), which is itself a test.
  Negative: the root-finders take a few more iterations from a worse start.
  Exception: where a fitted constant IS the algorithm rather than a disposable guess —
  Acklam's minimax coefficients in inverseNormalCDF, Burley's scrambling multipliers — it
  stays, with its source named.
alternatives_rejected:
  - "Name the fitted coefficients and keep them: a named magic number is still one."
  - "Quote the statistical tables: unadjustable, and uncheckable by a reader."
affected_files:
  - Sources/BusinessMath/Statistics/SpecialFunctions/
  - Sources/BusinessMath/Simulation/ContinuousDistribution.swift
  - Tests/BusinessMathTests/Support/DistributionConformance.swift
supersedes: null
amends: null
superseded_by: null
```

```yaml
id: ADR-006
date: 2026-11-12
status: accepted
category: architecture
title: Weighted graphs and graph measures live in Network/
context: |
  The ClassGraph app carries its own MIT-licensed package (SwiftGraphMetrics) that duplicates
  part of Network/ and adds a validated undirected weighted graph, weighted measures, Burt's
  constraint, diffusion, p-median siting and a metric record layer. The NetworkAnalysis plan
  (section 8) already said graph algorithms belong in BusinessMath; the duplication was an
  oversight. The owner decided on 2026-11-12 that the code moves under BusinessMath's licence
  and that ClassGraph may depend on the full package.
decision: |
  WeightedGraph<Node> is a new type beside Graph in Sources/BusinessMath/Network/Weighted/.
  Graph is not modified. Weights stay Double so stored records reproduce bit for bit. Public
  type and member names, metric identifiers, metric versions and the Codable shape of every
  record are preserved from the prior package, so later steps and the ClassGraph cutover are
  source-compatible. Weights are validated once, at construction (NaN, infinite and negative
  are refused; sums that overflow are refused; zero is legal). Behaviour the prior package
  changed silently is changed here only by explicit metric-version bumps, each with its own
  test and ADR note. The 19 proposed type names were checked for collisions by grep on
  2026-11-12 and none collides; if one does later, the fallback is a caseless namespace
  (Network.Centrality), decided here rather than ad hoc. Test support moves to Tests/TestSupport.
rationale: |
  - One implementation of each measure to keep correct, under this repository's gate.
  - Additive: no existing public API changes, so adoption is incremental.
  - Index-based adjacency keeps the inner loops fast; a protocol over both graph types would
    put dispatch in them.
consequences: |
  Positive: the duplicate package can be retired; weighted ties are representable.
  Negative: a larger module; two graph types with partly duplicated algorithms until a shared
  protocol is justified. WeightedGraph<T: Real> later would be source-breaking (recorded
  trade-off). Nothing here has been built on Linux CI at the time of writing.
alternatives_rejected:
  - "Add weights and an isDirected flag to Graph: changes a public struct used by DependencyGraph and BipartiteProjection and forces every algorithm to be re-specified."
  - "A GraphProtocol over both graph types: protocol dispatch in hot loops and a larger rewrite; may be revisited once both types exist."
  - "Keep a separate package: recreates the duplication the NetworkAnalysis plan rejected."
affected_files:
  - Sources/BusinessMath/Network/Weighted/
  - Tests/BusinessMathTests/Network Tests/Weighted/
  - project/plans/upcoming/NetworkWeightedGraph.md
supersedes: null
amends: null
superseded_by: null
```

---

```yaml
id: ADR-007
date: 2026-11-12
status: accepted
category: behaviour
title: Burt's constraint ignores zero-weight ties; topology measures count them; scheduled behaviour changes
context: |
  The weighted measures (Centrality, Community, Brokerage) were ported from SwiftGraphMetrics
  (SGM) in step 2 of ADR-006 with behaviour, tie-breaking, tolerances, ceilings, normalisation and
  public names unchanged, because stored metric records (eigenvector-centrality v4, pagerank v2,
  and the rest) depend on them. Two things in that code need a recorded decision rather than a
  silent inheritance. First, SGM's own ADR-003 chose that a tie recorded with weight zero is not a
  tie for Burt's constraint, while the topology measures read the same edge as a tie, so one graph
  answers "is a-c a tie?" differently depending on the measure. Second, several behaviours would
  be rejected by the fail-silent principle in coding_rules.md if written fresh. They are ported
  as they are, and this record lists them so they are known, scheduled and closed on purpose.
decision: |
  1. Burt's constraint (Brokerage.constraint) ignores zero-weight ties. A contact is a neighbour
     with a tie of positive weight; adding a zero-weight edge to a graph changes no node's
     constraint, and a node whose every tie is zero is omitted from the result like an isolate.
     This follows Burt (1992) and differs from networkx.constraint, which counts a zero-weight
     neighbour as a contact that receives only indirect investment (for a-b = 1, a-c = 0, b-c = 1,
     networkx gives a the constraint 1.25; this gives 1). The dense-matrix oracle in the tests
     reads it the same way, and the reference fixtures that compare with networkx must exclude
     graphs containing zero-weight ties.
  2. Degree (which sums weights, so a zero-weight tie adds nothing), clustering, k-core, connected
     components, betweenness, closeness and harmonic closeness count a zero-weight edge as an
     edge, because WeightedGraph stores it as one and they read topology. This is a recorded
     inconsistency, not a design: a zero-weight edge is a tie to the topology measures and not a
     tie to Burt. It is kept because changing either side moves stored records; WeightedGraph
     documents that a zero weight is a recorded tie that carries no strength.
  3. Known fail-silent behaviours ported as they are, each closed explicitly, with a metric-version
     bump and its own red test, in the step shown (phasing table of NetworkWeightedGraph.md):
     - PageRank returns the last iterate at its ceiling, converged or not, with no flag
       (pagerank v2): step 4, measured first (PageRankConvergence plan; at defaults 200 passes
       suffice, so this bites only for damping near 1 or a small maxIterations).
     - PageRank clamps damping into [0, 0.999] instead of refusing it: step 4.
     - PageRank with a NaN damping returns NaN scores: step 4 (NaN damping rejection).
     - Modularity skips nodes absent from the partition, and does not notice nodes the graph does
       not have, where the unweighted Graph.modularity(of:) returns nil: step 4 (partition
       validation).
     - Eigenvector centrality does not refuse a disconnected graph: it scores the dominant
       component and leaves every other node near zero (not exactly zero: the others decay with
       each pass), where the unweighted version returns nil
       (listed in section 6 of the plan; the phasing table row for step 4 names three of these
       and this one rides with them): step 4.
     - Eigenvector centrality at its iteration ceiling returns the last iterate without a marker
       from eigenvector(_:maxIterations:tolerance:); eigenvectorConvergence reports it, and the
       registered metric reports it through the convergence record: closed by the metric layer in
       step 3, not by a change here.
     Recorded without a scheduled change, for review in step 4: Louvain does not validate
     resolution (NaN or negative) and treats maxPasses below one as one; an edgeless graph scores 1
     for every node under eigenvector centrality (documented as the absence of a ranking); Louvain
     builds each contracted level's adjacency from a Dictionary, so neighbour order, and with it
     the floating-point summation order of a super-node's degree, depends on the per-process hash
     seed. The 1e-12 move threshold absorbs this on every fixture tested, but the order is not
     fixed by the code.
rationale: |
  - Stored records must not move silently: a measure that changes its answer inside a code move
    makes every older record incomparable with newer ones.
  - Leaving the behaviours unrecorded would let the port read as an endorsement of them. Listing
    them with the step that closes each keeps the plan honest about where it departs from the
    fail-silent principle.
  - Ignoring zero-weight ties in Burt is what the source text defines (contacts are the people a
    node has a tie to) and what a zero-strength tie means; counting them in the topology measures
    is what an undirected graph that stores the edge does. Choosing one reading for both would
    have changed stored values on one side.
consequences: |
  Positive: the port is verifiably identical to the source (bit-for-bit golden test), the
  inconsistencies are written down, and each has an owner step.
  Negative: until step 4, a caller can get a plausible number from an unconverged PageRank, a
  clamped damping, a partial partition or a disconnected eigenvector; the doc comment of each
  measure says so. Burt and the topology measures disagree about zero-weight ties.
alternatives_rejected:
  - "Fix the fail-silent behaviours during the port: moves stored records inside a code move, which the plan's phasing exists to prevent."
  - "Make Burt count zero-weight ties like networkx: changes stored constraint values and departs from Burt (1992)."
  - "Make every topology measure ignore zero-weight edges: changes stored degree, k-core, component and path-based records, and zero-weight edges are legitimately recorded ties."
affected_files:
  - Sources/BusinessMath/Network/Weighted/WeightedCentrality.swift
  - Sources/BusinessMath/Network/Weighted/WeightedCommunity.swift
  - Sources/BusinessMath/Network/Community/Community.swift
  - Sources/BusinessMath/Network/Weighted/BurtConstraint.swift
  - Tests/BusinessMathTests/Network Tests/Weighted/
  - project/plans/upcoming/NetworkWeightedGraph.md
supersedes: null
amends: null
superseded_by: null
```

---

```yaml
id: ADR-008
date: 2026-11-13
status: accepted
category: architecture
title: The metric registry is wired to the weighted measures; identifiers and versions are a stored-format contract
context: |
  Step 3 of ADR-006 moves MetricRegistry, MetricRecord, AnyGraphMetric and the standard metrics
  from SwiftGraphMetrics. Network/ already has an unweighted eigenvectorCentrality and pageRank,
  so the registry could have been pointed at those. They differ from the ported loops in
  normalisation (max versus L2), tolerance, iteration ceiling and return type (nil versus a
  vector), and the unweighted eigenvector refuses a disconnected graph where the ported one does
  not. A metric record already stored under "eigenvector-centrality" v4 or "pagerank" v2 would
  change meaning.
decision: |
  Every standard metric calls the weighted measure in Network/Weighted/ (Centrality, Community,
  Brokerage). Identifiers, versions, descriptor texts and the Codable shape of every value are
  preserved exactly and pinned by a golden test generated from the prior package's own registry
  (full MetricRecord and envelope, JSON text and Double bit patterns, over 20 fixtures). BurtConstraint,
  the metric struct, lives beside Brokerage. SeedSelector is not in MetricRegistry.standard; a caller
  registers it. Behaviour changes to any measure are made only by a version bump with its own test
  (ADR-007, step 4).
rationale: |
  - A stored record's meaning is its identifier and version; routing to a different implementation
    under the same identifier would silently break it.
  - The golden test is generated outside this repository by the code being replaced, so it cannot
    share a mistake with the port.
consequences: |
  Positive: records stored by the prior package decode and re-encode byte for byte; the registry
  can be extended without touching existing call sites.
  Negative: two eigenvector and two PageRank implementations coexist until step 4 and a later
  protocol over both graph types; the registry's eigenvector accepts disconnected graphs.
alternatives_rejected:
  - "Route the registry to the unweighted eigenvectorCentrality and pageRank: changes stored numbers (plan alternative 4)."
  - "Include SeedSelector in standard: it has no defaults worth hiding."
affected_files:
  - Sources/BusinessMath/Network/Metrics/
  - Sources/BusinessMath/Network/Weighted/BurtConstraint.swift
  - Tests/BusinessMathTests/Network Tests/Metrics/
supersedes: null
amends: null
superseded_by: null
```

---

```yaml
id: ADR-009
date: 2026-11-13
status: accepted
category: behaviour
title: The weighted measures' silent behaviours are made explicit; each change names its version bump
context: |
  ADR-007 listed behaviours the weighted measures inherited from SwiftGraphMetrics that the
  fail-silent principle would refuse, ported unchanged in step 2 so stored records would not
  move, and scheduled their closure for step 4 of NetworkWeightedGraph.md, each with its own test
  and, where stored output changes, a metric-version bump. Step 4 closes them. This record is
  extended change by change; the changes are independent and each is its own commit.
decision: |
  1. PageRank reports convergence (pagerank version 2 to 3).
     Centrality.pageRankConvergence(_:damping:maxIterations:tolerance:) is the loop and returns
     (iterations, converged, residual, scores); Centrality.pageRank delegates to it and returns
     identical numbers (pinned against a frozen copy of the old loop, bit for bit). The registered
     PageRankMetric returns DiagnosedScores (payload kind "scores" with an optional "convergence"
     key) and takes damping, maxIterations and tolerance with the defaults 0.85, 200, 1e-12.
     ConvergenceReport, DiagnosedScores and ConvergenceNote are reused unchanged. The tolerance
     stays 1e-12 and the stopping rule stays an absolute L1 change. The a-priori bound
     (L1 error after k passes <= 2 * damping^k, so ceil(ln(tol/2)/ln d) passes guarantee
     convergence: 175 at 0.85, 269 at 0.9, 553 at 0.95, 2,819 at 0.99) is a test oracle, not the
     user-facing report. The version is bumped because a version 2 record carries no convergence
     figure and a version 3 record always does; scores are bit-identical, so only the shape and the
     meaning of "not recorded" differ. Records already stored as version 2 decode unchanged as
     "unknown" (golden test).
     Measured (pagerank-measurement.md, reproduced in this repository in pagerank-remeasure-in-repo.txt):
     the default call never misses the ceiling; damping 0.9 misses it on slow-mixing shapes and 0.99 on
     most; and a star-like hub makes the change between passes bottom out above 1e-12 from about
     11,000 nodes at damping 0.85, so a very large star reports "not converged" although its scores
     are accurate to about 1e-12. The earlier proposal's claim that the floor is about n * 1e-16
     for any graph is wrong and is not carried forward. The report keeps the residual so a reader can
     tell that floor from slow convergence; no rule that treats a stuck residual as converged is added,
     because the measurement could not justify a threshold (the envelope 0.12 * n * eps / (1 - d) was
     fitted to stars only).
  2. PageRank damping is validated (no version bump).
     Centrality.pageRank and pageRankConvergence refuse a damping that is NaN, infinite, negative or
     at least one, by throwing the new GraphMeasureError.invalidDamping(_:), before anything else is
     looked at (an empty graph refuses too). The accepted range is [0, 1); a damping between 0.999 and
     1 runs as given and, being slow, reports non-convergence. The failure idiom is a throw because the
     weighted module signals bad input by throwing (WeightedGraph.init throws GraphError) and a throw
     can say which value was refused; the unweighted Graph returns nil, which cannot. The check is
     written positively (isFinite, >= 0, < 1) so a NaN fails it and lands on the refusal.
     This is a source break: both functions are now throwing, so every caller adds try. No shim is kept
     (the plan does not ask for one, and a non-throwing overload would keep the silent behaviour
     reachable). No version bump: the registered metric exposed no damping before version 3, so no
     stored record can carry an out-of-range damping, and every record that can exist is unchanged.
     The golden measure data keeps SwiftGraphMetrics's stored tokens for damping 1.5 and -1 and the
     test now asserts that they were exactly the damping-0.999 and damping-0 runs (the old clamp) and
     that the new outcome is a refusal.
  3. Modularity validates its partition (no bump: no registered metric computes modularity).
     Community.modularity(_:partition:) throws GraphMeasureError.partitionDoesNotMatchGraph(missing:unknown:)
     unless the partition covers exactly the graph's nodes, naming the nodes left out and the foreign
     nodes it mentions. It used to skip an unassigned node as if it were not in the graph and not notice
     a foreign one, so a partial partition scored as a whole (the unweighted Graph.modularity(of:) has
     always returned nil for both). The check runs before the edgeless shortcut. A throw, for the reason
     in item 2, carrying the nodes because nil cannot. Source break: callers add try. Version: no metric in
     MetricRegistry.standard computes modularity, Louvain and components never produce an invalid partition,
     so no stored record can change and no version is bumped. The golden data keeps the stored token for
     the partial partition and the test asserts the new outcome (refused) against it. UnweightedWeightedCrossCheckTests
     now asserts agreement (both refuse) where it used to assert a difference; the edgeless difference
     (nil unweighted, zero weighted) remains and is a documented, deliberate difference.
  4. The unweighted Graph.louvainCommunities gets the weighted Louvain's tie margin (no version bump: Graph's
     Louvain is not a registered metric). A candidate community must beat the best so far by more than
     1e-12 / 2m, which is the weighted code's 1e-12 (in units of edge weight) expressed in the unweighted
     gain's units (gain_unweighted = gain_weighted / 2m), so the two implementations call the same moves ties;
     a raw 1e-12 in these units would be a 2m-times larger margin. Measured: over seeds 1 to 400 of random
     connected graphs, five (39, 132, 270, 275, 297) were split differently before, none of 1 to 5,000 after.
     The cross-check's known issue (random3) is removed and the test is a plain assertion. Louvain on a graph
     where two moves differ by less than 1e-12/2m now resolves to the lower-numbered candidate or stays,
     where before it moved by rounding: a result can change on such graphs, which is the point.
  5. Eigenvector centrality refuses a graph that is not connected (eigenvector-centrality version 4 to 5).
     Centrality.eigenvector and eigenvectorConvergence throw GraphMeasureError.disconnectedGraph(components:)
     for a graph with more than one connected component; EigenvectorMetric.compute therefore throws, and so
     do registry.run and registry.record. The empty graph and a lone node are still answered. Connectivity is
     read through ties of positive weight, not topology: a zero-weight tie carries nothing through the
     iteration, so a graph joined only by zero-weight ties is as disconnected for this measure as one with
     no tie at all (Community.connectedComponents, which reads topology, would call it connected: ADR-007's
     recorded inconsistency, and this measure sits on Burt's side of it). An edgeless graph of two or more
     nodes is disconnected and is refused; it used to score every node 1, which ADR-007 listed "for review in
     step 4": decided here, refuse, because it is the unweighted measure's answer (nil) and the same defect
     (the absence of a ranking presented as a measurement). Version: bumped 4 to 5 because the stored output
     for a disconnected graph changes (a record can no longer be produced, and a version 4 record of such a
     graph is the lenient, misleading answer). Scores and convergence reports on connected graphs are
     bit-identical across 4 and 5 (the golden record test compares them after undoing only the version number).
     Plan section 6 says these behaviours are "closed in step 5" while the phasing table and ADR-007 say step 4
     (step 5 is diffusion and siting); the phasing table and ADR-007 were followed, and the plan's wording is
     corrected. No shim: a lenient mode would keep the misleading answer reachable. Consequence for a caller
     such as ClassGraph, whose real graph is disconnected: the registered metric now throws on it, so a run
     over every standard metric must handle that one, and score the components separately or use PageRank.
     Flagged to the owner as the one change here that makes an existing use case impossible rather than loud.
rationale: |
  - Uniformity with eigenvector centrality, which has reported convergence since version 4: a reader
    should not have to remember which iterative metrics say so.
  - Reporting the residual instead of silently accepting a noise floor keeps the stored figure a
    measurement and not a judgement.
  Reviewed and not changed in step 4 (ADR-007's "recorded without a scheduled change"): Louvain does not
  validate resolution (NaN or negative) and treats maxPasses below one as one; the contracted level's
  adjacency comes from a Dictionary. None changes a stored record for a valid input and none was among the
  five changes the plan scheduled; they remain open (open decisions, below). Also noticed and not changed:
  with weights near 1e-300 the eigenvector products underflow and every node scores 1 (the guard in the loop).
consequences: |
  Positive: damping above about 0.88 or a lowered ceiling can no longer return an unconverged answer
  silently. Negative: PageRankMetric.compute returns a different type (source-breaking for direct
  callers); a very large star reports a false "did not converge"; ConvergenceNote's wording ("far from
  the true eigenvector. Raise maxIterations to check") is wrong for that case and is not changed here
  because the golden test pins the sentence (open follow-up).
alternatives_rejected:
  - "Document the bound and do nothing (option 1 of the proposal): leaves non-default damping and the lowered ceiling unreported."
  - "Report an a-priori guarantee instead of a measured flag (option 3): a second concept beside eigenvector's, and it would hide the star floor from the record."
  - "Make the stopping rule relative: the measurement shows delta / L1-norm is the same number as the absolute rule, and delta / n accepts errors growing to 8e-8."
affected_files:
  - Sources/BusinessMath/Network/Weighted/WeightedCentrality.swift
  - Sources/BusinessMath/Network/Weighted/WeightedCommunity.swift
  - Sources/BusinessMath/Network/Weighted/GraphMeasureError.swift
  - Sources/BusinessMath/Network/Metrics/StandardMetrics.swift
  - Tests/BusinessMathTests/Network Tests/Weighted/PageRankConvergenceTests.swift
  - Tests/BusinessMathTests/Network Tests/Metrics/MetricRecordGoldenTests.swift
  - Tests/BusinessMathTests/Network Tests/Metrics/GoldenRecordData.swift
  - Tests/TestSupport/DensePageRank.swift
supersedes: null
amends: ADR-007
superseded_by: null
```

---

```yaml
id: ADR-010
date: 2026-11-14
status: accepted
category: architecture
title: Component-wise eigenvector centrality is a Network measure, stored as eigenvector-centrality-by-component version 1
context: |
  ADR-009 item 5 made eigenvector centrality refuse a disconnected graph, and named the cost: a caller whose graph is
  disconnected (ClassGraph's real graph has many isolates and small components) can no longer rank by eigenvector at
  all. ClassGraph answered that with a metric of its own, written against this package's public API
  (ClassGraph ADR-015, ComponentwiseEigenvector.swift at main d38b363), and recommended upstreaming it once the
  convention had survived use. The owner approved upstreaming ("upstream to BusinessMath", 2026-11-14).
  Design: project/plans/proposals/NetworkEigenvectorByComponent.md.
decision: |
  Centrality.eigenvectorByComponent(_:maxIterations:tolerance:) (Network/Weighted, beside eigenvectorConvergence) and a
  registered metric ComponentwiseEigenvectorMetric, identifier "eigenvector-centrality-by-component", version 1, in
  MetricRegistry.standard (which now lists twelve). The convention is ClassGraph's, unchanged:
  - Components are read through ties of positive weight; each is scored on its own subgraph by eigenvectorConvergence.
  - Scale: with s the per-component scores (largest 1) and rms = sqrt(mean(s^2)), a node scores s * min(rms) / rms, so a
    typical member of every component scores alike and the largest score overall is exactly 1. Within a component the
    ratios are eigenvector's; across components the order is a convention, said so in the descriptor and the DocC.
  - A node with no tie of positive weight scores exactly 0 and is counted in isolatedCount.
  - One component and no isolate: the graph goes to eigenvectorConvergence unchanged, bit-identical to
    eigenvector-centrality 5 with its report.
  - Convergence: the aggregate is the worst case (converged only if all did, most passes, largest residual);
    components holds each component's own report and the scale applied.
  Stored shape: kind "scores", keys scores, convergence, components, isolatedCount; each component anchor, size,
  convergence, scale. It reads as NodeScores and as DiagnosedScores, and MetricEnvelope.convergence is the aggregate.
  The value types are named as ClassGraph's are (ComponentScoring, ComponentwiseScores, ComponentwiseEigenvectorMetric)
  so its cutover is a deletion, not a rename.
  Errors: reuses GraphMeasureError and adds no case. The function is `throws` because what it calls throws; it throws
  nothing of its own, and disconnectedGraph is unreachable from it. Nothing about a disconnected graph is an error here.
  Return type: ComponentwiseScores, not DiagnosedScores. DiagnosedScores has two keys and ClassGraph's stored payload four;
  widening it would change a shape three metrics already store. ComponentwiseScores.diagnosed gives the plain view.
  Parity with ClassGraph is a test, not a claim: ByComponentParityGoldens.swift holds the envelopes ClassGraph's own code
  wrote over 25 synthetic graphs (scratch program outside both repositories, project/summaries/2026-11-14_network_eigenvector_by_component/golden/),
  byte for byte for every case whose weights are binary fractions. GoldenRecordData.swift gains the new metric's record
  for each of its 20 fixtures, in the registry listing, in identifiersAndVersions and in the integer-node karate set (a
  third deliberate edit to that file after ADR-009's two); the eleven entries that were there are untouched.
rationale: |
  - Every caller with a disconnected graph would otherwise rewrite the splitting and, worse, the cross-component scale.
  - A new identifier means no stored record changes meaning; eigenvector-centrality stays version 5 and still refuses.
  - Keeping ClassGraph's names, keys and wording means ClassGraph can delete its copy and read its own stored records.
consequences: |
  The cross-component scale is a convention, and changing it is version 2 of this metric, not an edit of version 1.
  MetricRegistry.standard.available has twelve entries; a caller that counted eleven sees twelve.
  While ClassGraph keeps its own three types, a file importing BusinessMath whole and ClassGraphMetrics sees two of each
  name; its cutover deletes its copy. standard.registering(ClassGraph's metric) keeps the first of two with one
  identifier, so it keeps working in the overlap.
  Two findings from the move, neither changed here. (1) WeightedGraph sums totalWeight in dictionary order, so for weights that
  are not binary fractions the last bit of a score can differ between processes (measured over twelve runs of the generator:
  two decimal-weight cases differed, six and three times); the shift in eigenvectorConvergence reads it. Byte-for-byte
  parity is therefore asserted only for cases with binary-fraction weights, and the decimal cases to a tolerance. This
  affects every weighted measure that sums in that order, not this one alone. (2) For weights of about 1e154 and above,
  eigenvectorConvergence overflows its norm and returns all zeros reported as converged (ADR-009's note about 1e-300
  underflow is the same family); by component, such a component scores 0, keeps scale 1, and is not counted as isolated.
  ClassGraph's mutation notes call the guards that handle this unreachable; they are reachable (measured), and they are the
  only path that handles it. Not fixed: the fix belongs in eigenvectorConvergence (rescale before squaring) and is a
  behaviour change needing its own version bump.
alternatives_rejected:
  - "Widen DiagnosedScores with optional components and isolatedCount: changes a shape eigenvector 4/5 and pagerank 3 store."
  - "An onDisconnected mode on eigenvector: reopens ADR-009 item 5, and needs a richer result than NodeScores."
  - "A new GraphMeasureError case for an unscoreable component: a source break for exhaustive switches, and eigenvector is silent on the same input."
  - "Leave it in ClassGraph: the status quo; every consumer reimplements the scale."
affected_files:
  - Sources/BusinessMath/Network/Weighted/EigenvectorByComponent.swift
  - Sources/BusinessMath/Network/Metrics/Values/ComponentwiseScores.swift
  - Sources/BusinessMath/Network/Metrics/ComponentwiseEigenvectorMetric.swift
  - Sources/BusinessMath/Network/Metrics/Protocol/MetricRegistry.swift
  - Tests/BusinessMathTests/Network Tests/Weighted/EigenvectorByComponentTests.swift
  - Tests/BusinessMathTests/Network Tests/Weighted/EigenvectorByComponentParityTests.swift
  - Tests/BusinessMathTests/Network Tests/Weighted/ByComponentParityCases.swift
  - Tests/BusinessMathTests/Network Tests/Weighted/ByComponentParityGoldens.swift
  - Tests/BusinessMathTests/Network Tests/Metrics/GoldenRecordData.swift
supersedes: null
amends: ADR-009
superseded_by: null
```

---

```yaml
id: ADR-011
date: 2026-11-21
status: accepted
category: api
title: Grouped ranking is a Statistics toolkit (conditional logit, Plackett-Luce, prior-centred penalty, held-out comparison), and LogisticRegression gains a separate penalised fit
context: |
  ClassGraph's weight backtest (about 2,100 lines in ClassGraph Sources/ClassGraphCore/Backtest at main c81c833) holds generic
  statistics written by hand: an exact conditional-logit fitter, per-group ranking metrics, a bootstrap over groups, nested
  grouped k-fold, and a copy of SplitMix64. ClassGraph's rule is that generic machinery lives here (its ADR-014). The need is the
  general one of fitting what predicts a choice within each chooser's own candidates, where a pooled regression credits any feature
  that merely correlates with choosers who choose a lot. The existing LogisticRegression is unpenalised and refuses data a feature
  separates, so it cannot fit the sparse features such a model meets. The owner approved upstreaming, with ClassGraph keeping its
  own protocol (label definitions, the weight mapping, the candidate file, the rescale-to-density step, privacy, and the adoption
  thresholds as policy) (2026-11-21). Design: project/plans/proposals/BusinessMathGroupedRanking.md. Built as phases B1 to B6;
  this record and the DocC article 2.8-GroupedRanking are B7.
decision: |
  A domain-free toolkit in Statistics/GroupedRanking, generic over T: Real & Sendable & BinaryFloatingPoint, additive to the public API:
  - GroupedChoiceData: candidates grouped by chooser, dense or sparse (only non-zero entries stored), optional fixed per-candidate
    offsets, or ranked groups. GroupedChoiceModel pairs it with reference weights and a ChoiceLikelihood, .subset (the exact
    conditional logit for an unordered chosen set) or .ranking (Plackett-Luce). Each model refuses the other's data (init? is nil):
    with more than one chosen candidate the two are different likelihoods, and "first-choice conditional logit is a special case of
    Plackett-Luce" holds only for one chosen candidate per group.
  - fitScale / referenceFit / fit: the scale is fitted first, then the multipliers around the reference, with a penalty on each
    multiplier's relative change (m - 1), non-negativity by projection, a restart-guarded accelerated search, and a thrown
    GroupedChoiceError.didNotConverge rather than an unsettled result.
  - GroupRankingMetrics (per-group percentile, top-own and top-k, a summary, and a pooled evaluation by ClassifierEvaluation, not
    reimplemented), GroupResampling (an unbiased bounded draw, bootstrap weights over groups, balanced fold assignment), and
    GroupedCrossValidation (nested penalty choice, group-bootstrap intervals, heldOutComparison).
  - HeldOutComparison states a fact about held-out groups (the two mean percentiles, their paired difference, a bootstrap interval)
    and applies no adoption threshold: how big a move counts and how many chosen candidates a feature needs stay a caller's policy.
  - LogisticRegression.fit(penalty: LogisticPenalty) in LogisticRegression+Penalty.swift: a coefficient-space ridge, (lambda / 2) times the
    sum of squared distances from a centre (zero by default), intercept unpenalised, returning PenalisedLogisticFit. The existing
    fit(maxIterations:tolerance:), its errors and its tests are unchanged.
  Deviations from the proposal, as built (each was a choice made during the build, not a decision the owner reserved):
  1. Offsets. GroupedChoiceData takes an optional fixed per-candidate offset, so a caller can carry a deduction the model must not
     fit (ClassGraph's orientation deduction). The proposal had none.
  2. fit signature and failure. fit gains maxIterations and start, and throws didNotConverge. ClassGraph's private fitter accepted
     unsettled fits, so the phase C parity run may expose cases where it never settled.
  3. Seeds, not generators. heldOutComparison, choosePenalty and bootstrapIntervals take a UInt64 seed and use SplitMix64
     internally (SwiftDeterminism is the ground truth); only GroupResampling takes a generator.
  4. Optional metrics. GroupRankingMetrics.perGroup returns nil when the scores are not one per row or k is below 1, and an
     element is nil for a group with nothing to compare; the summary's means are optional.
  5. Two interval checks. HeldOutComparison has intervalExcludesZero (either side of zero) and refitBeatsReference (lower end above
     zero); the proposal named one.
  6. The bounded draw is unbiased and differs from ClassGraph's modulo draw, so ClassGraph's real-archive figures shift slightly when
     it moves over (phase C records both runs).
  7. The softmax bias runs the other way from ClassGraph's record. A softmax per chosen candidate UNDERSTATES a true weight: the
     recovery test fits a true weight of 1 at about 0.64, a bias of about 36 percent (ClassGraph's ADR-022 says about 40 percent and
     "overstates"; the size agrees and the direction there is wrong). The softmax is not shipped; the test keeps it as the deliberately
     wrong comparison.
  8. The penalised logistic fit returns PenalisedLogisticFit, not LogisticFit, because LogisticFit.standardErrors is non-optional and
     classical errors are not valid under a penalty; use a bootstrap.
  9. Constant outcome. With an intercept fitted the penalised fit still refuses a constant outcome, as separation(variables: []),
     because the unpenalised intercept diverges. The proposal said the penalised path never throws separation. Without an intercept
     it is fitted. A design with fewer rows than predictors is accepted (a defaulted requireIdentifiable parameter on validatedDesign).
  10. Newton steps are halved until the penalised objective does not fall, and a singular system (every fitted probability saturated,
     so the intercept's information is zero) is solved with Levenberg damping; the mutation tests exposed that failure.
  The penalty form on LogisticRegression is coefficient-space ridge, and the grouped models' is on the relative change; the owner's
  "relative change only, for now" applies to the grouped models, which have a reference scale, and LogisticRegression has none.
  The MCP tools are phase D, pending, in businessMathMCP (a separate repository) under its own proposal. Nothing here exposes them.
rationale: |
  - The within-group comparison removes how much each chooser chooses; the toolkit's recovery and talkative-group tests pin it.
  - Reference-centred shrinkage makes the data argue for any change from supplied weights; a large penalty returns the reference.
  - Reporting a held-out fact and leaving the threshold to the caller keeps the policy where the stakes are known.
  - Generic over T and seeded through SwiftDeterminism follow the repository's own conventions, and keep ClassGraph's migration a deletion.
consequences: |
  Every fit that did not settle is an error, not a result. The public API is generic with no @_specialize; its speed for Double callers
  across the module boundary is unmeasured (ClassGraph's baseline for the backtest on a 532-person class was 229 seconds). Linux
  (Swift 6.2.1) type-checking has not been run until CI does. Mutation audits killed 71 of 78 mutants for B1 to B5 (the survivors
  equivalent, optimiser-path only, or in non-convergence handling a test could not reach) and 22 of 25 applicable for B6 (the start
  point is equivalent, and two finiteness checks inside the damped solve were not reached). ClassGraph's ADR-022 states the softmax
  bias in the wrong direction and needs the correction made in that repository. A release tag, and the exact version, are the owner's.
alternatives_rejected:
  - "Leave it in ClassGraph: the status quo; the next analysis of the same shape rewrites the likelihood, and the softmax mistake is made again."
  - "A shared Statistics/Ranking folder holding this and Comparison Statistics: those functions test whether judges agree on rank matrices (WineTaster uses them), this models what predicts a choice from features; a shared parent would force moving existing code."
  - "Group-indicator dummies in LogisticRegression: separation and rank deficiency with hundreds of groups."
  - "A softmax per chosen candidate: biased, as measured."
affected_files:
  - Sources/BusinessMath/Statistics/GroupedRanking/GroupedChoiceData.swift
  - Sources/BusinessMath/Statistics/GroupedRanking/GroupedChoiceModel.swift
  - Sources/BusinessMath/Statistics/GroupedRanking/GroupedChoiceFit.swift
  - Sources/BusinessMath/Statistics/GroupedRanking/GroupRankingMetrics.swift
  - Sources/BusinessMath/Statistics/GroupedRanking/GroupResampling.swift
  - Sources/BusinessMath/Statistics/GroupedRanking/GroupedCrossValidation.swift
  - Sources/BusinessMath/Statistics/GroupedRanking/HeldOutComparison.swift
  - Sources/BusinessMath/Statistics/Regression/LogisticRegression+Penalty.swift
  - Sources/BusinessMath/Statistics/Regression/LogisticRegression.swift
  - Sources/BusinessMath/BusinessMath.docc/2.8-GroupedRanking.md
  - Tests/BusinessMathTests/Grouped Ranking Tests/
  - Tests/BusinessMathTests/Regression Tests/PenalisedLogisticRegressionTests.swift
supersedes: null
amends: null
superseded_by: null
```

### ADR-011 addendum (2026-11-22): the toolkit must be specialised for Double

ClassGraph moved its weight backtest onto the 3.0.0-alpha.18 toolkit and found it more than twelve times slower than its private
code (and, on a 532-person run, over an hour against 229 seconds). The profile showed Swift runtime generic-metadata lookups and
unspecialised array accessors: the public API is generic over `T`, and a caller in another module gets no `Double` version unless the
library asks the compiler to build one. The work scales the same way as before (candidates grow with the square of the groups); only the cost of each
operation was wrong. Decision: every public entry point carries `@_specialize(exported: true, where T == Double)`, so `Double` callers
get a compiled version and other `T` still use the generic code; internal helpers are specialised transitively and are not marked
(marking an internal function `exported` leaves an undefined symbol at link time). The attribute is underscored Swift, so it is a risk
to carry: if a future compiler changes it, the performance guard in `GroupedRankingPerformanceTests` fails (it times each heavy entry
point against a plain `Double` evaluation of the same likelihood on the same machine in the same run, and runs under `swift test -c release`). Rejected for now: concrete
non-generic `Double` kernels behind a dispatch on `T == Double`, which would duplicate the algorithms; it stays available if the attribute proves fragile. The model initialiser, `featureCounts`, `summary`, `referenceFit` and the
`negativeLogLikelihood(_:groupWeights:)` wrapper are not specialised: they only call specialised entry points, and the attribute made no measurable difference to them. Every specialised entry point has a bound in the guard.


---

```yaml
id: ADR-012
date: 2027-01-01
status: accepted
category: architecture
title: Network's algorithms are written once over a GraphAdjacency protocol, with limits; the WeightedGraph entries keep their signatures and bits
context: |
  SwiftGraphEngine's owner decided (its ADR-020, 2027-01-01) that graph algorithms belong here, in Network, built out to
  run on graphs of 10^7 to 10^8 edges that live in the engine's mapped files, with cancellation and deadlines, and that
  the engine adapts its snapshots to them rather than owning a second implementation. Network's algorithms read
  WeightedGraph's [[(neighbour, weight)]] directly, serially, with no way to stop them. ADR-006 rejected a protocol over
  both graph types ("protocol dispatch in hot loops") and said it "may be revisited once both types exist"; this is that
  revisit, with a third graph type now real.
decision: |
  1. GraphAdjacency (Network/Adjacency/): nodeCount, isDirected, a neighbour walk in ascending order with a non-throwing
     body that can stop it, degree, totalEdgeWeight, and associatedtype ReadFailure = Never, so an in-memory graph is read
     without try and a store names its own failure (reported through algorithmError(from:)). WeightedGraph conforms;
     CSRGraph (32-bit neighbours, strengths kept) is new; Graph converts to CSRGraph rather than conforming.
  2. One kernel per algorithm (AdjacencyKernels), generic over the adjacency, transcribed from the WeightedGraph loops
     with every addition in the same order. The WeightedGraph entries call the kernels on the graph itself: same
     signatures, same documentation, same bits (GoldenMeasureTests unchanged). The WeightedGraph's own totalWeight is used
     where the old code used it (the eigenvector shift, modularity, Louvain's guard), since recomputing it changes bits.
  3. New entries take the label adjacency:, are async throws(AlgorithmError), return arrays by node number, and take
     AlgorithmLimits (deadline, maxParallelism, checkEvery). They run the kernel over an internal MeteredAdjacency that
     checks cancellation and the deadline every checkEvery nodes and every checkEvery neighbours within a node. The label
     keeps them out of overload resolution with the WeightedGraph entries: in an async context Swift prefers an async
     overload, which would otherwise capture callers of the old entries that write no await.
  4. AlgorithmError carries measure(GraphMeasureError), so both kinds of entry refuse the same inputs with the same values.
rationale: |
  - One implementation of each measure, whatever holds the graph; the engine copies nothing.
  - ADR-006's cost, dispatch in the hot loop, does not arise inside this module: the WeightedGraph entries call the kernel
    with a concrete type, which the optimiser specialises. Across modules it does (ADR-011 addendum measured it at twelve
    times on the grouped-ranking toolkit), so the entries an engine calls must be made inlinable or specialised before
    they are measured at scale (SwiftGraphEngine phase 5, steps g2 and g3).
consequences: |
  WeightedGraph gains public members (isDirected, forEachNeighbour, degree(of:direction:), totalEdgeWeight). Measures that
  are defined on undirected graphs (clustering, Louvain, modularity, k-core, Burt's constraint) refuse a directed adjacency
  with invalidParameter. Louvain's levels after the first still iterate a Dictionary (newAdjacency.map { Array($0) }), so
  their sums are added in hash order, which varies between processes; that predates this ADR, is kept here for bit
  compatibility with level 0, and is removed when the levels move to CSRGraph (step g2), with a test for run-to-run
  identity. Eigenvector by component keeps its WeightedGraph subgraph path until then.
alternatives_rejected:
  - "Kernels that throw AlgorithmError from inside the walk: the old non-throwing entries would need try! or a silent fallback."
  - "Unlabelled generic overloads (pageRank(_:)): captured by overload resolution in async contexts; source-breaking."
  - "Graph conforming directly: it is keyed by node; every call would build an index."
  - "A sibling package or a separate target for graphs: declined by the owner (SwiftGraphEngine ADR-020)."
affected_files:
  - Sources/BusinessMath/Network/Adjacency/
  - Sources/BusinessMath/Network/Weighted/WeightedCentrality.swift
  - Sources/BusinessMath/Network/Weighted/WeightedCommunity.swift
  - Sources/BusinessMath/Network/Weighted/BurtConstraint.swift
  - Sources/BusinessMath/Network/Diffusion/DiffusionGraph.swift
  - Tests/BusinessMathTests/Network Tests/Adjacency/
supersedes: null
amends: ADR-006
superseded_by: null
```

**Addendum 2027-01-01 (step g2).** What the consequences above left for g2, as built:
- The kernels, MeteredAdjacency, CSRGraph's members and WeightedGraph's conformance are `@inlinable` (their internals
  `@usableFromInline`), so a caller in another module compiles them for its own adjacency type.
- PageRank and eigenvector iterate by pull: each node adds its incoming contributions in neighbour order, which for PageRank
  is the order the push loop added them, so stored records keep their bits. Each pass, and degree, runs on up to
  `maxParallelism` tasks (ParallelRows), each writing only its own nodes; every reduction (the change, the dangling mass, the
  norm) stays serial in node order, so the result is the same bits at any number of tasks (ParallelDeterminismTests).
- k-core is Batagelj and Zaversnik's O(m) bucket algorithm; clustering counts each triangle once over nodes ordered by
  (degree, number). Both give the same values as before, checked against the plain definitions on random graphs.
- Louvain's levels are row arrays merged in encounter order, rows ascending: no Dictionary remains in the kernel, so the
  hash-order sums are gone. The run-to-run test promised above is not written, because it could not fail: Swift seeds
  hashing per process, so two runs inside one test process iterate a Dictionary alike. The guarantee is structural.
- New: `WeightedPaths.shortestDistances` and `shortestPath` (Dijkstra, binary heap, ties to the smaller predecessor, lengths
  checked while read); `PivotSampling` for betweenness (Brandes and Pich, scaled by n / pivots), closeness and harmonic
  (Eppstein and Wang, distances to the pivots); `eigenvector(adjacency:byComponent:)`. The WeightedGraph
  `eigenvectorByComponent` keeps its own path; the two agree to 1e-12 on every golden fixture, not to the bit, because each
  component's total weight is added in a different order.

