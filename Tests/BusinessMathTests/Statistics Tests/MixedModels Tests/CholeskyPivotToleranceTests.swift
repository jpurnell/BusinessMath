import Testing
import Foundation
@testable import BusinessMath

/// `DenseMatrix.cholesky()` accepted any pivot above zero, so a numerically singular matrix
/// came back as a factor with a `1e-150` entry on the diagonal (a pivot of `1e-300`), and every
/// solve after that divided by it. `choleskyDecomposition(_:)` (the `CorrelatedNormals`
/// factorisation) refused pivots under `matrixTolerance` (about `1.2e-10`), but as an absolute
/// number, so a covariance matrix in units where every entry is about `1e-12` was refused
/// although it is perfectly conditioned. Both now share one floor, `matrixTolerance` times the
/// largest diagonal entry of the matrix being factored.
@Suite("Cholesky pivot floor is relative to the largest diagonal")
struct CholeskyPivotToleranceTests {

	private func hilbert(_ n: Int) -> [[Double]] {
		(0..<n).map { i in (0..<n).map { j in 1.0 / Double(i + j + 1) } }
	}

	private func reconstructionError(_ a: [[Double]], _ l: DenseMatrix<Double>) -> Double {
		var worst = 0.0
		for i in 0..<a.count {
			for j in 0..<a.count {
				var sum = 0.0
				for k in 0..<a.count { sum += l[i, k] * l[j, k] }
				worst = Swift.max(worst, abs(sum - a[i][j]))
			}
		}
		return worst
	}

	@Test("A pivot of 1e-300 is refused, not factored")
	func tinyPivotThrows() throws {
		let a = try DenseMatrix([[1.0, 0.0], [0.0, 1e-300]])
		#expect(throws: MatrixError.notPositiveDefinite) { _ = try a.cholesky() }
	}

	@Test("A numerically singular matrix throws instead of returning a factor", arguments: [1.0, 1e8, 1e-8])
	func nearSingularThrows(scale: Double) throws {
		// Second pivot is 1e-14 of the first: far under 1.2e-10 relative.
		let a = try DenseMatrix([[scale, scale], [scale, scale * (1.0 + 1e-14)]])
		#expect(throws: MatrixError.notPositiveDefinite) { _ = try a.cholesky() }
	}

	@Test("A well-conditioned matrix factors at any overall scale", arguments: [1e-12, 1.0, 1e12])
	func scaleDoesNotChangeTheVerdict(scale: Double) throws {
		let raw = [[4.0, 2.0], [2.0, 3.0]]
		let scaled = raw.map { row in row.map { $0 * scale } }
		let l = try DenseMatrix(scaled).cholesky()
		#expect(reconstructionError(scaled, l) <= 1e-14 * scale)
	}

	@Test("An ill-conditioned but valid matrix (Hilbert, order 6, condition 1.5e7) still factors")
	func hilbertStillWorks() throws {
		let a = hilbert(6)
		let l = try DenseMatrix(a).cholesky()
		#expect(reconstructionError(a, l) < 1e-14)
	}

	@Test("choleskyDecomposition refuses the same near-singular matrix")
	func decompositionRefusesNearSingular() {
		#expect(throws: MatrixError.notPositiveDefinite) {
			_ = try choleskyDecomposition([[1.0, 1.0], [1.0, 1.0 + 1e-14]])
		}
		#expect(throws: MatrixError.notPositiveDefinite) {
			_ = try choleskyDecomposition([[1.0, 0.0], [0.0, 1e-300]])
		}
	}

	@Test("choleskyDecomposition factors a covariance in units of 1e-12 (an absolute floor refused it)")
	func decompositionIsScaleAware() throws {
		let raw = [[4.0, 2.0], [2.0, 3.0]]
		let scaled = raw.map { row in row.map { $0 * 1e-12 } }
		let l = try choleskyDecomposition(scaled)
		let expected = 2.0e-6   // sqrt(4e-12)
		#expect(abs(l[0][0] - expected) < 1e-18)
	}

	@Test("choleskyDecomposition still factors the Hilbert matrix of order 6")
	func decompositionHilbert() throws {
		let a = hilbert(6)
		let l = try choleskyDecomposition(a)
		var worst = 0.0
		for i in 0..<6 {
			for j in 0..<6 {
				var sum = 0.0
				for k in 0..<6 { sum += l[i][k] * l[j][k] }
				worst = Swift.max(worst, abs(sum - a[i][j]))
			}
		}
		#expect(worst < 1e-14)
	}
}
