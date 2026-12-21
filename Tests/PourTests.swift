import XCTest
import PDFKit
@testable import PourMark

final class PourTests: XCTestCase {
    func testSlabAndCosts() throws {
        let job = Pour.example
        let e = try job.checked()
        XCTAssertEqual(e.net / job.units.cubicMetresPerBulk, 72.0 / 27.0, accuracy: 1e-10)
        XCTAssertEqual(e.order / job.units.cubicMetresPerBulk, 79.2 / 27.0, accuracy: 1e-10)
        XCTAssertEqual(e.bags, 132)
        XCTAssertEqual(e.concrete, 440)
        XCTAssertEqual(e.labor, 300)
        XCTAssertEqual(e.markup, 111)
        XCTAssertEqual(e.total, 851)
    }

    func testChangeUnitsAndSupply() throws {
        var job = Pour.example
        let us = try job.estimate()
        job.units = .metric
        XCTAssertEqual(try job.estimate(), us)
        XCTAssertEqual(try XCTUnwrap(job.rate), 150 / PourUnits.us.cubicMetresPerBulk, accuracy: 0.00001)
        job.supply = .bag
        XCTAssertEqual(try job.estimate().total, 1255.80, accuracy: 0.001)
        job.wastePercent = 10.01
        XCTAssertEqual(try job.estimate().bags, 133)
    }

    func testExtras() throws {
        var job = Pour.example
        job.bars = 4
        job.barCost = 3.50
        job.panels = 2
        job.panelCost = 10
        let e = try job.estimate()
        XCTAssertEqual(e.materials, 474)
        XCTAssertEqual(e.total, 890.10, accuracy: 0.001)
    }

    func testStairsSolidAndColumn() throws {
        var job = Pour.example
        job.units = .metric
        job.shape = .stairs
        job.first = 1.2
        job.second = 0.3
        job.depth = 0.18
        job.steps = 4
        job.count = 2
        XCTAssertEqual(try job.estimate().net, 1.296, accuracy: 1e-10)
        job.shape = .column
        job.depth = nil
        job.first = 3
        job.second = 0.6
        XCTAssertEqual(try job.estimate().net, Double.pi * 0.54, accuracy: 1e-10)
    }

    func testRectangularShapes() throws {
        var job = Pour.example
        job.first = 10
        job.second = 0.2
        job.depth = 0.3
        job.count = 4
        for shape in [PourShape.footing, .curb] {
            job.shape = shape
            XCTAssertEqual(try job.estimate().net, 2.4, accuracy: 1e-10)
        }
    }

    func testInvalidEntries() throws {
        XCTAssertNil(parseAmount("1,2.5"))
        XCTAssertNil(parseAmount("-2"))
        XCTAssertNil(parseAmount("1e-9"))
        XCTAssertEqual(parseAmount("2,75"), 2.75)
        var job = Pour.example
        job.second = nil
        XCTAssertThrowsError(try job.estimate())
        job = .example
        job.depth = .infinity
        XCTAssertThrowsError(try job.estimate())
        job = .example
        job.yieldM3 = 0
        XCTAssertThrowsError(try job.estimate())
        job = .example
        job.bars = 1.25
        XCTAssertThrowsError(try job.estimate())
        job = .example
        job.title = " "
        XCTAssertThrowsError(try job.checked())
        job = .example
        job.wastePercent = 101
        XCTAssertThrowsError(try job.estimate())
    }

    func testThousandsGroupingNeverChangesTheScaleOfAPrice() {
        XCTAssertNil(parseAmount("1,200"))
        XCTAssertNil(parseAmount("95,000"))
        XCTAssertNil(parseAmount("1,20,000.00"))
        XCTAssertNil(parseAmount("1,2.5"))
        XCTAssertEqual(parseAmount("1200"), 1200)
        XCTAssertEqual(parseAmount("1,200.00"), 1200)
        XCTAssertEqual(parseAmount("1.200,50"), 1200.50)
        XCTAssertEqual(parseAmount("12,345,678"), 12_345_678)
        XCTAssertEqual(parseAmount("0,125"), 0.125)
        XCTAssertEqual(parseAmount("2,75"), 2.75)
        XCTAssertEqual(parseAmount("1.200"), 1.2)
    }

    func testSaveReloadDelete() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let book = JobStore(directory: path)
        let job = Pour.example
        XCTAssertEqual(try book.load().count, 0)
        try book.write([job])
        XCTAssertEqual(try book.load(), [job])
        try book.write([])
        XCTAssertEqual(try book.load().count, 0)
    }

    @MainActor func testPDF() async throws {
        let file = try QuoteFile.create(.example)
        defer { try? FileManager.default.removeItem(at: file.url) }
        let pdf = try XCTUnwrap(PDFDocument(url: file.url))
        XCTAssertEqual(pdf.pageCount, 1)
        let text = try XCTUnwrap(pdf.string)
        XCTAssertTrue(text.contains("Patio sample"))
        XCTAssertTrue(text.contains("851.00"))
        var unpriced = Pour.example
        unpriced.bulkPerM3 = 0
        unpriced.laborCost = 0
        let other = try QuoteFile.create(unpriced)
        defer { try? FileManager.default.removeItem(at: other.url) }
        let list = try XCTUnwrap(PDFDocument(url: other.url)?.string)
        XCTAssertTrue(list.contains("QUANTITIES ONLY"))
    }
}
