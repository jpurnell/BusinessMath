//
//  CorrelationMatrix.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import Numerics

/// The absolute tolerance of the correlation-matrix checks and the pivot floor of the Cholesky decomposition: 524,288 units in
/// the last place of the type, `1.2e-10` for `Double` (it was the literal `1e-10`) and `5e-28` for a 34-digit decimal.
///
/// A correlation matrix has a unit diagonal, so an absolute tolerance is a relative one.
@usableFromInline
func matrixTolerance<T: Real>(_ type: T.Type) -> T {
	T.ulpOfOne * T(524_288)
}

/// The smallest pivot a Cholesky factorisation accepts: ``matrixTolerance(_:)`` times the largest
/// diagonal entry of the matrix being factored.
///
/// A pivot is a Schur complement, a quantity in the units of the diagonal, so what makes it
/// "numerically zero" is its size against the diagonal, not its size in absolute terms. A fixed
/// `1e-10` accepted a pivot of `1e-300` in ``DenseMatrix/cholesky()`` (no floor at all) and refused a
/// covariance matrix in units of `1e-12` in ``choleskyDecomposition(_:)`` (every pivot under the
/// floor). For a correlation matrix the largest diagonal entry is one, so this is the old floor
/// bit for bit there. A non-positive or NaN largest diagonal gives a NaN floor, which no pivot
/// exceeds, so the factorisation refuses it.
@usableFromInline
func choleskyPivotFloor<T: Real>(largestDiagonal: T) -> T {
	guard largestDiagonal > T.zero else { return T.nan }
	return matrixTolerance(T.self) * largestDiagonal
}

/// Validates whether a matrix is a valid correlation matrix.
///
/// A valid correlation matrix must satisfy several properties:
/// - Square matrix (n×n)
/// - Symmetric: matrix[i][j] == matrix[j][i]
/// - Unit diagonal: matrix[i][i] == 1.0 for all i
/// - Bounded values: -1.0 ≤ matrix[i][j] ≤ 1.0 for all i,j
/// - Positive semi-definite: all eigenvalues ≥ 0
///
/// ## Example
///
/// ```swift
/// let validMatrix = [
///     [1.0, 0.5],
///     [0.5, 1.0]
/// ]
/// print(isValidCorrelationMatrix(validMatrix))  // true
///
/// let invalidMatrix = [
///     [1.0, 1.5],  // correlation > 1.0
///     [1.5, 1.0]
/// ]
/// print(isValidCorrelationMatrix(invalidMatrix))  // false
/// ```
///
/// - Parameter matrix: A 2D array representing the correlation matrix
/// - Returns: `true` if the matrix is a valid correlation matrix, `false` otherwise
public func isValidCorrelationMatrix<T: Real>(_ matrix: [[T]]) -> Bool {
	// Check if matrix is empty
	guard !matrix.isEmpty else { return false }

	let n = matrix.count
	let tolerance: T = matrixTolerance(T.self)

	// Check if matrix is square
	guard matrix.allSatisfy({ $0.count == n }) else { return false }

	// Check if matrix is symmetric and has correct diagonal
	for i in 0..<n {
		// Check diagonal
		let diagonalGap: T = abs(matrix[i][i] - 1)
		guard diagonalGap < tolerance else { return false }

		for j in 0..<n {
			// Check bounds [-1, 1]
			guard matrix[i][j] >= -1 && matrix[i][j] <= 1 else { return false }

			// Check symmetry
			let asymmetry: T = abs(matrix[i][j] - matrix[j][i])
			guard asymmetry < tolerance else { return false }
		}
	}

	// Check positive semi-definite via Cholesky decomposition
	return isPositiveSemiDefinite(matrix)
}

/// Checks if a matrix is symmetric.
///
/// A matrix is symmetric if matrix[i][j] == matrix[j][i] for all i, j.
///
/// - Parameter matrix: A 2D array representing the matrix
/// - Returns: `true` if the matrix is symmetric, `false` otherwise
public func isSymmetric<T: Real>(_ matrix: [[T]]) -> Bool {
	guard !matrix.isEmpty else { return false }

	let n = matrix.count

	// Check if matrix is square
	guard matrix.allSatisfy({ $0.count == n }) else { return false }

	// Check symmetry
	for i in 0..<n {
		for j in 0..<n {
			let asymmetry: T = abs(matrix[i][j] - matrix[j][i])
			if asymmetry > matrixTolerance(T.self) {
				return false
			}
		}
	}

	return true
}

/// Checks if a matrix is positive semi-definite.
///
/// A matrix is positive semi-definite if all its eigenvalues are non-negative.
/// This is verified using Cholesky decomposition - if the decomposition succeeds,
/// the matrix is positive definite (and thus positive semi-definite).
///
/// - Parameter matrix: A 2D array representing the matrix
/// - Returns: `true` if the matrix is positive semi-definite, `false` otherwise
public func isPositiveSemiDefinite<T: Real>(_ matrix: [[T]]) -> Bool {
	guard !matrix.isEmpty else { return false }

	let n = matrix.count

	// Check if matrix is square
	guard matrix.allSatisfy({ $0.count == n }) else { return false }

	// Attempt Cholesky decomposition
	// If successful, matrix is positive definite
	do {
		_ = try choleskyDecomposition(matrix)
		return true
	} catch { // logging: Cholesky failure means matrix is not positive definite
		return false
	}
}

/// Error types for matrix operations.
public enum MatrixError: Error, Equatable {
	/// Matrix is not positive definite (required for Cholesky decomposition)
	case notPositiveDefinite

	/// Matrix is not square (required for certain operations)
	case notSquare

	/// Matrix dimensions are invalid (e.g., empty or jagged array)
	case invalidDimensions(expected: String, actual: String)

	/// Matrix is not symmetric
	case notSymmetric // LIVE: error case for matrix validation in Cholesky decomposition path

	/// Matrix is singular (determinant is zero, not invertible)
	case singularMatrix

	/// Dimensions are incompatible for the requested operation
	case dimensionMismatch(expected: String, actual: String)

	/// Decomposition failed
	case invalidDecomposition(reason: String)
}

/// Performs Cholesky decomposition on a symmetric positive definite matrix.
///
/// The Cholesky decomposition factors a matrix A into L × L^T, where L is a
/// lower triangular matrix. This is used for generating correlated random variables.
///
/// ## Algorithm
///
/// For a matrix A, computes L such that A = L × L^T:
/// - L[i][j] = 0 for j > i (lower triangular)
/// - L[i][i] = sqrt(A[i][i] - sum(L[i][k]^2 for k < i))
/// - L[i][j] = (A[i][j] - sum(L[i][k] × L[j][k] for k < j)) / L[j][j]
///
/// ## Example
///
/// ```swift
/// let matrix = [
///     [4.0, 2.0],
///     [2.0, 3.0]
/// ]
/// let L = try choleskyDecomposition(matrix)
/// // L = [[2.0, 0.0], [1.0, 1.414...]]
/// ```
///
/// - Parameter matrix: A symmetric positive definite matrix
/// - Returns: The lower triangular Cholesky factor L
/// - Throws: `MatrixError.notPositiveDefinite` if the matrix is not positive definite, or is
///   numerically singular (a pivot under about `1.2e-10` for `Double` times the largest diagonal entry, which is
///   the same floor `DenseMatrix.cholesky()` uses)
public func choleskyDecomposition<T: Real>(_ matrix: [[T]]) throws -> [[T]] {
	guard !matrix.isEmpty else {
		throw MatrixError.invalidDimensions(expected: "Non-empty matrix", actual: "Empty matrix")
	}

	let n = matrix.count

	// Check if matrix is square
	guard matrix.allSatisfy({ $0.count == n }) else {
		throw MatrixError.notSquare
	}

	// Initialize result matrix with zeros
	var largestDiagonal: T = matrix[0][0]
	for i in 1..<n where matrix[i][i] > largestDiagonal || matrix[i][i].isNaN {
		largestDiagonal = matrix[i][i]
	}
	let pivotFloor: T = choleskyPivotFloor(largestDiagonal: largestDiagonal)
	var L = Array(repeating: Array(repeating: T(0), count: n), count: n)

	// Perform Cholesky decomposition
	for i in 0..<n {
		for j in 0...i {
			var sum: T = 0

			if i == j {
				// Diagonal element
				for k in 0..<j {
					sum += L[j][k] * L[j][k]
				}

				let value = matrix[j][j] - sum

				// Check for positive definiteness
				guard value > pivotFloor else {
					throw MatrixError.notPositiveDefinite
				}

				L[j][j] = value.squareRoot()
			} else {
				// Off-diagonal element
				for k in 0..<j {
					sum += L[i][k] * L[j][k]
				}

				L[i][j] = (matrix[i][j] - sum) / L[j][j]
			}
		}
	}

	return L
}
