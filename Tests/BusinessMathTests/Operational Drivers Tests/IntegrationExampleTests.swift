//
//  IntegrationExampleTests.swift
//  BusinessMath
//
//  Created by Justin Purnell on 10/15/25.
//

import Foundation
import Testing
@testable import BusinessMath

/// # Integration Example Tests
///
/// These tests demonstrate how to use the complete SaaS financial model
/// and serve as both verification and documentation.
///
/// ## How the stochastic tests are pinned
///
/// Every random draw comes from a seeded `Xoshiro256StarStar` (SwiftDeterminism) with a
/// literal seed, so a run is the same run on every machine. Because the outcome is then a
/// fixed number, each bound is *derived*, never guessed:
///
/// - the **expected value** comes from the model's stated parameters (1,000 base users,
///   30% annual growth, 15% Q4 boost, 10% uncertainty, triangular $80/$100/$120 price,
///   1 employee per 50 users, $10k +/- $1k salary, $50k fixed costs);
/// - the **tolerance** is four standard errors of the statistic at the sample size used,
///   with the per-draw standard deviation worked out from those parameters in the comment
///   beside each test (`standardErrorSigmas`, in `Support/SeededSampleChecks.swift`).
///
/// A seed makes the run reproducible; it does not make a loose bound correct. The
/// tolerances are what let a changed model parameter turn a test red.
@Suite("Integration Example Tests")
struct IntegrationExampleTests {

	/// One draw from a model driver, from the supplied generator.
	private func draw<D: SeedableDriver>(
		_ driver: D,
		_ period: Period,
		_ generator: inout Xoshiro256StarStar
	) throws -> Double where D.Value == Double {
		try driver.sample(for: period, using: &generator)
	}

	// MARK: - Basic Model Creation

	@Test("Create SaaS financial model")
	func createModel() {
		let model = SaaSFinancialModel()

		// Verify all drivers are initialized
		#expect(model.users.name.contains("Users"))
		#expect(model.pricePerUser.name.contains("Price"))
		#expect(model.revenue.name.contains("×"))
		#expect(model.profit.name.contains("-") || model.profit.name.contains("+"))
	}

	// MARK: - Single Period Sampling

	@Test("Sample all model components for a single period")
	func sampleSinglePeriod() throws {
		let model = SaaSFinancialModel()
		let q1 = Period.quarter(year: 2025, quarter: 1)
		let sampleCount = 100
		var generator = Xoshiro256StarStar(seed: 2_026_1209_01)

		var users: [Double] = []
		var prices: [Double] = []
		var revenues: [Double] = []
		var fixed: [Double] = []
		var variable: [Double] = []
		var headcounts: [Double] = []
		var payrolls: [Double] = []
		var totalCosts: [Double] = []
		var profits: [Double] = []

		for _ in 0..<sampleCount {
			let usersDraw = try draw(model.users, q1, &generator)
			// Verify per-sample constraints (must hold for every draw)
			#expect(usersDraw >= 0.0, "Users must be non-negative")
			#expect(usersDraw.isEqual(to: usersDraw.rounded()), "Users should be integer")

			let priceDraw = try draw(model.pricePerUser, q1, &generator)
			#expect(priceDraw >= 80.0 && priceDraw <= 120.0, "Price in triangular range")

			let headcountDraw = try draw(model.headcount, q1, &generator)
			#expect(headcountDraw >= 0.0, "Headcount must be non-negative")
			#expect(headcountDraw.isEqual(to: headcountDraw.rounded()), "Headcount should be integer")

			users.append(usersDraw)
			prices.append(priceDraw)
			headcounts.append(headcountDraw)
			revenues.append(try draw(model.revenue, q1, &generator))
			fixed.append(try draw(model.fixedCosts, q1, &generator))
			variable.append(try draw(model.variableCosts, q1, &generator))
			payrolls.append(try draw(model.payroll, q1, &generator))
			totalCosts.append(try draw(model.totalCosts, q1, &generator))
			profits.append(try draw(model.profit, q1, &generator))
		}

		// Expected means and per-draw standard deviations, from the model's parameters.
		// Users ~ N(1000, 100). Price ~ Triangular(80, 100, 120): variance
		// (a^2+b^2+c^2-ab-ac-bc)/18 = 1200/18, sd 8.165.
		// Revenue = U*P, independent: var = (sU^2+mU^2)(sP^2+mP^2) - (mU*mP)^2 = 1.6733e8, sd 12,936.
		// Variable = 20*U: mean 20,000, sd 2,000. Headcount = round(U'/50): mean 20, sd ~2.02.
		// Payroll = H*S, S ~ N(10000, 1000): var = (sH^2+mH^2)(sS^2+mS^2) - (mH*mS)^2 = 8.12e8, sd 28,497.
		// Total = fixed + variable + payroll: mean 270,000, sd sqrt(4e6+8.12e8) = 28,568.
		// Profit = revenue - total: mean -170,000, sd sqrt(1.6733e8+8.16e8) = 31,368.
		#expect(meanIsNear(mean(users), 1_000.0, perDrawSD: 100.0, draws: sampleCount), "mean users")
		#expect(meanIsNear(mean(prices), 100.0, perDrawSD: 8.165, draws: sampleCount), "mean price")
		#expect(meanIsNear(mean(revenues), 100_000.0, perDrawSD: 12_936.0, draws: sampleCount), "mean revenue")
		// Fixed costs carry no uncertainty and no growth in the base year: exactly $50k.
		#expect(fixed.allSatisfy { $0.isEqual(to: 50_000.0) }, "Fixed costs are exactly $50k in 2025")
		#expect(meanIsNear(mean(variable), 20_000.0, perDrawSD: 2_000.0, draws: sampleCount), "mean variable costs")
		#expect(meanIsNear(mean(headcounts), 20.0, perDrawSD: 2.02, draws: sampleCount), "mean headcount")
		#expect(meanIsNear(mean(payrolls), 200_000.0, perDrawSD: 28_497.0, draws: sampleCount), "mean payroll")
		#expect(meanIsNear(mean(totalCosts), 270_000.0, perDrawSD: 28_568.0, draws: sampleCount), "mean total costs")
		#expect(meanIsNear(mean(profits), -170_000.0, perDrawSD: 31_368.0, draws: sampleCount), "mean profit")
	}

	// MARK: - Deterministic Projection

	/// Re-enabled: the `.disabled` string was this test's missing display name.
	///
	/// "Project deterministic path over multiple periods" is a description of what the
	/// test does, not a reason not to run it — the argument went to the wrong label.
	@Test("A deterministic projection returns all nine components over four quarters")
	func deterministicProjection() throws {
		let model = SaaSFinancialModel()
		let quarters = Period.year(2025).quarters()

		// Project all components
		let projections = model.projectDeterministic(periods: quarters)

		// Verify all components present
		#expect(projections["users"]?.count == 4)
		#expect(projections["pricePerUser"]?.count == 4)
		#expect(projections["revenue"]?.count == 4)
		#expect(projections["fixedCosts"]?.count == 4)
		#expect(projections["variableCosts"]?.count == 4)
		#expect(projections["headcount"]?.count == 4)
		#expect(projections["payroll"]?.count == 4)
		#expect(projections["totalCosts"]?.count == 4)
		#expect(projections["profit"]?.count == 4)

		// Verify each has correct number of periods
		for (_, timeSeries) in projections {
			#expect(timeSeries.count == 4, "Should have 4 quarters")
		}

		// The two band assertions that stood here — Q1 users within ±20% of 1000, Q4 within
		// ±20% of 1150 — were single unseeded draws from a 10%-uncertainty driver, so each
		// was roughly a two-sigma claim and the pair failed about one run in eleven. The
		// quality gate caught one on the first full run after this test was re-enabled.
		// `projectDeterministic` takes no seed, so the draw cannot be pinned; what it can be
		// asked for is the property every draw shares. The growth claim it was reaching for
		// is made on expected values instead, in the Monte Carlo test below, which is where
		// this file's own note said it belonged.
		let usersTS = try #require(projections["users"])
		let q1Users = try #require(usersTS[quarters[0]])
		let q4Users = try #require(usersTS[quarters[3]])

		#expect(q1Users > 0, "Q1 drew \(q1Users) users")
		#expect(q4Users > 0, "Q4 drew \(q4Users) users")
		#expect(q1Users.isFinite && q4Users.isFinite, "drew \(q1Users) and \(q4Users)")

		// Verify growth in fixed costs (inflation) - this IS deterministic
		let fixedCostsTS = try #require(projections["fixedCosts"])
		let q1Fixed = try #require(fixedCostsTS[quarters[0]])
		let q4Fixed = try #require(fixedCostsTS[quarters[3]])
		#expect(q4Fixed >= q1Fixed, "Fixed costs should grow with inflation")

		// Verify profit varies across quarters
		let profitTS = try #require(projections["profit"])
		let q1Profit = try #require(profitTS[quarters[0]])
		let q4Profit = try #require(profitTS[quarters[3]])
		// Profit will vary based on revenue (seasonal) vs costs (more stable)
		// Just verify both are finite
		#expect(q1Profit.isFinite && q4Profit.isFinite, "Profits should be finite")
	}

	@Test("Verify Q4 seasonal boost in expected values")
	func verifyQ4SeasonalBoostInExpectedValues() throws {
		let model = SaaSFinancialModel()
		let quarters = Period.year(2025).quarters()

		// Run a seeded Monte Carlo to get expected values (which eliminates random variation)
		let iterations = 5_000
		let results = try model.projectMonteCarlo(periods: quarters, iterations: iterations, seed: 2_026_1209_02)
		let usersResults = try #require(results["users"])

		// Use expected values (mean) for comparison
		let q1UsersMean = try #require(usersResults.statistics[quarters[0]]).mean
		let q4UsersMean = try #require(usersResults.statistics[quarters[3]]).mean

		// Q4 should have 15% more users than Q1 (seasonal boost): expected Q1 1000, Q4 1150.
		#expect(q4UsersMean > q1UsersMean, "Q4 expected users should be higher than Q1")

		// Each quarter's mean averages `iterations` draws with cv 0.10 (sd is 10% of the mean
		// in every quarter), so the ratio's standard error follows from the model's 10%.
		let boost = (q4UsersMean - q1UsersMean) / q1UsersMean
		let boostSE = ratioStandardError(ratio: 1.15, cv: 0.10, draws: iterations)
		#expect(statisticIsNear(boost, 0.15, standardError: boostSE), "Q4 boost over Q1")
	}

	// MARK: - Monte Carlo Simulation

	/// Re-enabled: same misplaced argument as the deterministic projection above.
	///
	/// The assertions are ordering and finiteness claims — p5 < p25 < p50 < p75 < p95 holds
	/// for any sample by construction — so a thousand unseeded iterations cannot make them
	/// flake.
	@Test("A thousand-iteration Monte Carlo gives ordered percentiles and finite statistics")
	func monteCarloSimulation() throws {
		let model = SaaSFinancialModel()
		let quarters = Period.year(2025).quarters()

		// Run a seeded Monte Carlo with 1000 iterations (reduced for test speed)
		let iterations = 1_000
		let results = try model.projectMonteCarlo(periods: quarters, iterations: iterations, seed: 2_026_1209_03)

		// Verify all components present and analyze Q1 profit
		let q1 = quarters[0]
		let profitResults = try #require(results["profit"])
		let _ = try #require(results["revenue"])
		let _ = try #require(results["totalCosts"])
		let profitStats = try #require(profitResults.statistics[q1])
		let profitPctiles = try #require(profitResults.percentiles[q1])

		// Verify statistics are reasonable. Q1 profit = revenue - total costs, expected
		// 100,000 - 270,000 = -170,000 with per-draw sd sqrt(1.6733e8 + 8.16e8) = 31,368
		// (derivation in `sampleSinglePeriod`).
		#expect(profitStats.mean.isFinite, "Mean should be finite")
		#expect(meanIsNear(profitStats.mean, -170_000.0, perDrawSD: 31_368.0, draws: iterations), "Q1 mean profit")
		#expect(profitStats.stdDev > 0.0, "Should have uncertainty")

		// Verify percentile ordering
		#expect(profitPctiles.p5 < profitPctiles.p25)
		#expect(profitPctiles.p25 < profitPctiles.p50)
		#expect(profitPctiles.p50 < profitPctiles.p75)
		#expect(profitPctiles.p75 < profitPctiles.p95)

		// Verify mean is reasonably close to median (not heavily skewed)
		let meanMedianDiff = abs(profitStats.mean - profitPctiles.p50)
		#expect(meanMedianDiff < profitStats.stdDev * 2.0, "Mean should be reasonably close to median")
	}

	// MARK: - Uncertainty Analysis

	@Test("Analyze profit uncertainty across quarters")
	func profitUncertainty() throws {
		let model = SaaSFinancialModel()
		let quarters = Period.year(2025).quarters()

		// Run a seeded Monte Carlo
		let results = try model.projectMonteCarlo(periods: quarters, iterations: 5_000, seed: 2_026_1209_04)
		let profitResults = try #require(results["profit"])

		// Compare uncertainty across quarters
		var stdDevs: [Double] = []
		for quarter in quarters {
			let stats = try #require(profitResults.statistics[quarter])
			stdDevs.append(stats.stdDev)
		}

		// Verify all quarters have uncertainty
		for stdDev in stdDevs {
			#expect(stdDev > 0.0, "Each quarter should have uncertainty")
		}

		// Q4 might have higher absolute uncertainty due to scale
		// but coefficient of variation should be similar
	}

	// MARK: - Growth Validation

	@Test("Validate 30% annual user growth")
	func validateUserGrowth() throws {
		let model = SaaSFinancialModel()

		// Compare Q1 2025 vs Q1 2026
		let q1_2025 = Period.quarter(year: 2025, quarter: 1)
		let q1_2026 = Period.quarter(year: 2026, quarter: 1)

		// Sample many times and average (to reduce random variation)
		let sampleCount = 1_000
		var generator = Xoshiro256StarStar(seed: 2_026_1209_09)
		var users2025: [Double] = []
		var users2026: [Double] = []
		for _ in 0..<sampleCount {
			users2025.append(try draw(model.users, q1_2025, &generator))
			users2026.append(try draw(model.users, q1_2026, &generator))
		}

		// Growth is 30% by construction (1.30 per year); each quarter has cv 0.10.
		let growthRate = (mean(users2026) - mean(users2025)) / mean(users2025)
		let growthSE = ratioStandardError(ratio: 1.30, cv: 0.10, draws: sampleCount)
		#expect(statisticIsNear(growthRate, 0.30, standardError: growthSE), "annual user growth")
	}

	// MARK: - Seasonality Validation

	@Test("Validate Q4 seasonal boost")
	func validateSeasonality() throws {
		let model = SaaSFinancialModel()

		let q1 = Period.quarter(year: 2025, quarter: 1)
		let q4 = Period.quarter(year: 2025, quarter: 4)

		// Sample many times to get stable averages
		let sampleCount = 1_000
		var generator = Xoshiro256StarStar(seed: 2_026_1209_10)
		var q1Users: [Double] = []
		var q4Users: [Double] = []
		for _ in 0..<sampleCount {
			q1Users.append(try draw(model.users, q1, &generator))
			q4Users.append(try draw(model.users, q4, &generator))
		}

		// Q4 carries a 15% seasonal boost by construction; each quarter has cv 0.10.
		// (The earlier 100-draw version asserted > 0.10 and drew 0.0943 on CI: its
		// standard error was 0.016, so a 0.10 floor sat 3 standard errors below truth.)
		let boost = (mean(q4Users) - mean(q1Users)) / mean(q1Users)
		let boostSE = ratioStandardError(ratio: 1.15, cv: 0.10, draws: sampleCount)
		#expect(statisticIsNear(boost, 0.15, standardError: boostSE), "Q4 seasonal boost")
	}

	// MARK: - Constraint Validation

	@Test("Validate users and headcount are positive integers")
	func validateConstraints() throws {
		let model = SaaSFinancialModel()
		let period = Period.quarter(year: 2025, quarter: 1)
		var generator = Xoshiro256StarStar(seed: 2_026_1209_11)

		// Sample 100 times
		for _ in 0..<100 {
			let users = try draw(model.users, period, &generator)
			let headcount = try draw(model.headcount, period, &generator)

			// Must be positive
			#expect(users >= 0.0, "Users must be non-negative")
			#expect(headcount >= 0.0, "Headcount must be non-negative")

			// Must be integers
			#expect(users.isEqual(to: users.rounded()), "Users must be integer")
			#expect(headcount.isEqual(to: headcount.rounded()), "Headcount must be integer")
		}
	}

	@Test("Validate price per user is in triangular range")
	func validatePriceRange() throws {
		let model = SaaSFinancialModel()
		let period = Period.quarter(year: 2025, quarter: 1)
		var generator = Xoshiro256StarStar(seed: 2_026_1209_12)

		// Sample 100 times
		for _ in 0..<100 {
			let price = try draw(model.pricePerUser, period, &generator)

			// Must be in [$80, $120] range: the triangular distribution's support
			#expect(price >= 80.0, "Price should be at least $80")
			#expect(price <= 120.0, "Price should be at most $120")
			#expect(price > 0.0, "Price must be positive")
		}
	}

	// MARK: - Reasonable Value Ranges

	@Test("Verify revenue is in reasonable range")
	func verifyRevenueRange() throws {
		let model = SaaSFinancialModel()
		let period = Period.quarter(year: 2025, quarter: 1)
		var generator = Xoshiro256StarStar(seed: 2_026_1209_13)

		// Revenue = Users (N(1000, 100)) x Price (Triangular 80/100/120): mean $100,000,
		// sd $12,936 (derivation in `sampleSinglePeriod`). The tails are not bounded in
		// principle, so the per-draw check is mean +/- 6 sd (a 6 sd excursion has probability
		// of order 1e-9 per draw), and the mean is checked to four standard errors.
		let sampleCount = 100
		let sd = 12_936.0
		let lower: Double = 100_000.0 - 6.0 * sd
		let upper: Double = 100_000.0 + 6.0 * sd
		var revenues: [Double] = []
		for _ in 0..<sampleCount {
			let revenue = try draw(model.revenue, period, &generator)
			#expect(revenue >= lower, "Revenue \(revenue) below \(lower)")
			#expect(revenue <= upper, "Revenue \(revenue) above \(upper)")
			#expect(revenue > 0.0, "Revenue must be positive")
			revenues.append(revenue)
		}
		#expect(meanIsNear(mean(revenues), 100_000.0, perDrawSD: sd, draws: sampleCount), "mean revenue")
	}

	@Test("Verify total costs are in reasonable range")
	func verifyTotalCostsRange() throws {
		let model = SaaSFinancialModel()
		let period = Period.quarter(year: 2025, quarter: 1)
		var generator = Xoshiro256StarStar(seed: 2_026_1209_14)

		// Payroll = headcount x salary is a product of two random variables, so a single
		// draw has a long tail. Fixed ($50k) + Variable (1000 x $20 = $20k) + Payroll
		// (20 x $10k = $200k) = $270k expected, sd 28,568 (derivation in
		// `sampleSinglePeriod`). Per draw, only distribution-agnostic invariants are asserted
		// (positivity and a ceiling far above the mean); the mean is checked to four
		// standard errors.
		let sampleCount = 100
		var costs: [Double] = []
		for _ in 0..<sampleCount {
			let cost = try draw(model.totalCosts, period, &generator)
			#expect(cost > 0.0, "Costs must be positive")
			#expect(cost < 1_000_000.0, "Costs must not be absurd (mean is ~$270k)")
			costs.append(cost)
		}
		#expect(meanIsNear(mean(costs), 270_000.0, perDrawSD: 28_568.0, draws: sampleCount), "mean total costs")
	}

	// MARK: - Real-World Scenario Testing

	@Test("Model statistics are reasonable")
	func modelStatisticsReasonable() throws {
		let model = SaaSFinancialModel()
		let quarters = Period.year(2025).quarters()

		// Run a seeded Monte Carlo
		let results = try model.projectMonteCarlo(periods: quarters, iterations: 5_000, seed: 2_026_1209_05)
		let profitResults = try #require(results["profit"])

		// Check each quarter produces finite statistics
		for quarter in quarters {
			let stats = try #require(profitResults.statistics[quarter])
			let pctiles = try #require(profitResults.percentiles[quarter])

			// Verify all statistics are finite
			#expect(stats.mean.isFinite, "\(quarter.label) mean should be finite")
			#expect(stats.stdDev >= 0.0, "\(quarter.label) stdDev should be non-negative")
			#expect(pctiles.p5.isFinite && pctiles.p95.isFinite, "Percentiles should be finite")

			// Note: This model may not be profitable on average (high payroll costs)
			// The purpose is to demonstrate the framework, not to be a realistic business model
		}
	}

	@Test("Revenue grows faster than costs")
	func revenueGrowthVsCostGrowth() throws {
		let model = SaaSFinancialModel()
		let quarters = Period.year(2025).quarters()

		// Run a seeded Monte Carlo to get expected values (not random samples)
		let iterations = 5_000
		let results = try model.projectMonteCarlo(periods: quarters, iterations: iterations, seed: 2_026_1209_06)

		let revenueResults = try #require(results["revenue"])
		let costsResults = try #require(results["totalCosts"])

		// Use expected values (mean) for growth comparison
		let q1RevenueMean = try #require(revenueResults.statistics[quarters[0]]).mean
		let q4RevenueMean = try #require(revenueResults.statistics[quarters[3]]).mean
		let q1CostsMean = try #require(costsResults.statistics[quarters[0]]).mean
		let q4CostsMean = try #require(costsResults.statistics[quarters[3]]).mean

		let revenueGrowth = (q4RevenueMean - q1RevenueMean) / q1RevenueMean
		let costGrowth = (q4CostsMean - q1CostsMean) / q1CostsMean

		// Revenue should grow faster than costs (due to Q4 seasonal boost in users)
		// Q4 users get 15% boost, which drives revenue up more than costs
		// (variable costs also increase, but payroll is less sensitive to short-term user changes)
		#expect(revenueGrowth > costGrowth, "Expected revenue growth should outpace expected cost growth")

		// Expected values from the parameters. Revenue: 115,000 / 100,000 - 1 = 0.15.
		// Total costs: Q1 50,000 + 20,000 + 200,000 = 270,000; Q4 50,000 + 23,000 + 230,000
		// = 303,000, growth 33,000 / 270,000 = 0.12222. The gap is 0.02778.
		// Standard errors (delta method, relative sd per draw: revenue 12,936 / 100,000 = 0.1294,
		// total costs 28,568 / 270,000 = 0.1058, treated as equal across quarters):
		// revenue growth 1.15 * 0.1294 * sqrt(2/n), cost growth 1.2222 * 0.1058 * sqrt(2/n);
		// the two runs are independent so their variances add.
		let revenueSE = ratioStandardError(ratio: 1.15, cv: 0.1294, draws: iterations)
		let costSE = ratioStandardError(ratio: 33_000.0 / 270_000.0 + 1.0, cv: 0.1058, draws: iterations)
		let gapSE = (revenueSE * revenueSE + costSE * costSE).squareRoot()
		let observedGap: Double = revenueGrowth - costGrowth
		let expectedGap: Double = 0.15 - 33_000.0 / 270_000.0
		#expect(statisticIsNear(observedGap, expectedGap, standardError: gapSE), "revenue growth minus cost growth")
	}

	@Test("Headcount scales with user base")
	func headcountScaling() throws {
		let model = SaaSFinancialModel()
		let period = Period.quarter(year: 2025, quarter: 1)
		var generator = Xoshiro256StarStar(seed: 2_026_1209_15)

		// Sample many times
		let sampleCount = 1_000
		var ratios: [Double] = []
		for _ in 0..<sampleCount {
			let users = try draw(model.users, period, &generator)
			let headcount = try draw(model.headcount, period, &generator)

			if headcount > 0 {
				let ratio = users / headcount
				ratios.append(ratio)
			}
		}
		try #require(ratios.count == sampleCount, "no draw should have zero headcount")

		// The model staffs 1 employee per 50 users, so the ratio is centred on 50. The two
		// draws are independent (headcount samples its own users), which makes this the ratio
		// of independent U ~ N(1000, 100) and H ~ mean 20, sd 2.02. E[U/H] = E[U] E[1/H] and
		// E[1/H] = (1/20)(1 + sH^2/mH^2) to second order = 0.05 * 1.0102, so the expected
		// ratio is 50.51; its sd is 50 * sqrt(0.1^2 + 0.101^2) = 7.1.
		let expectedRatio = 50.0 * (1.0 + (2.02 * 2.02) / (20.0 * 20.0))
		#expect(meanIsNear(mean(ratios), expectedRatio, perDrawSD: 7.1, draws: sampleCount), "users per employee")
	}

	// MARK: - Time Series Extraction

	@Test("Extract time series at different confidence levels")
	func extractTimeSeries() throws {
		let model = SaaSFinancialModel()
		let quarters = Period.year(2025).quarters()

		// Run a seeded Monte Carlo
		let results = try model.projectMonteCarlo(periods: quarters, iterations: 5_000, seed: 2_026_1209_07)
		let profitResults = try #require(results["profit"])

		// Extract different scenarios
		let expectedProfit = profitResults.expected()
		let medianProfit = profitResults.median()
		let p5Profit = profitResults.percentile(0.05)
		let p95Profit = profitResults.percentile(0.95)

		// Verify each has 4 quarters
		#expect(expectedProfit.count == 4)
		#expect(medianProfit.count == 4)
		#expect(p5Profit.count == 4)
		#expect(p95Profit.count == 4)

		// Verify ordering for Q1
		let q1 = quarters[0]
		let q1P5 = try #require(p5Profit[q1])
		let q1Median = try #require(medianProfit[q1])
		let q1Mean = try #require(expectedProfit[q1])
		let q1P95 = try #require(p95Profit[q1])

		#expect(q1P5 < q1Median, "P5 should be less than median")
		#expect(q1Median < q1P95, "Median should be less than P95")
		#expect(abs(q1Mean - q1Median) < q1P95 - q1P5, "Mean should be near median")
	}

	// MARK: - Documentation Example

	@Test("Run complete example from documentation")
	func documentationExample() throws {
		// Create the model
		let model = SaaSFinancialModel()

		// Project over 4 quarters
		let quarters = Period.year(2025).quarters()

		// Run a seeded Monte Carlo simulation (reduced iterations for test speed)
		let profitProjection = DriverProjection(driver: model.profit, periods: quarters)
		let results = try profitProjection.projectMonteCarlo(iterations: 1_000, seed: 2_026_1209_08)

		// Analyze uncertainty for each quarter
		for quarter in quarters {
			let stats = try #require(results.statistics[quarter])
			let pctiles = try #require(results.percentiles[quarter])

			// Verify we can access all the data
			#expect(stats.mean.isFinite)
			#expect(stats.stdDev >= 0.0)
			#expect(pctiles.p5.isFinite)
			#expect(pctiles.p50.isFinite)
			#expect(pctiles.p95.isFinite)

			// Basic sanity checks
			#expect(pctiles.p5 < pctiles.p95, "P5 should be less than P95")
		}
	}
}
