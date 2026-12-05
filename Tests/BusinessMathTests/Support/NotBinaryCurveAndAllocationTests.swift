import Numerics
import Testing
@testable import BusinessMath

/// Curves, portfolio weights, capital budgets and credit processes are money paths, so each
/// must accept a `Real` number that is not binary.
@Suite("Curves, vectors and allocation without binary floating point")
struct NotBinaryCurveAndAllocationTests {

    private let xs: [NotBinary] = [0, 1, 2, 3, 4]
    private let ys: [NotBinary] = [1, 2, 4, 8, 16]

    @Test("Every scalar interpolator accepts the type and matches Double")
    func scalarInterpolators() throws {
        let dx: [Double] = [0, 1, 2, 3, 4]
        let dy: [Double] = [1, 2, 4, 8, 16]
        let at: NotBinary = NotBinary(2.5)

        let money: [Double] = [
            try LinearInterpolator(xs: xs, ys: ys)(at).value,
            try CubicSplineInterpolator(xs: xs, ys: ys)(at).value,
            try PCHIPInterpolator(xs: xs, ys: ys)(at).value,
            try AkimaInterpolator(xs: xs, ys: ys)(at).value,
            try CatmullRomInterpolator(xs: xs, ys: ys)(at).value,
            try BSplineInterpolator(xs: xs, ys: ys)(at).value,
            try BarycentricLagrangeInterpolator(xs: xs, ys: ys)(at).value,
            try NearestNeighborInterpolator(xs: xs, ys: ys)(at).value,
            try PreviousValueInterpolator(xs: xs, ys: ys)(at).value,
            try NextValueInterpolator(xs: xs, ys: ys)(at).value
        ]
        let plain: [Double] = [
            try LinearInterpolator(xs: dx, ys: dy)(2.5),
            try CubicSplineInterpolator(xs: dx, ys: dy)(2.5),
            try PCHIPInterpolator(xs: dx, ys: dy)(2.5),
            try AkimaInterpolator(xs: dx, ys: dy)(2.5),
            try CatmullRomInterpolator(xs: dx, ys: dy)(2.5),
            try BSplineInterpolator(xs: dx, ys: dy)(2.5),
            try BarycentricLagrangeInterpolator(xs: dx, ys: dy)(2.5),
            try NearestNeighborInterpolator(xs: dx, ys: dy)(2.5),
            try PreviousValueInterpolator(xs: dx, ys: dy)(2.5),
            try NextValueInterpolator(xs: dx, ys: dy)(2.5)
        ]
        let moneyBits = money.map { $0.bitPattern }
        let plainBits = plain.map { $0.bitPattern }
        #expect(moneyBits == plainBits)
    }

    @Test("Vector types hold the type")
    func vectors() {
        let weights = VectorN<NotBinary>([1, 2, 3])
        let total = weights.dot(weights)
        #expect(total.value == 14)
        let pair = Vector2D<NotBinary>(x: 3, y: 4)
        let length = pair.norm
        #expect(length.value == 5)
    }

    @Test("Risk parity weighs assets in the type")
    func riskParity() {
        let periods = Period.year(2025).quarters()
        let steady: [Double] = [0.01, 0.02, 0.01, 0.02]
        let swinging: [Double] = [0.08, -0.05, 0.06, -0.02]
        let moneyReturns = [steady, swinging].map { values in
            TimeSeries(periods: periods, values: values.map { NotBinary($0) })
        }
        let plainReturns = [steady, swinging].map { values in
            TimeSeries(periods: periods, values: values)
        }
        let money = RiskParityOptimizer<NotBinary>().optimize(assets: ["A", "B"], returns: moneyReturns)
        let plain = RiskParityOptimizer<Double>().optimize(assets: ["A", "B"], returns: plainReturns)
        let moneyBits = money.weights.map { $0.value.bitPattern }
        let plainBits = plain.weights.map { $0.bitPattern }
        #expect(moneyBits == plainBits)
        #expect(money.weights.count == 2)
    }

    @Test("Capital allocation selects whole projects from a budget in the type")
    func capitalAllocation() throws {
        typealias Optimizer = CapitalAllocationOptimizer<NotBinary>
        let projects = [
            Optimizer.Project(name: "A", npv: 60, capitalRequired: 10),
            Optimizer.Project(name: "B", npv: 100, capitalRequired: 20),
            Optimizer.Project(name: "C", npv: 120, capitalRequired: 30)
        ]
        let result = Optimizer().optimizeIntegerProjects(projects: projects, budget: NotBinary(50.75))
        let names = result.projectsSelected.sorted()
        #expect(names == ["B", "C"])
        #expect(result.totalNPV.value == 220)

        let refused = Optimizer().optimizeIntegerProjects(projects: projects, budget: -1)
        #expect(refused.totalNPV.isNaN)
        do {
            _ = try Optimizer().optimizeIntegerProjects(validating: projects, budget: -1)
            Issue.record("A negative budget must be refused")
        } catch let error as BusinessMathError {
            guard case .negativeValue(let name, let value, _) = error else {
                Issue.record("Expected negativeValue, got \(error)")
                return
            }
            #expect(name == "budget")
            let reported: Double = value
            let expected: Double = -1.0
            #expect(reported.bitPattern == expected.bitPattern)
        }
    }

    @Test("A Cox process simulates the same default times for either type")
    func coxProcess() {
        let money = CoxProcess<NotBinary>(meanHazardRate: NotBinary(0.05), volatility: NotBinary(0.3))
        let plain = CoxProcess<Double>(meanHazardRate: 0.05, volatility: 0.3)
        for seed in UInt64(1)...10 {
            let moneyTime = money.simulateDefaultTime(horizon: 30, seed: seed)
            let plainTime = plain.simulateDefaultTime(horizon: 30, seed: seed)
            #expect(moneyTime.value.bitPattern == plainTime.bitPattern)
        }
    }
}
