import Foundation
import XCTest
import PDFKit
@testable import PourMark

final class ReportDetailsTests: XCTestCase {
    @MainActor private func rendered(_ job: Pour, internalCopy: Bool = false,
                                      revision: Int? = nil) throws -> [String] {
        let date = try XCTUnwrap(Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2025, month: 3, day: 13, hour: 12)))
        let file = try QuoteFile.create(job, internalCopy: internalCopy, revision: revision, issuedAt: date)
        defer { try? FileManager.default.removeItem(at: file.url) }
        if let revision {
            XCTAssertTrue(file.url.lastPathComponent.contains("-R\(revision)-"))
        }
        let pdf = try XCTUnwrap(PDFDocument(url: file.url))
        return try (0..<pdf.pageCount).map { try XCTUnwrap(pdf.page(at: $0)?.string) }
    }

    @MainActor func testClientRevisionIncludesOriginalDateOnEveryPage() async throws {
        var job = Pour.siteExample
        let section = job.lines[0]
        job.lines = Array(repeating: section, count: 50)
        let pages = try rendered(job, revision: 12)
        XCTAssertGreaterThan(pages.count, 1)
        for page in pages {
            XCTAssertTrue(page.contains("Revision 12"))
            XCTAssertTrue(page.contains("Mar 13, 2025"))
            XCTAssertEqual(page.filter { $0 == "$" }.count, 1)
            for term in ["Central", "Margin on sales", "Gross contribution", "Markup"] {
                XCTAssertFalse(page.contains(term), term)
            }
        }
    }

    @MainActor func testMarkupAndSalesMarginAreSeparateAndInternal() async throws {
        let job = Pour.siteExample
        let internalPage = try rendered(job, internalCopy: true).joined()
        for term in ["Gross contribution", "Margin on sales", "13.04%", "182.33", "15%", "Central"] {
            XCTAssertTrue(internalPage.contains(term), term)
        }
        let client = try rendered(job).joined()
        XCTAssertFalse(client.contains("Revision"))
        for term in ["Gross contribution", "Margin on sales", "13.04%", "182.33", "15%", "Central"] {
            XCTAssertFalse(client.contains(term), term)
        }
    }

    @MainActor func testStoredIssueZoneControlsDateAtMidnight() async throws {
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: -8 * 3600))
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-01-01T00:30:00Z"))
        let file = try QuoteFile.create(.siteExample, revision: 2, issuedAt: date, issuedZone: zone)
        defer { try? FileManager.default.removeItem(at: file.url) }
        let text = try XCTUnwrap(PDFDocument(url: file.url)?.page(at: 0)?.string)
        XCTAssertTrue(text.contains("Dec 31, 2025"))
    }

    func testSupplierRequiresAllTermsAndAUniqueMatch() throws {
        var job = Pour.siteExample
        XCTAssertEqual(QuoteFile.appliedSupplier(job), "Central · sample")
        job.deliveryCost = 96
        XCTAssertNil(QuoteFile.appliedSupplier(job))
        job.deliveryCost = 95
        var same = SupplierBid.current(job)
        same.name = "Another seller"
        try job.saveBid(same)
        XCTAssertNil(QuoteFile.appliedSupplier(job))
        job.removeBid(same.id)
        job.supply = .bag
        XCTAssertNil(QuoteFile.appliedSupplier(job))
    }

    @MainActor func testUnpricedReportAndFractionalCentDoNotShowArtificialMargin() async throws {
        var tiny = Pour.example
        tiny.lines = [PourLine(first: 1, second: 1, depth: 0.001, wastePercent: 0)]
        tiny.laborCost = 0
        tiny.bulkPerM3 = 1
        let rounded = try rendered(tiny, internalCopy: true).joined()
        XCTAssertTrue(rounded.contains("N/A"))
        tiny.bulkPerM3 = 0
        let unpriced = try rendered(tiny, internalCopy: true).joined()
        XCTAssertTrue(unpriced.contains("Pending"))
        for text in [rounded, unpriced] {
            XCTAssertFalse(text.localizedCaseInsensitiveContains("nan%"))
            XCTAssertFalse(text.localizedCaseInsensitiveContains("inf%"))
        }
    }
}
