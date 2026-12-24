import Foundation
import Numerics
import Testing
import TestSupport
@testable import BusinessMath

/// The Levenberg-Marquardt refinement that finishes every Nelson-Siegel fit, started beside the minimum of the four bonds of
/// `NelsonSiegelTests` "Realistic calibration", measured against the exact least-squares minimiser
/// (`Scripts/reference-fixtures/nelson_siegel_realistic_minimizer.py`, mpmath at 50 digits).
///
/// On x86_64 macOS (2026-12-23) that test fitted `beta2` 1.25e-7 away from the minimiser (arm64 macOS and Linux: 3e-14) and
/// reported the fit as not converged. The platform only chose the start: the L-BFGS stage ended where the computed sum of
/// squares happened to be low by its own rounding (it is formed from prices near 100, so it cannot rank points nearer than
/// about 1e-15). From such a start no Levenberg-Marquardt step lowers the computed sum, the damping grows until the step is
/// a sliver, the first sliver that the rounding lets through is accepted, and the convergence test, which measured the size of
/// that *damped* step, passed. The same refinement on arm64 macOS, from 1,203 starts within 2e-7 of the minimiser, ended more
/// than 1e-12 (relative) from it for 479 of them, up to 3e-8, every one reporting convergence.
@Suite("Nelson-Siegel refinement lands on the least-squares minimiser from starts beside it", .timeLimit(testHangGuard))
struct NelsonSiegelRefinementTests {

	static let bonds: [BondMarketData<Double>] = [
		BondMarketData(maturity: 1.0, couponRate: 0.050, faceValue: 100, marketPrice: 98.8, frequency: 2),
		BondMarketData(maturity: 2.0, couponRate: 0.052, faceValue: 100, marketPrice: 98.0, frequency: 2),
		BondMarketData(maturity: 5.0, couponRate: 0.058, faceValue: 100, marketPrice: 96.8, frequency: 2),
		BondMarketData(maturity: 10.0, couponRate: 0.062, faceValue: 100, marketPrice: 95.5, frequency: 2),
	]

	/// The minimiser, rounded to `Double` (the script prints both the 30-digit values and these bit patterns).
	static let minimiser: [Double] = [
		Double(bitPattern: 0x3fb2bab66c3aaa6c), Double(bitPattern: 0xbf89ea94157c7b1a), Double(bitPattern: 0xbf8462062ed5644b),
	]

	/// Where the L-BFGS stage ended on x86_64 macOS, and the betas that platform returned: the refinement accepted nothing
	/// better from here.
	static let intelStart: [Double] = [
		Double(bitPattern: 0x3fb2bab66da1fa2f), Double(bitPattern: 0xbf89ea9416ab4f99), Double(bitPattern: 0xbf846206596bfd57),
	]

	/// The largest relative distance of a fitted beta from the minimiser.
	static func distance(_ theta: [Double]) -> Double {
		var worst: Double = 0
		for k in 0..<3 {
			let gap: Double = abs(theta[k] - minimiser[k])
			let relative: Double = gap / abs(minimiser[k])
			worst = Swift.max(worst, relative)
		}
		return worst
	}

	/// The worst distance measured after the fix over the 1,204 starts below: 1.0597359509210246e-13 on arm64 macOS, x86_64
	/// macOS and x86_64 Linux alike (2026-12-24), rounded up to two digits. It is `beta2`'s, and it is the conditioning of the
	/// fit in `Double`, not a shortfall of the iteration: each price is formed to about 1e-14, the Jacobian's smallest singular
	/// value is 21.2 (the script prints all three), so the minimiser of the computed sum can sit about 1e-15 from the exact one,
	/// which is 1e-13 of `beta2` (0.00995). Before the fix the worst was 1.25e-7.
	static let ceiling: Double = 1.1e-13

	@Test("From 1,203 starts within 2e-7 of the minimiser and from the x86_64 macOS start, every refinement lands on it and says so")
	func startsBesideTheMinimum() {
		var starts: [[Double]] = [Self.intelStart]
		for k in -200...200 {
			for scale in [1e-12, 1e-10, 1e-9] {
				let step: Double = Double(k) * scale
				let first: Double = Self.minimiser[0] + step * 0.3
				let second: Double = Self.minimiser[1] - step * 0.2
				let third: Double = Self.minimiser[2] + step
				starts.append([first, second, third])
			}
		}
		#expect(starts.count == 1_204)
		var worst: Double = 0
		var worstStart: [Double] = []
		var unconverged = 0
		for start in starts {
			let refined = NelsonSiegelYieldCurve<Double>.refine(bonds: Self.bonds, lambda: 2.5, start: start, maxIterations: 100)
			if !refined.converged { unconverged += 1 }
			let gap: Double = Self.distance(refined.theta)
			if gap > worst {
				worst = gap
				worstStart = start
			}
		}
		#expect(unconverged == 0, "\(unconverged) refinements did not converge")
		#expect(worst <= Self.ceiling, "worst relative distance \(worst), from \(worstStart.map { String($0.bitPattern, radix: 16) })")
	}

	@Test("The whole calibration started at the x86_64 macOS point returns the minimiser")
	func calibrationFromTheIntelPoint() throws {
		let initial = NelsonSiegelParameters(beta0: Self.intelStart[0], beta1: Self.intelStart[1], beta2: Self.intelStart[2], lambda: 2.5)
		let result = try NelsonSiegelYieldCurve<Double>.calibrateWithDiagnostics(to: Self.bonds, initialGuess: initial)
		let fitted = result.curve.parameters
		let gap: Double = Self.distance([fitted.beta0, fitted.beta1, fitted.beta2])
		#expect(result.converged)
		#expect(gap <= Self.ceiling, "relative distance \(gap)")
	}
}
