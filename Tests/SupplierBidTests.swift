import XCTest
@testable import PourMark

final class SupplierBidTests: XCTestCase {
    func testCheapestUnitPriceLosesAfterMinimumAndDelivery() throws {
        let job = Pour.siteExample
        let original = try job.checked()
        let ranking = BidRanking(job: job)
        XCTAssertTrue(ranking.issues.isEmpty)
        XCTAssertEqual(ranking.quotes.map { $0.estimate.truckCost }, [610, 657.50, 700])
        let low = try XCTUnwrap(ranking.quotes.first)
        XCTAssertEqual(low.estimate.truckM3 / job.units.cubicMetresPerBulk, 3.75, accuracy: 1e-12)
        XCTAssertEqual(low.savings, 47.50)
        XCTAssertEqual(low.estimate.total, 1343.20)
        XCTAssertEqual(ranking.quotes.last?.savings, -42.50)
        XCTAssertEqual(try job.checked(), original)
    }

    func testApplyFromBagsPreservesScopeExtrasAndPrices() throws {
        var job = Pour.siteExample
        job.supply = .bag
        let prior = job
        let quote = try XCTUnwrap(BidRanking(job: job).quotes.first)
        XCTAssertEqual(quote.savings, 368)
        try quote.apply(to: &job)
        XCTAssertTrue(quote.bid.matches(job))
        XCTAssertEqual(job.supply, .truck)
        XCTAssertEqual(job.lines, prior.lines)
        XCTAssertEqual(job.bagCost, prior.bagCost)
        XCTAssertEqual(job.laborCost, prior.laborCost)
        XCTAssertEqual(job.client, prior.client)
        XCTAssertEqual(job.bids, prior.bids)
        XCTAssertEqual(try job.checked(), quote.estimate)
    }

    func testStaleOrUnsavedBidCannotChangeEstimate() throws {
        var job = Pour.siteExample
        let quote = try XCTUnwrap(BidRanking(job: job).quotes.first)
        job.lines[0].count = 2
        let afterEdit = job
        XCTAssertThrowsError(try quote.apply(to: &job))
        XCTAssertEqual(job, afterEdit)
        let draft = SupplierBid(name: "Draft", rate: 50)
        let preview = try draft.quote(for: job)
        XCTAssertThrowsError(try preview.apply(to: &job))
        XCTAssertEqual(job, afterEdit)
        let fresh = try XCTUnwrap(BidRanking(job: job).quotes.first)
        job.removeBid(fresh.id)
        XCTAssertThrowsError(try fresh.apply(to: &job))
        XCTAssertEqual(try job.checked(), try afterEdit.checked())
    }

    func testInvalidBidDoesNotOverwritePreviousValue() throws {
        var job = Pour.siteExample
        let before = job
        let first = try XCTUnwrap(job.bids.first)
        let fields: [WritableKeyPath<SupplierBid, Double?>] = [\.rate, \.minimum, \.increment, \.delivery]
        let invalid: [Double?] = [nil, -1, Double.infinity, Double.nan]
        for key in fields {
            for bad in invalid {
                var bid = first
                bid[keyPath: key] = bad
                XCTAssertThrowsError(try job.saveBid(bid))
            }
        }
        XCTAssertThrowsError(try job.saveBid(SupplierBid(name: "No price", rate: 0)))
        XCTAssertThrowsError(try job.saveBid(SupplierBid(name: " ", rate: 100)))
        XCTAssertThrowsError(try job.saveBid(SupplierBid(name: "  " + first.name.lowercased(), rate: 100)))
        XCTAssertEqual(job, before)
    }

    func testSaveEditAtLimitAndDeleteDoNotAlterActiveRates() throws {
        var job = Pour.example
        let before = job
        for number in 1...10 {
            try job.saveBid(SupplierBid(name: " Bid \(number) ", rate: 150))
        }
        XCTAssertEqual(job.bids.first?.name, "Bid 1")
        XCTAssertThrowsError(try job.saveBid(SupplierBid(name: "Extra", rate: 150)))
        var update = try XCTUnwrap(job.bids.first)
        update.delivery = 30
        try job.saveBid(update)
        XCTAssertEqual(job.bids.count, 10)
        XCTAssertEqual(job.bids.first?.delivery, 30)
        for bid in job.bids { job.removeBid(bid.id) }
        XCTAssertEqual(job, before)
    }

    func testMetricToggleAndRoundTripKeepRankingAndUnpricedBaseline() throws {
        var job = Pour.siteExample
        job.bulkPerM3 = 0
        let usd = BidRanking(job: job).quotes.map(\.estimate)
        job.units = .metric
        let restored = try JSONDecoder().decode(Pour.self, from: JSONEncoder().encode(job))
        XCTAssertEqual(restored.bids, job.bids)
        let rank = BidRanking(job: restored)
        XCTAssertEqual(rank.quotes.map(\.estimate), usd)
        XCTAssertTrue(rank.quotes.allSatisfy { $0.savings == nil })
    }

    func testRepricingExcludesOversizedBidsAndKeepsThemEditable() throws {
        var job = Pour.example
        let costly = SupplierBid(name: "Expensive", rate: 100_000_000)
        try job.saveBid(costly)
        try job.saveBid(SupplierBid(name: "Standard", rate: 90))
        job.count = 10
        let ranking = BidRanking(job: job)
        XCTAssertEqual(ranking.quotes.map(\.bid.name), ["Standard"])
        XCTAssertNotNil(ranking.issues[costly.id])
        XCTAssertEqual(job.bids.count, 2)
    }
}
