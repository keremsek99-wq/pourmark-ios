import XCTest
@testable import PourMark

final class ProfitTargetTests: XCTestCase {
    func testCedarPriceUsesSalesMarginAndRoundsUp() throws {
        let original = Pour.siteExample
        let target = try ProfitTarget(job: original, percent: 20)
        XCTAssertEqual(target.current.baseCost, 1215.50)
        XCTAssertEqual(target.current.total, 1397.83)
        XCTAssertEqual(ProfitTarget.marginText(target.current), "13.04%")
        XCTAssertEqual(target.proposed.total, 1519.38)
        XCTAssertEqual(target.proposed.markup, 303.88)
        XCTAssertEqual(target.deltaCents, 12155)
        XCTAssertEqual(ProfitTarget.marginText(target.proposed), "20%")
        XCTAssertEqual(original.markupPercent, 15)
        var applied = original
        try target.apply(to: &applied)
        XCTAssertEqual(try applied.estimate(), target.proposed)
        applied.markupPercent = original.markupPercent
        XCTAssertEqual(applied, original)
    }

    func testCheaperSupplierChangesMarginTarget() throws {
        var job = Pour.siteExample
        let first = try XCTUnwrap(BidRanking(job: job).quotes.first)
        try first.apply(to: &job)
        let target = try ProfitTarget(job: job, percent: 20)
        XCTAssertEqual(target.current.baseCost, 1168)
        XCTAssertEqual(target.markupPercent, 25)
        XCTAssertEqual(target.proposed.total, 1460)
        XCTAssertEqual(target.deltaCents, 11680)
    }

    func testBagPricingAndMetricUnitsYieldSameCents() throws {
        var job = Pour.siteExample
        job.supply = .bag
        let us = try ProfitTarget(job: job, percent: 20)
        job.units = .metric
        let metric = try ProfitTarget(job: job, percent: 20)
        XCTAssertEqual(us.proposed.total, 1920)
        XCTAssertEqual(metric.proposed, us.proposed)
        XCTAssertEqual(metric.proposed.delivery, 0)
    }

    func testZeroTargetCanLowerThePriceToCost() throws {
        let target = try ProfitTarget(job: .siteExample, percent: 0)
        XCTAssertEqual(target.markupPercent, 0)
        XCTAssertEqual(target.proposed.total, target.current.baseCost)
        XCTAssertEqual(target.deltaCents, -18233)
    }

    func testUnpricedAndRoundedZeroCostsAreRejected() {
        var job = Pour.example
        job.bulkPerM3 = 0
        XCTAssertThrowsError(try ProfitTarget(job: job, percent: 20))
        job.bulkPerM3 = 0.000001
        job.laborCost = 0
        XCTAssertThrowsError(try ProfitTarget(job: job, percent: 20))
    }

    func testInvalidMarginInputsDoNotRoundIntoValidTargets() throws {
        for invalid in ["", "20.", "20.001", "1,200", "10,3.4", "83.34", "85", "100", "-5", "NaN"] {
            XCTAssertThrowsError(try ProfitTarget.parse(invalid))
        }
        for value in [Double.nan, Double.infinity, 83.34, 100, -1, 20.001] {
            XCTAssertThrowsError(try ProfitTarget(job: .siteExample, percent: value))
        }
        XCTAssertEqual(try ProfitTarget.parse("12,75"), 12.75)
        XCTAssertEqual(try ProfitTarget.parse(" 83.33 "), 83.33)
        XCTAssertEqual(try ProfitTarget.parse(".5"), 0.5)
    }

    func testMinimumPriceAtCentBoundariesAndLargeCosts() throws {
        var job = Pour.example
        job.supply = .bag
        job.bulkPerM3 = 0
        job.yieldM3 = 1000
        job.laborCost = 0
        for cost in [Int64(1), 2, 3, 4, 8, 99, 100, 101, 10_055, 99_999_999_999, 100_000_000_000] {
            job.bagCost = Double(cost) / 100
            for bp in [Int64(0), 1, 500, 1250, 2000, 3301, 5000, 8035, 8333] {
                let target = try ProfitTarget(job: job, percent: Double(bp) / 100)
                let price = Int64((target.proposed.total * 100).rounded())
                XCTAssertGreaterThanOrEqual(price * (10_000 - bp), cost * 10_000)
                XCTAssertLessThan((price - 1) * (10_000 - bp), cost * 10_000)
                XCTAssertLessThanOrEqual(target.markupPercent, 500)
            }
        }
    }

    func testStalePreviewCannotChangePricing() throws {
        var job = Pour.siteExample
        let target = try ProfitTarget(job: job, percent: 25)
        job.laborCost = 600
        let afterEdit = job
        XCTAssertThrowsError(try target.apply(to: &job))
        XCTAssertEqual(job, afterEdit)
    }
}
