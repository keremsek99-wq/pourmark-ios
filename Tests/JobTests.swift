import XCTest
@testable import PourMark

final class JobTests: XCTestCase {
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
}
