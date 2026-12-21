import Foundation

enum BidError: String, LocalizedError {
    case name = "Give the supplier a name of up to 40 characters."
    case rate = "Enter a positive price per unit of concrete."
    case duplicate = "Use a different name for each offer."
    case limit = "Each job can hold ten bids. Remove one before adding another."
    case stale = "The job or offer changed. Review the latest totals before applying."
    var errorDescription: String? { rawValue }
}

// All rates are USD/m³ and quantities are m³. The editor converts display units.
struct SupplierBid: Codable, Equatable, Identifiable {
    static let limit = 10
    var id = UUID()
    var name = ""
    var rate: Double?
    var minimum: Double? = 0
    var increment: Double? = 0
    var delivery: Double? = 0

    static func current(_ job: Pour) -> SupplierBid {
        SupplierBid(rate: job.bulkPerM3, minimum: job.minimumM3,
                    increment: job.incrementM3, delivery: job.deliveryCost)
    }

    func matches(_ job: Pour) -> Bool {
        job.supply == .truck && rate == job.bulkPerM3 && minimum == job.minimumM3 &&
        increment == job.incrementM3 && delivery == job.deliveryCost
    }

    // Reuse the same rounding, order and pricing rules as the PDF and Costs tab.
    fileprivate func replacingTerms(in job: Pour) throws -> Pour {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, label.count <= 40 else { throw BidError.name }
        guard let rate, rate.isFinite, rate > 0 else { throw BidError.rate }
        var copy = job
        copy.supply = .truck
        copy.bulkPerM3 = rate
        copy.minimumM3 = minimum
        copy.incrementM3 = increment
        copy.deliveryCost = delivery
        return copy
    }

    func quote(for job: Pour) throws -> BidQuote {
        let estimate = try replacingTerms(in: job).estimate()
        return BidQuote(bid: self, baseline: job, estimate: estimate)
    }
}

struct BidQuote: Identifiable {
    let bid: SupplierBid
    let baseline: Pour
    let estimate: Estimate
    var id: UUID { bid.id }

    // Quantities-only estimates have no meaningful savings baseline.
    var savings: Double? {
        guard (baseline.rate ?? 0) > 0, let old = try? baseline.estimate() else { return nil }
        return ((old.baseCost - estimate.baseCost) * 100).rounded() / 100
    }

    func apply(to job: inout Pour) throws {
        guard job == baseline, job.bids.contains(bid) else { throw BidError.stale }
        let replacement = try bid.replacingTerms(in: job)
        guard try replacement.estimate() == estimate else { throw BidError.stale }
        job = replacement
    }
}

struct BidRanking {
    let quotes: [BidQuote]
    // A larger order can make a previously valid offer exceed supported limits.
    // Keep those offers editable, out of the ranking and visible with a reason.
    let issues: [UUID: String]

    init(job: Pour) {
        var accepted: [BidQuote] = []
        var rejected: [UUID: String] = [:]
        for bid in job.bids {
            do { accepted.append(try bid.quote(for: job)) }
            catch { rejected[bid.id] = error.localizedDescription }
        }
        quotes = accepted.sorted { a, b in
            if a.estimate.truckCost == b.estimate.truckCost { return a.bid.name < b.bid.name }
            return a.estimate.truckCost < b.estimate.truckCost
        }
        issues = rejected
    }
}
