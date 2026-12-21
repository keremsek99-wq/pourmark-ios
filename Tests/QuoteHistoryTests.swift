import XCTest
import PDFKit
@testable import PourMark

final class QuoteHistoryTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    private func recorded(_ job: Pour) throws -> Pour {
        try job.savingRevision(at: date) { _ in }
    }

    func testInitialRevisionFreezesInputsAndNoSupplierListOrHistory() throws {
        var job = try recorded(.siteExample)
        let original = try job.frozenQuote(1)
        XCTAssertEqual(original.updated, date)
        XCTAssertEqual(job.revisions.first?.label, "R01")
        XCTAssertEqual(try original.checked().total, 1397.83)
        XCTAssertTrue(original.bids.isEmpty)
        XCTAssertTrue(original.revisions.isEmpty)
        XCTAssertEqual(job.bids.count, 3)
        job.client = "Another client"
        job.lines[1].count = 2
        XCTAssertFalse(try job.frozenQuote(1).client == job.client)
        XCTAssertEqual(try job.frozenQuote(1), original)
        XCTAssertNil(job.matchingLatestRevision)
    }

    func testCompareSupplierChangeAndPreserveBidsOnRestore() throws {
        var job = try recorded(.siteExample)
        let best = try XCTUnwrap(BidRanking(job: job).quotes.first)
        try best.apply(to: &job)
        let diff = try QuoteComparison(working: job, number: 1)
        XCTAssertTrue(diff.changed)
        XCTAssertFalse(diff.scopeChanged)
        XCTAssertEqual(diff.costDelta, -47.50)
        XCTAssertEqual(diff.totalDelta, -54.63)
        XCTAssertEqual(diff.contributionDelta, -7.13)
        XCTAssertEqual(QuoteComparison.margin(diff.before), 100 * 182.33 / 1397.83, accuracy: 0.00001)
        job = try recorded(job)
        let bids = job.bids
        try job.restoreRevision(1)
        XCTAssertEqual(job.bids, bids)
        XCTAssertEqual(try job.checked().total, 1397.83)
        XCTAssertEqual(try job.frozenQuote(2).checked().total, 1343.20)
        XCTAssertEqual(job.revisions.count, 2)
        XCTAssertNil(job.matchingLatestRevision)
    }

    func testSamePriceDifferentScopeAndClientAreVisible() throws {
        var job = try recorded(.siteExample)
        job.client = "New customer"
        job.lines[0].name = "Revised patio"
        let diff = try QuoteComparison(working: job, number: 1)
        XCTAssertTrue(diff.scopeChanged)
        XCTAssertTrue(diff.clientChanged)
        XCTAssertEqual(diff.totalDelta, 0)
        job = try recorded(job)
        XCTAssertEqual(job.matchingLatestRevision?.number, 2)
        XCTAssertEqual(try job.frozenQuote(1).client, "Morgan Ellis")
    }

    func testInvalidWorkingDraftStillAllowsSavedQuoteRecovery() throws {
        var job = try recorded(.siteExample)
        job.first = nil
        job.title = ""
        XCTAssertThrowsError(try recorded(job))
        let diff = try QuoteComparison(working: job, number: 1)
        XCTAssertNil(diff.after)
        XCTAssertNil(diff.totalDelta)
        XCTAssertEqual(diff.before.total, 1397.83)
        try job.restoreRevision(1)
        XCTAssertEqual(job.matchingLatestRevision?.number, 1)
    }

    func testOnlyChangedPricedJobsCanBeFrozen() throws {
        var job = Pour.siteExample
        job.bulkPerM3 = 0
        XCTAssertThrowsError(try recorded(job))
        job = try recorded(.siteExample)
        job.updated = Date()
        job.removeBid(try XCTUnwrap(job.bids.first).id)
        XCTAssertEqual(job.matchingLatestRevision?.number, 1)
        XCTAssertThrowsError(try recorded(job))
        job.client = "Another customer"
        job.title = "   "
        XCTAssertThrowsError(try recorded(job))
    }

    func testFailedWriteCannotAdvanceHistoryOrReplaceWorkingCopy() throws {
        let job = try recorded(.siteExample)
        var draft = job
        draft.markupPercent = 25
        XCTAssertThrowsError(try draft.savingRevision(at: date) { candidate in
            XCTAssertEqual(candidate.revisions.count, 2)
            throw CocoaError(.fileWriteOutOfSpace)
        })
        XCTAssertEqual(draft.revisions, job.revisions)
        XCTAssertEqual(draft.markupPercent, 25)
        XCTAssertEqual(try recorded(draft).revisions.last?.number, 2)
    }

    func testTwentyRevisionLimitDeduplicatesLogosAndRestoresOriginal() throws {
        var draft = Pour.siteExample
        for i in 1...20 {
            draft.logo = Data([UInt8(i % 2)])
            draft.laborCost = Double(i)
            draft = try recorded(draft)
            XCTAssertEqual(draft.revisions.last?.number, i)
            XCTAssertTrue(draft.revisions.last?.inputs.revisions.isEmpty == true)
            XCTAssertNil(draft.revisions.last?.inputs.logo)
        }
        XCTAssertEqual(draft.quoteHistory?.logos.count, 2)
        draft.laborCost = 30
        XCTAssertThrowsError(try recorded(draft))
        XCTAssertThrowsError(try draft.restoreRevision(21))
        try draft.restoreRevision(1)
        XCTAssertEqual(draft.laborCost, 1)
        XCTAssertEqual(draft.logo, Data([1]))
        XCTAssertEqual(draft.revisions.count, 20)
    }

    func testOldJobsAndDuplicateDoNotInheritOtherQuoteHistories() throws {
        let old = try JSONEncoder().encode(Pour.siteExample)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("quoteHistory"))
        let decoded = try JSONDecoder().decode(Pour.self, from: old)
        XCTAssertTrue(decoded.revisions.isEmpty)
        let job = try recorded(decoded)
        let copy = job.duplicateEstimate()
        XCTAssertNotEqual(job.id, copy.id)
        XCTAssertTrue(copy.revisions.isEmpty)
        XCTAssertEqual(try recorded(copy).revisions.first?.number, 1)
        var foreign = copy
        foreign.quoteHistory = job.quoteHistory
        XCTAssertThrowsError(try foreign.restoreRevision(1))
    }

    func testJobStoreNewDirectoryThenHistoryRoundTripAndCorruptFile() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = JobStore(directory: base.appendingPathComponent("New"))
        XCTAssertEqual(try store.load().count, 0)
        let saved = try Pour.siteExample.savingRevision(at: date) { try store.write([$0]) }
        XCTAssertEqual(try store.load(), [saved])
        let bad = Data("broken".utf8)
        try bad.write(to: store.file)
        XCTAssertThrowsError(try store.load())
        XCTAssertEqual(try Data(contentsOf: store.file), bad)
    }

    func testJobStoreRejectsUnreadableFileTypeInsteadOfClearingShelf() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = JobStore(directory: directory)
        try FileManager.default.createDirectory(at: store.file, withIntermediateDirectories: true)
        XCTAssertThrowsError(try store.load())
    }

    func testIssuedOffsetSurvivesEncodingAcrossMidnight() throws {
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 10_800))
        let saved = try Pour.siteExample.savingRevision(at: date, zone: zone) { _ in }
        let copy = try JSONDecoder().decode(Pour.self, from: JSONEncoder().encode(saved))
        let entry = try XCTUnwrap(copy.revisions.first)
        XCTAssertEqual(entry.issuedZone.secondsFromGMT(for: date), 10_800)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = entry.issuedZone
        XCTAssertEqual(calendar.component(.day, from: entry.issuedAt), 15)
    }

    @MainActor func testOldPDFKeepsOriginalIdentityAndOnlyOnePrice() async throws {
        var job = try recorded(.siteExample)
        job.client = "Wrong client"
        job.laborCost = 925
        let entry = try XCTUnwrap(job.revisions.first)
        let original = try job.frozenQuote(entry.number)
        let file = try QuoteFile.create(original, revision: entry.number, issuedAt: entry.issuedAt,
                                        issuedZone: entry.issuedZone)
        defer { try? FileManager.default.removeItem(at: file.url) }
        let text = try XCTUnwrap(PDFDocument(url: file.url)?.string)
        XCTAssertTrue(text.contains("Morgan Ellis"))
        XCTAssertTrue(text.contains("1,397.83"))
        XCTAssertTrue(text.contains("Revision 1"))
        XCTAssertTrue(text.contains("2023"))
        XCTAssertEqual(text.filter { $0 == "$" }.count, 1)
        for value in ["Wrong client", "925.00", "North", "657.50", "1,215.50", "182.33"] {
            XCTAssertFalse(text.contains(value))
        }
    }
}
