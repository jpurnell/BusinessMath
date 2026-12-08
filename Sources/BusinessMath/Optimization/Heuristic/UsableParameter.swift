//
//  UsableParameter.swift
//  BusinessMath
//

import Foundation

/// A configuration parameter that is finite and of usable size, or the documented default.
///
/// Every heuristic in this directory used to convert its `Double` parameters into the scalar
/// type by quantising through `Int`:
///
/// ```
/// let toleranceInt = Int(config.tolerance * 1_000_000)
/// let toleranceScalar = V.Scalar(toleranceInt) / V.Scalar(1_000_000)
/// ```
///
/// `Int(x)` **traps** for a non-finite `x`, and equally for any finite `|x|` whose product with
/// a million exceeds `Int.max` (roughly `9.22e12`). That is why this screen exists:
/// `SimulatedAnnealing.swift` records that the conversion already crashed this package once,
/// when an upstream Box-Muller guard produced a `nan`.
///
/// The quantising itself was a second defect: it truncated every setting to a multiple of 1e-6,
/// so a tolerance of 1e-8 became zero and the simplex-size test in `NelderMead` could never
/// pass. The conversions are now direct (`V.Scalar(x)`), which neither traps nor truncates.
/// This screen still rejects non-finite values at the boundary, so a config reports the value it
/// will actually honour. The magnitude ceiling is kept so that no config that was accepted
/// before is treated differently now.
///
/// - Parameters:
///   - value: The caller-supplied parameter.
///   - fallback: The documented default to use when the value cannot be quantised.
/// - Returns: `value` when it is finite and small enough to quantise, otherwise `fallback`.
internal func usableParameter(_ value: Double, fallback: Double) -> Double {
	let ceiling = Double(Int.max) / 1_000_000
	guard value.isFinite, value.magnitude < ceiling else { return fallback }
	return value
}

/// The optional form, for a parameter whose absence is itself meaningful.
///
/// `ParticleSwarmConfig.velocityClamp` is `Double?`, where `nil` means "do not clamp". An
/// unusable clamp width therefore becomes `nil` rather than a substituted number: not clamping
/// is an honest answer, and a fabricated clamp width is not.
///
/// - Parameter value: The caller-supplied parameter, or `nil`.
/// - Returns: `value` when it is finite and small enough to quantise, otherwise `nil`.
internal func usableParameter(_ value: Double?) -> Double? {
	guard let value else { return nil }
	let ceiling = Double(Int.max) / 1_000_000
	guard value.isFinite, value.magnitude < ceiling else { return nil }
	return value
}
