import XCTest
@testable import PourMark

final class JobTests: XCTestCase {
    func testReturnSkipsExamplesAndInvalidRecordsAndRespectsSearch() throws {
        var unpriced = Pour()
        unpriced.title = "Workshop"
        unpriced.lines = [PourLine(first: 3, second: 2, depth: 0.1)]
        var older = unpriced.duplicateEstimate()
        older.bulkPerM3 = 120
        older.updated = Date.distantFuture
        let jobs = [Pour.siteExample, Pour(), unpriced, older]
        let recent = try XCTUnwrap(RecentEstimate(jobs: jobs))
        XCTAssertEqual(recent.job.id, unpriced.id)
        XCTAssertEqual(recent.stage, .costs)
        XCTAssertNil(RecentEstimate(jobs: jobs, search: "work"))
        XCTAssertNil(RecentEstimate(jobs: [.siteExample, .example, Pour()]))
        XCTAssertNil(RecentEstimate(jobs: []))
    }

    func testReturnUsesCurrentPurchaseAndWorkingPriceAfterRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = JobStore(directory: directory)
        var jobs: [Pour] = []
        var job = Pour()
        job.title = "Pool"
        job.units = .metric
        job.lines = [PourLine(first: 5, second: 2, depth: 0.1, wastePercent: 0)]
        job.minimumM3 = 2.1
        job.incrementM3 = 0.5
        job.bulkPerM3 = 160
        job.bagCost = 8
        job.yieldM3 = 0.02
        job = try job.savingRevision { _ in }
        job.bulkPerM3 = 120
        try store.save(job, in: &jobs)
        var recent = try XCTUnwrap(RecentEstimate(jobs: store.load()))
        XCTAssertEqual(recent.stage, .quote)
        XCTAssertEqual(recent.purchase, "2.5 m³ billed")
        XCTAssertEqual(recent.estimate.total, 300)
        XCTAssertEqual(recent.job.revisions.last?.total, 400)
        job.supply = .bag
        try store.save(job, in: &jobs)
        recent = try XCTUnwrap(RecentEstimate(jobs: store.load()))
        XCTAssertEqual(recent.purchase, "50 bags")
        XCTAssertEqual(recent.estimate.total, 400)
        job.bagCost = 0
        try store.save(job, in: &jobs)
        XCTAssertEqual(RecentEstimate(jobs: try store.load())?.stage, .costs)
    }

    func testRateTemplateTransfersTermsWithoutAClientOrExistingJob() throws {
        var job = Pour.siteExample
        job.logo = Data([1, 2, 3])
        job.firstQuoteSaved = true
        job = try job.savingRevision { _ in }
        var blank = job.rateTemplate()
        XCTAssertNotEqual(blank.id, job.id)
        XCTAssertEqual(blank.rate, job.rate)
        XCTAssertEqual(blank.minimumM3, job.minimumM3)
        XCTAssertEqual(blank.incrementM3, job.incrementM3)
        XCTAssertEqual(blank.deliveryCost, job.deliveryCost)
        XCTAssertEqual(blank.markupPercent, job.markupPercent)
        XCTAssertEqual(blank.units, job.units)
        XCTAssertEqual(blank.bagCost, job.bagCost)
        XCTAssertEqual(blank.yieldM3, job.yieldM3)
        XCTAssertEqual(blank.barCost, job.barCost)
        XCTAssertEqual(blank.panelCost, job.panelCost)
        XCTAssertTrue(blank.title.isEmpty && blank.client.isEmpty && blank.contractor.isEmpty)
        XCTAssertTrue(blank.bids.isEmpty && blank.revisions.isEmpty)
        XCTAssertNil(blank.logo)
        XCTAssertNil(blank.firstQuoteSaved)
        XCTAssertTrue(blank.isExample)
        XCTAssertNil(blank.first)
        XCTAssertEqual(blank.lines.count, 1)
        XCTAssertEqual(blank.laborCost, 0)
        XCTAssertEqual(blank.bars, 0)
        XCTAssertEqual(blank.panels, 0)
        XCTAssertThrowsError(try blank.checked())
        blank.title = "Second job"
        blank.lines = [PourLine(first: 1, second: 1, depth: 1)]
        XCTAssertNoThrow(try blank.checked())
        XCTAssertEqual(job.lines.count, 3)
        XCTAssertEqual(job.revisions.count, 1)
        XCTAssertEqual(job.bids.count, 3)
    }

    func testFreshCalculatorKeepsUnitsOnly() throws {
        var previous = QuickPour(units: .metric)
        previous.line.first = 8
        previous.includeRate = true
        previous.ratePerM3 = 100
        let saved = try previous.estimateDraft()
        let next = QuickPour(units: saved.units)
        XCTAssertEqual(next.units, .metric)
        XCTAssertTrue(next.sampleSize)
        XCTAssertFalse(next.includeRate)
        XCTAssertNil(next.ratePerM3)
        XCTAssertNotEqual(next.line.first, previous.line.first)
    }

    func testQuickSlabShowsRealVolumeWithoutAssumingPricesOrSaving() throws {
        let quick = QuickPour()
        let first = try quick.estimateDraft()
        let e = try first.estimate()
        XCTAssertEqual(e.net / PourUnits.us.cubicMetresPerBagUnit, 40, accuracy: 1e-10)
        XCTAssertEqual(e.order / PourUnits.us.cubicMetresPerBulk, 44.0 / 27, accuracy: 1e-10)
        XCTAssertEqual(e.total, 0)
        XCTAssertFalse(first.isExample)
        XCTAssertTrue(first.title.isEmpty && first.client.isEmpty && first.contractor.isEmpty)
        XCTAssertTrue(first.bids.isEmpty && first.revisions.isEmpty)
        XCTAssertThrowsError(try first.checked())
        XCTAssertNotEqual(first.id, try quick.estimateDraft().id)
    }

    func testPricedJobAtThePresetSizeIsTheUsersOwn() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = JobStore(directory: folder)
        var job = try QuickPour().estimateDraft()
        job.title = "Back patio"
        job.bulkPerM3 = 150 / job.units.cubicMetresPerBulk
        var jobs: [Pour] = []
        XCTAssertTrue(try store.save(job, in: &jobs))
        XCTAssertEqual(RecentEstimate(jobs: jobs)?.job.title, "Back patio")
        XCTAssertFalse(try store.save(jobs[0], in: &jobs))
    }

    func testQuickEachShapePreservesEditsAndItsOwnUnits() throws {
        var quick = QuickPour()
        let cubicFeet = PourUnits.us.cubicMetresPerBagUnit
        quick.line.first = 5
        quick.line.wastePercent = 6
        let slab = quick.line
        quick.kind = .footing
        XCTAssertEqual(try quick.line.netM3() / cubicFeet, 20.0 * 16 * 8 / 144, accuracy: 1e-10)
        quick.line.second = nil
        quick.kind = .column
        XCTAssertEqual(try quick.line.netM3() / cubicFeet, 2 * Double.pi, accuracy: 1e-10)
        quick.line.second = 0.25
        let column = try quick.estimateDraft()
        XCTAssertEqual(column.shape, .column)
        XCTAssertNil(column.depth)
        XCTAssertFalse(column.isExample)
        quick.kind = .footing
        XCTAssertNil(quick.line.second)
        XCTAssertThrowsError(try quick.estimateDraft())
        quick.kind = .slab
        XCTAssertEqual(quick.line, slab)
    }

    func testQuickRateAndMeasurementsSurviveSwitchingDisplayUnitsAndPricing() throws {
        var quick = QuickPour()
        quick.ratePerM3 = 135 / PourUnits.us.cubicMetresPerBulk
        quick.includeRate = true
        let original = try quick.estimateDraft().estimate()
        XCTAssertEqual(original.concrete, 220)
        XCTAssertEqual(original.total, 220)
        quick.units = .metric
        let metric = try quick.estimateDraft()
        XCTAssertEqual(metric.units, .metric)
        XCTAssertFalse(metric.isExample)
        XCTAssertEqual(try metric.estimate(), original)
        quick.includeRate = false
        XCTAssertEqual(try quick.estimateDraft().estimate().total, 0)
        quick.includeRate = true
        XCTAssertEqual(try quick.estimateDraft().estimate(), original)
    }

    func testQuickIncompleteInputNeverFallsBackToPresetOrFreeSupply() throws {
        var quick = QuickPour()
        quick.line.depth = 0
        XCTAssertThrowsError(try quick.estimateDraft())
        quick.line.depth = 0.15
        quick.line.wastePercent = 101
        XCTAssertThrowsError(try quick.estimateDraft())
        quick.line.wastePercent = 0
        quick.includeRate = true
        let invalidRates: [Double?] = [nil, 0, -1, Double.infinity]
        for invalid in invalidRates {
            quick.ratePerM3 = invalid
            XCTAssertThrowsError(try quick.estimateDraft())
        }
    }

    func testRealEstimateCompletesOnceAfterPricingEvenAfterRelaunchAndCopy() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = JobStore(directory: directory)
        var quick = QuickPour()
        quick.line.first = 5
        var job = try quick.estimateDraft()
        var jobs = try store.load()
        XCTAssertTrue(jobs.isEmpty)
        XCTAssertThrowsError(try store.save(job, in: &jobs))
        XCTAssertTrue(jobs.isEmpty)
        job.title = "Front walk"
        XCTAssertFalse(try store.save(job, in: &jobs))
        job.bulkPerM3 = 160
        XCTAssertTrue(try store.save(job, in: &jobs))
        XCTAssertFalse(try store.save(job, in: &jobs))
        jobs = try store.load()
        job.bulkPerM3 = 0
        XCTAssertFalse(try store.save(job, in: &jobs))
        job.bulkPerM3 = 160
        XCTAssertFalse(try store.save(job, in: &jobs))
        XCTAssertEqual(jobs.count, 1)
        XCTAssertFalse(try store.save(job.duplicateEstimate(), in: &jobs))
        XCTAssertEqual(jobs.count, 2)
    }

    func testExampleAndLegacySamplesNeverTriggerCompletion() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = JobStore(directory: directory)
        var jobs: [Pour] = []
        var quick = QuickPour()
        quick.includeRate = true
        quick.ratePerM3 = 160
        var legacy = Pour.siteExample
        legacy.sampleOrigin = nil
        for var sample in [try quick.estimateDraft(), Pour.example, Pour.siteExample, legacy.duplicateEstimate()] {
            sample.title = "Renamed"
            sample.contractor = ""
            XCTAssertFalse(try store.save(sample, in: &jobs))
        }
        let stored = try store.load()
        XCTAssertEqual(stored.count, 4)
        XCTAssertTrue(stored.allSatisfy { $0.isExample })
    }

    func testFailedWriteDoesNotReplaceJobsOrConsumeCompletion() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        try Data([1]).write(to: path)
        let store = JobStore(directory: path)
        let existing = Pour.siteExample
        var jobs = [existing]
        var quick = QuickPour()
        quick.line.first = 4
        var job = try quick.estimateDraft()
        job.title = "Patio extension"
        job.bulkPerM3 = 165
        XCTAssertThrowsError(try store.save(job, in: &jobs))
        XCTAssertEqual(jobs, [existing])
        try FileManager.default.removeItem(at: path)
        XCTAssertTrue(try store.save(job, in: &jobs))
        XCTAssertEqual(try store.load().map(\.id), [job.id, existing.id])
    }

    func testSavingRevisionAndReturningToEditorCountsOnlyOnce() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = JobStore(directory: directory)
        var jobs: [Pour] = []
        var quick = QuickPour()
        quick.line.first = 6
        var job = try quick.estimateDraft()
        job.title = "Garage floor"
        job.bulkPerM3 = 155
        let edited = try job.savingRevision { revision in
            XCTAssertTrue(try store.save(revision, in: &jobs))
        }
        XCTAssertFalse(try store.save(edited, in: &jobs))
        var loaded = try XCTUnwrap(store.load().first)
        XCTAssertEqual(loaded.matchingLatestRevision?.number, 1)
        try loaded.restoreRevision(1)
        XCTAssertEqual(loaded.firstQuoteSaved, true)
        XCTAssertFalse(try store.save(loaded, in: &jobs))
    }

    func testOriginalSinglePourJSONStillLoads() throws {
        let json = """
        {
          "id": "805DB3D7-A554-40FC-B3FB-3E652B194A61", "updated": 762000000,
          "title": "Original patio", "client": "Harper", "contractor": "Stone",
          "units": "Metric", "shape": "Slab", "first": 5, "second": 2, "depth": 0.1,
          "count": 1, "steps": 5, "bars": 0, "barCost": 0, "panels": 0, "panelCost": 0,
          "wastePercent": 10, "yieldM3": 0.02, "supply": "Ready-mix",
          "bulkPerM3": 120, "bagCost": 5, "laborCost": 50, "markupPercent": 15
        }
        """
        let job = try JSONDecoder().decode(Pour.self, from: Data(json.utf8))
        XCTAssertEqual(job.id.uuidString, "805DB3D7-A554-40FC-B3FB-3E652B194A61")
        XCTAssertEqual(job.cleanTitle, "Original patio")
        XCTAssertEqual(job.lines.count, 1)
        XCTAssertEqual(job.lines.first?.id, job.id)
        XCTAssertEqual(job.lines.first?.displayName, "Slab")
        XCTAssertEqual(job.deliveryCost, 0)
        XCTAssertEqual(job.minimumM3, 0)
        XCTAssertEqual(job.incrementM3, 0)
        let cost = try job.checked()
        XCTAssertEqual(cost.order, 1.1, accuracy: 1e-12)
        XCTAssertEqual(cost.bags, 55)
        XCTAssertEqual(cost.concrete, 132)
        XCTAssertEqual(cost.total, 209.30, accuracy: 0.001)

        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let store = JobStore(directory: path)
        var truck = job
        truck.bagCost = nil
        var bags = job
        bags.supply = .bag
        bags.bulkPerM3 = nil
        var broken = job
        broken.bulkPerM3 = nil
        try store.write([truck, bags, broken])
        let loaded = try store.load()
        XCTAssertEqual(loaded.count, 3)
        XCTAssertEqual(loaded[0].bagCost, 0)
        XCTAssertEqual(try loaded[0].checked().total, 209.30)
        XCTAssertEqual(loaded[1].bulkPerM3, 0)
        XCTAssertEqual(try loaded[1].checked().total, 373.75)
        XCTAssertNil(loaded[2].bulkPerM3)
        XCTAssertThrowsError(try loaded[2].checked())
    }

    func testCedarHouseIncludesOneDeliveryAndRoundsMarkupHalfUp() throws {
        let job = Pour.siteExample
        let yd = job.units.cubicMetresPerBulk
        let e = try job.checked()
        XCTAssertEqual(job.lines.map(\.displayName), ["Patio", "Entry steps", "Gate posts"])
        XCTAssertEqual(e.net / yd, (72 + 12 + 1.5 * Double.pi) / 27, accuracy: 1e-12)
        XCTAssertEqual(e.order, e.net * 1.1, accuracy: 1e-12)
        XCTAssertEqual(e.truckM3 / yd, 3.75, accuracy: 1e-12)
        XCTAssertEqual(e.bags, 163)
        XCTAssertEqual(e.concrete, 562.50)
        XCTAssertEqual(e.delivery, 95)
        XCTAssertEqual(e.truckCost, 657.50)
        XCTAssertEqual(e.bagsCost, 978)
        XCTAssertEqual(e.materials, 670.50)
        XCTAssertEqual(e.labor, 450)
        XCTAssertEqual(e.baseCost, 1215.50)
        XCTAssertEqual(e.markup, 182.33)
        XCTAssertEqual(e.total, 1397.83)
    }

    func testBagQuoteExcludesTruckTerms() throws {
        var job = Pour.siteExample
        job.supply = .bag
        job.minimumM3 = 12
        job.deliveryCost = 250
        let e = try job.checked()
        XCTAssertEqual(e.bags, 163)
        XCTAssertEqual(e.concrete, 978)
        XCTAssertEqual(e.delivery, 0)
        XCTAssertEqual(e.baseCost, 1536)
        XCTAssertEqual(e.markup, 230.40)
        XCTAssertEqual(e.total, 1766.40)
    }

    func testOrderUsesPerLineAllowancesAndPoolsBeforeRounding() throws {
        var job = Pour.example
        job.lines = [
            PourLine(first: 1, second: 1, depth: 0.01, wastePercent: 0),
            PourLine(first: 1, second: 1, depth: 0.008, wastePercent: 25)
        ]
        job.yieldM3 = 0.02
        job.incrementM3 = 0.02
        let estimate = try job.estimate()
        XCTAssertEqual(estimate.net, 0.018, accuracy: 1e-12)
        XCTAssertEqual(estimate.order, 0.02, accuracy: 1e-12)
        XCTAssertEqual(estimate.bags, 1)
        XCTAssertEqual(estimate.truckM3, 0.02, accuracy: 1e-12)
        job.lines[1].wastePercent = 25.01
        let larger = try job.estimate()
        XCTAssertEqual(larger.bags, 2)
        XCTAssertEqual(larger.truckM3, 0.04, accuracy: 1e-12)
    }

    func testSupplierMinimumThenIncrementsOnlyAffectReadyMix() throws {
        var job = Pour.example
        let yard = job.units.cubicMetresPerBulk
        job.minimumM3 = 3.1 * yard
        job.incrementM3 = 0.25 * yard
        let cost = try job.estimate()
        XCTAssertEqual(cost.order / yard, 79.2 / 27, accuracy: 1e-12)
        XCTAssertEqual(cost.truckM3 / yard, 3.25, accuracy: 1e-12)
        XCTAssertEqual(cost.truckCost, 487.50)
        XCTAssertEqual(cost.bags, 132)
        job.incrementM3 = 0
        XCTAssertEqual(try job.estimate().truckCost, 465)
        job.minimumM3 = 0
        XCTAssertEqual(try job.estimate().truckCost, 440)
    }

    func testRoundEachMonetaryComponentBeforeMarkup() throws {
        var job = Pour.example
        job.lines = [PourLine(first: 1, second: 1, depth: 1, wastePercent: 0)]
        job.bulkPerM3 = 1.005
        job.deliveryCost = 1.005
        job.laborCost = 1.005
        job.markupPercent = 50
        let e = try job.estimate()
        XCTAssertEqual(e.truckCost, 2.02)
        XCTAssertEqual(e.truckDelivery, 1.01)
        XCTAssertEqual(e.baseCost, 3.03)
        XCTAssertEqual(e.markup, 1.52)
        XCTAssertEqual(e.total, 4.55)
        job.supply = .bag
        job.deliveryCost = 0.125
        let alternate = try job.checked()
        XCTAssertEqual(alternate.truckDelivery, 0.13)
        XCTAssertEqual(alternate.delivery, 0)
        XCTAssertEqual(alternate.truckCost, 1.14)
    }

    func testDisplayUnitsAndSaveRoundTripPreservePhysicalAmounts() throws {
        var job = Pour.siteExample
        let original = try job.estimate()
        let feet = job.lines[0].dimensions(job.units)
        job.units = .metric
        XCTAssertNotEqual(feet, job.lines[0].dimensions(job.units))
        XCTAssertEqual(job.dimensions, job.lines[0].dimensions(job.units))
        XCTAssertEqual(try job.estimate(), original)
        let saved = try JSONEncoder().encode(job)
        let restored = try JSONDecoder().decode(Pour.self, from: saved)
        XCTAssertEqual(restored, job)
        XCTAssertEqual(try restored.estimate(), original)
    }

    func testFirstSectionBridgesLegacyChangesAndRemoval() throws {
        var job = Pour.siteExample
        let id = job.id
        job.first = 7
        XCTAssertEqual(job.lines[0].first, 7)
        job.lines[0].first = 9
        XCTAssertEqual(job.first, 9)
        job.lines.removeFirst()
        XCTAssertEqual(job.shape, .stairs)
        XCTAssertEqual(job.steps, 3)
        XCTAssertEqual(job.lines[0].displayName, "Entry steps")
        XCTAssertEqual(job.lines[0].id, id)
        job.lines.removeLast()
        job.lines.removeLast()
        XCTAssertEqual(job.lines.count, 1)
        XCTAssertEqual(try job.estimate().net / job.units.cubicMetresPerBagUnit, 12, accuracy: 1e-12)
    }

    func testFiftyIdenticalSectionsGetUniqueIDsWithoutAnExtraBag() throws {
        var job = Pour.example
        let line = PourLine(first: 1, second: 1, depth: 0.02, wastePercent: 0)
        job.lines = Array(repeating: line, count: 50)
        XCTAssertEqual(Set(job.lines.map(\.id)).count, 50)
        job.yieldM3 = 0.02
        job.incrementM3 = 0.05
        let cost = try job.estimate()
        XCTAssertEqual(cost.bags, 50)
        XCTAssertEqual(cost.truckM3, 1, accuracy: 1e-12)
        job.lines.append(line)
        XCTAssertThrowsError(try job.checked())
    }

    func testAnyInvalidSectionPreventsPartialQuote() throws {
        var job = Pour.siteExample
        job.lines[1].depth = nil
        XCTAssertThrowsError(try job.checked())
        job = .siteExample
        job.lines[2].wastePercent = .nan
        XCTAssertThrowsError(try job.checked())
        job = .siteExample
        job.lines[1].steps = 101
        XCTAssertThrowsError(try job.checked())
        job = .siteExample
        job.lines[2].count = 0
        XCTAssertThrowsError(try job.checked())
    }

    func testClearedSupplierTermsAndInvalidRatesStayInvalid() throws {
        let fields: [WritableKeyPath<Pour, Double?>] = [
            \.deliveryCost, \.minimumM3, \.incrementM3, \.bulkPerM3, \.bagCost
        ]
        for field in fields {
            var job = Pour.siteExample
            job[keyPath: field] = nil
            XCTAssertNil(job[keyPath: field])
            XCTAssertThrowsError(try job.checked())
            job[keyPath: field] = -1
            XCTAssertThrowsError(try job.checked())
            job[keyPath: field] = .infinity
            XCTAssertThrowsError(try job.checked())
            job[keyPath: field] = .nan
            XCTAssertThrowsError(try job.checked())
            job[keyPath: field] = 0
            XCTAssertNoThrow(try job.checked())
        }
    }

    func testExtremeValuesCannotOverflowBagOrTruckCounts() {
        var job = Pour.example
        job.incrementM3 = 1e-18
        XCTAssertThrowsError(try job.estimate())
        job = .example
        job.yieldM3 = 1e-18
        XCTAssertThrowsError(try job.estimate())
        job = .example
        job.bagCost = 1e9
        XCTAssertThrowsError(try job.estimate())
        job = .example
        let huge = PourLine(first: 1000, second: 1000, depth: 0.6, wastePercent: 0)
        job.lines = [huge, huge]
        XCTAssertThrowsError(try job.estimate())
    }

    func testFreeEditionCountsOwnSavedJobsOnly() {
        let own = (0..<3).map { index -> Pour in
            var job = Pour()
            job.title = "Job \(index)"
            return job
        }
        XCTAssertFalse(JobStore.reachedLimit([], unlocked: false))
        XCTAssertFalse(JobStore.reachedLimit(Array(own.prefix(2)) + [.siteExample, .example], unlocked: false))
        XCTAssertTrue(JobStore.reachedLimit(own, unlocked: false))
        XCTAssertFalse(JobStore.reachedLimit(own, unlocked: true))
    }
}
