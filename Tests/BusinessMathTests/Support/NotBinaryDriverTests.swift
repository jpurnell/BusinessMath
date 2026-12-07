import Numerics
import Testing
@testable import BusinessMath

/// Drivers carry money, so they must work for a `Real` number that is not binary, and must keep
/// giving `Double` callers the values they gave before.
@Suite("Drivers without binary floating point")
struct NotBinaryDriverTests {

    private let quarters = Period.year(2025).quarters()

    @Test("A Double converts to a Real value without changing it",
          arguments: [0.0, 1.0, -2.5, 0.1, 1e-10, 123_456.789, 4.9e300, 0.9999999999999999])
    func convertsExactly(input: Double) {
        let converted: NotBinary = realValue(of: input)
        #expect(converted.value.bitPattern == input.bitPattern)
        let narrowed: Float = realValue(of: input)
        let expected = Float(input)
        #expect(narrowed.bitPattern == expected.bitPattern)
    }

    @Test("Non-finite values and negative zero survive conversion")
    func convertsSpecials() {
        let nan: NotBinary = realValue(of: .nan)
        let low: NotBinary = realValue(of: -.infinity)
        let negativeZero: NotBinary = realValue(of: -0.0)
        #expect(nan.isNaN)
        #expect(low.value == -Double.infinity)
        #expect(negativeZero.sign == .minus)
    }

    @Test("Growth compounds in the money type")
    func growth() {
        let driver = TimeVaryingDriver<NotBinary>.withGrowth(
            name: "Costs", baseValue: 50_000, annualGrowthRate: NotBinary(0.03), baseYear: 2023)
        let value = driver.sample(for: quarters[0])
        let expected = 50_000.0 * Double.pow(1.03, 2.0)
        #expect(value.value == expected)
    }

    @Test("Seasonality applies in the money type")
    func seasonality() {
        let driver = TimeVaryingDriver<NotBinary>.withSeasonality(
            name: "Sales", baseValue: 100_000, q4Multiplier: NotBinary(1.3))
        let value = driver.sample(for: quarters[3])
        let expected = 100_000.0 * 1.3
        #expect(value.value == expected)
    }

    @Test("A seeded normal driver draws the same stream for either type")
    func seededNormal() throws {
        let money = ProbabilisticDriver<NotBinary>.normal(name: "R", mean: 1_000, stdDev: 50)
        var generator = Xoshiro256StarStar(seed: 42)
        var reference = Xoshiro256StarStar(seed: 42)
        for _ in 0..<20 {
            let drawn = try money.sample(for: quarters[0], using: &generator)
            let expected = DistributionNormal(1_000, 50).next(using: &reference)
            #expect(drawn.value == expected)
        }
    }

    @Test("Seeded uniform and triangular drivers match the Double distributions")
    func seededOthers() throws {
        let uniform = ProbabilisticDriver<NotBinary>.uniform(name: "U", min: 10, max: 30)
        let triangular = ProbabilisticDriver<NotBinary>.triangular(name: "T", low: 1, high: 9, base: 3)
        var generator = Xoshiro256StarStar(seed: 7)
        var reference = Xoshiro256StarStar(seed: 7)
        for _ in 0..<20 {
            let u = try uniform.sample(for: quarters[0], using: &generator)
            let uExpected = DistributionUniform(10, 30).next(using: &reference)
            #expect(u.value == uExpected)
            let t = try triangular.sample(for: quarters[0], using: &generator)
            let tExpected = DistributionTriangular(low: 1, high: 9, base: 3).next(using: &reference)
            #expect(t.value == tExpected)
        }
    }

    @Test("Monte Carlo money summaries match the Double summaries")
    func projectionSummaries() throws {
        let money = DriverProjection(
            driver: ProbabilisticDriver<NotBinary>.normal(name: "R", mean: 1_000, stdDev: 50),
            periods: quarters)
        let plain = DriverProjection(
            driver: ProbabilisticDriver<Double>.normal(name: "R", mean: 1_000, stdDev: 50),
            periods: quarters)
        let moneyResults = try money.projectMonteCarlo(iterations: 500, seed: 11)
        let plainResults = try plain.projectMonteCarlo(iterations: 500, seed: 11)

        let means = moneyResults.expected().valuesArray.map { $0.value }
        let spreads = moneyResults.standardDeviation().valuesArray.map { $0.value }
        let upper = moneyResults.percentile(0.95).valuesArray.map { $0.value }
        let middle = moneyResults.median().valuesArray.map { $0.value }

        let expectedMeans = quarters.map { plainResults.statistics[$0]?.mean ?? .nan }
        let expectedSpreads = quarters.map { plainResults.statistics[$0]?.stdDev ?? .nan }
        let expectedUpper = quarters.map { plainResults.percentiles[$0]?.percentile(0.95) ?? .nan }
        let expectedMiddle = quarters.map { plainResults.percentiles[$0]?.percentile(0.50) ?? .nan }

        #expect(means.map { $0.bitPattern } == expectedMeans.map { $0.bitPattern })
        #expect(spreads.map { $0.bitPattern } == expectedSpreads.map { $0.bitPattern })
        #expect(upper.map { $0.bitPattern } == expectedUpper.map { $0.bitPattern })
        #expect(middle.map { $0.bitPattern } == expectedMiddle.map { $0.bitPattern })
        // The Double summaries exist for every type, and here read the same samples exactly.
        let summaryMeans = quarters.map { moneyResults.statistics[$0]?.mean ?? .nan }
        #expect(summaryMeans.map { $0.bitPattern } == expectedMeans.map { $0.bitPattern })
    }
}
