import XCTest
import PDFKit
@testable import PourMark

final class QuoteTests: XCTestCase {
    @MainActor private func pages(_ job: Pour, internalCopy: Bool = false) throws -> [String] {
        let file = try QuoteFile.create(job, internalCopy: internalCopy)
        defer { try? FileManager.default.removeItem(at: file.url) }
        XCTAssertEqual(file.internalCopy, internalCopy)
        let pdf = try XCTUnwrap(PDFDocument(url: file.url))
        return try (0..<pdf.pageCount).map { index in
            let page = try XCTUnwrap(pdf.page(at: index))
            return try XCTUnwrap(page.string)
        }
    }

    @MainActor func testClientIncludesScopeButOnlyOnePrice() async throws {
        let result = try pages(.siteExample)
        XCTAssertEqual(result.count, 1)
        let text = try XCTUnwrap(result.first)
        for label in ["Cedar House", "Morgan Ellis", "Fieldstone Concrete", "Patio",
                      "Entry steps", "Gate posts", "3.75", "1,397.83"] {
            XCTAssertTrue(text.contains(label), label)
        }
        XCTAssertEqual(text.filter { $0 == "$" }.count, 1)
        for secret in ["Markup", "Internal", "Delivery", "Supply cost", "Base cost", "Labor",
                       "182.33", "1,215.50", "657.50", "450.00", "95.00"] {
            XCTAssertFalse(text.localizedCaseInsensitiveContains(secret), secret)
        }
    }

    @MainActor func testSupplierBidsStayOutOfClientPDFEvenAfterSelection() async throws {
        var job = Pour.siteExample
        let chosen = try XCTUnwrap(BidRanking(job: job).quotes.first)
        try chosen.apply(to: &job)
        let text = try pages(job).joined()
        XCTAssertTrue(text.contains("1,343.20"))
        for secret in ["North", "Central", "River", "610.00", "657.50", "700.00"] {
            XCTAssertFalse(text.contains(secret))
        }
    }

    @MainActor func testInternalProvidesBothMethodsAndCostBreakdown() async throws {
        let result = try pages(.siteExample, internalCopy: true)
        XCTAssertEqual(result.count, 1)
        let text = try XCTUnwrap(result.first)
        for label in ["Internal costing", "Ready-mix", "Bags", "Delivery", "95.00",
                      "657.50", "Labor", "450.00", "Base cost", "1,215.50", "Markup", "182.33"] {
            XCTAssertTrue(text.contains(label), label)
        }
        var fractional = Pour.siteExample
        fractional.supply = .bag
        fractional.bars = 100
        fractional.barCost = 1.005
        fractional.panels = 10
        fractional.panelCost = 3.125
        fractional.deliveryCost = 0.125
        let details = try pages(fractional, internalCopy: true).joined()
        for amount in ["$1.005", "$100.50", "$3.125", "$31.25", "$0.13", "$562.63"] {
            XCTAssertTrue(details.contains(amount), amount)
        }
    }

    @MainActor func testNoQuoteWhenSelectedRateIsMissing() async throws {
        for supply in [Supply.truck, .bag] {
            var job = Pour.siteExample
            job.supply = supply
            if supply == .truck { job.bulkPerM3 = 0 } else { job.bagCost = 0 }
            let text = try pages(job).joined()
            XCTAssertTrue(text.contains("QUANTITIES ONLY"))
            XCTAssertFalse(text.contains("$"))
            let internalText = try pages(job, internalCopy: true).joined()
            XCTAssertTrue(internalText.contains("QUANTITIES ONLY"))
            XCTAssertTrue(internalText.contains("Pending"))
            XCTAssertFalse(internalText.contains("Selling price"))
        }
        // A real unit price can produce a sub-cent total for a tiny quantity.
        var tiny = Pour.example
        tiny.lines = [PourLine(first: 1, second: 1, depth: 0.001, wastePercent: 0)]
        tiny.bulkPerM3 = 1
        tiny.laborCost = 0
        let tinyText = try pages(tiny).joined()
        XCTAssertTrue(tinyText.contains("$0.00"))
        XCTAssertFalse(tinyText.contains("QUANTITIES ONLY"))
    }

    @MainActor func testEverySectionAppearsExactlyOnceAcrossPages() async throws {
        var job = Pour.example
        let template = job.lines[0]
        job.lines = (1...50).map { index in
            var item = template
            item.name = String(format: "Area %02d", index)
            return item
        }
        for internalCopy in [true, false] {
            let result = try pages(job, internalCopy: internalCopy)
            XCTAssertGreaterThan(result.count, 1)
            for page in result {
                XCTAssertTrue(page.contains("Patio sample"))
                XCTAssertTrue(page.contains("Area "))
                XCTAssertEqual(page.contains("Internal costing"), internalCopy)
            }
            let text = result.joined(separator: "\n")
            for item in job.lines {
                XCTAssertEqual(text.components(separatedBy: item.name).count, 2, item.name)
            }
            XCTAssertTrue(result.last?.contains("Combined volume") == true)
        }
    }
}
