import Numerics

/// The improvement at or below which a heuristic treats a stretch of its run as stalled:
/// a millionth of the progress the run has made since it began.
///
/// Every heuristic here decides by comparing objective values, so multiplying the objective by
/// a constant, or adding one to it, leaves the search unchanged. Their "no further improvement"
/// exits used to compare against an absolute 1e-6, which broke that: the same problem stated in
/// smaller units (a shallow objective, or one measured in millions) stopped early, and in larger
/// units ran on. Progress since the start scales and shifts with the objective, so a fraction of
/// it does not. For a run whose progress is about 1, the threshold is the old 1e-6.
///
/// When there has been no progress, or the progress is not finite (the starting values were
/// infinite), the threshold is zero, so only a stretch with no improvement at all counts as a
/// stall. That is what the absolute threshold did in those cases too.
///
/// - Parameters:
///   - start: The best objective value when the run began.
///   - current: The best objective value now.
/// - Returns: A non-negative improvement threshold, in the objective's units.
@inlinable
func stallThreshold<S: Real>(start: S, current: S) -> S {
	let progress: S = start - current
	guard progress.isFinite, progress > S.zero else { return S.zero }
	return progress / S(1_000_000)
}

/// The swarm spread at or below which particle swarm treats the particles as collapsed:
/// a millionth of the search space's diagonal.
///
/// The spread is a distance in the problem's coordinates, so an absolute 1e-6 meant a search
/// space a millionth the size collapsed at once. A fraction of the diagonal scales with the space.
///
/// - Parameter searchSpace: The per-dimension bounds.
/// - Returns: A non-negative distance threshold, in the coordinates' units.
@inlinable
func collapseThreshold<S: Real>(searchSpace: [(lower: S, upper: S)]) -> S {
	var sumOfSquares: S = S.zero
	for bounds in searchSpace {
		let width: S = bounds.upper - bounds.lower
		sumOfSquares += width * width
	}
	guard sumOfSquares.isFinite else { return S.zero }
	let diagonal: S = sumOfSquares.squareRoot()
	return diagonal / S(1_000_000)
}
