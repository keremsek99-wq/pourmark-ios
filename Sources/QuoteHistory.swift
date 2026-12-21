import Foundation

enum QuoteHistoryError: String, LocalizedError {
    case unpriced = "Enter a positive supply rate to save a priced quote."
    case unchanged = "This estimate already matches the latest revision."
    case full = "All 20 revisions are saved. Duplicate this estimate to start a separate history."
    case unavailable = "This revision could not be verified. Your working estimate is unchanged."
    var errorDescription: String? { rawValue }
}

struct QuoteRevision: Codable, Equatable, Identifiable {
    let number: Int
    let issuedAt: Date
    let issuedOffset: Int
    var issuedZone: TimeZone { TimeZone(secondsFromGMT: issuedOffset) ?? .current }
    var displayDate: String {
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened)
        style.timeZone = issuedZone
        return issuedAt.formatted(style)
    }
    let total: Double
    let baseCost: Double
    let inputs: Pour
    fileprivate let logoIndex: Int?
    var id: Int { number }
    var label: String { String(format: "R%02d", number) }
}

struct QuoteHistory: Codable, Equatable {
    static let limit = 20
    private(set) var entries: [QuoteRevision] = []
    private(set) var logos: [Data] = []

    fileprivate mutating func append(_ job: Pour, at date: Date, zone: TimeZone) throws {
        guard entries.count < Self.limit else { throw QuoteHistoryError.full }
        let estimate = try job.checked()
        guard (job.rate ?? 0) > 0, estimate.total > 0 else { throw QuoteHistoryError.unpriced }
        guard job.matchingLatestRevision == nil else { throw QuoteHistoryError.unchanged }
        guard entries.enumerated().allSatisfy({ pair in
            pair.element.number == pair.offset + 1 && pair.element.inputs.id == job.id
        }) else { throw QuoteHistoryError.unavailable }
        var logoIndex: Int?
        if let bytes = job.logo {
            if let index = logos.firstIndex(of: bytes) {
                logoIndex = index
            } else {
                logoIndex = logos.count
                logos.append(bytes)
            }
        }
        entries.append(QuoteRevision(number: entries.count + 1, issuedAt: date, issuedOffset: zone.secondsFromGMT(for: date),
                                     total: estimate.total,
                                     baseCost: estimate.baseCost, inputs: job.revisionInputs, logoIndex: logoIndex))
    }
}

extension Pour {
    var revisions: [QuoteRevision] { quoteHistory?.entries ?? [] }

    var matchingLatestRevision: QuoteRevision? {
        guard let last = revisions.last, last.inputs == revisionInputs,
              let original = try? frozenQuote(last.number), original.logo == logo else { return nil }
        return last
    }

    /// The caller persists the complete job in a single atomic write. A failed
    /// write leaves both this value and the next revision number unchanged.
    func savingRevision(at date: Date = .now, zone: TimeZone = .current, persist: (Pour) throws -> Void) throws -> Pour {
        var next = self
        var history = quoteHistory ?? QuoteHistory()
        try history.append(self, at: date, zone: zone)
        next.quoteHistory = history
        next.title = cleanTitle
        next.updated = date
        try persist(next)
        return next
    }

    func frozenQuote(_ number: Int) throws -> Pour {
        guard let archive = quoteHistory, (1...QuoteHistory.limit).contains(number),
              archive.entries.indices.contains(number - 1) else { throw QuoteHistoryError.unavailable }
        let entry = archive.entries[number - 1]
        var snapshot = entry.inputs
        guard entry.number == number, snapshot.id == id, snapshot.quoteHistory == nil,
              snapshot.bids.isEmpty, snapshot.logo == nil, (snapshot.rate ?? 0) > 0,
              let estimate = try? snapshot.checked(), estimate.total == entry.total,
              estimate.baseCost == entry.baseCost else { throw QuoteHistoryError.unavailable }
        if let index = entry.logoIndex {
            guard archive.logos.indices.contains(index) else { throw QuoteHistoryError.unavailable }
            snapshot.logo = archive.logos[index]
        }
        snapshot.updated = entry.issuedAt
        return snapshot
    }
}

struct QuoteComparison {
    let original: Pour
    let working: Pour
    let before: Estimate
    let after: Estimate?

    init(working: Pour, number: Int) throws {
        let saved = try working.frozenQuote(number)
        self.working = working
        original = saved
        before = try saved.checked()
        if (working.rate ?? 0) > 0, let value = try? working.checked(), value.total > 0 {
            after = value
        } else {
            after = nil
        }
    }

    var clientChanged: Bool { original.client != working.client }
    var scopeChanged: Bool { original.lines != working.lines }
    var changed: Bool { original.revisionInputs != working.revisionInputs || original.logo != working.logo }
    var totalDelta: Double? { after.map { (($0.total - before.total) * 100).rounded() / 100 } }
    var costDelta: Double? { after.map { (($0.baseCost - before.baseCost) * 100).rounded() / 100 } }
    var contributionDelta: Double? { after.map { (($0.markup - before.markup) * 100).rounded() / 100 } }
    static func margin(_ estimate: Estimate) -> Double {
        estimate.total > 0 ? 100 * estimate.markup / estimate.total : 0
    }
}
