import Foundation

enum ProfitTargetError: String, LocalizedError {
    case invalid = "Enter a margin from 0 to 83.33% with up to two decimal places."
    case noRate = "Enter a positive price for the selected supply method."
    case noCost = "A positive job cost is required."
    case limit = "This target requires more than 500% markup."
    case stale = "Costs have changed. Review the new price before applying."
    var errorDescription: String? { rawValue }
}

struct ProfitTarget {
    private let original: Pour
    let current: Estimate
    let proposed: Estimate
    let markupPercent: Double
    let deltaCents: Int64

    static func parse(_ text: String) throws -> Double {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.range(of: #"^(?:[0-9]{1,2}(?:[.,][0-9]{1,2})?|[.,][0-9]{1,2})$"#,
                      options: .regularExpression) != nil,
              let value = parseAmount(s), value <= 83.33 else { throw ProfitTargetError.invalid }
        return value
    }

    static func marginText(_ e: Estimate) -> String {
        let total = Int64((e.total * 100).rounded())
        let profit = Int64((e.markup * 100).rounded())
        guard total > 0 else { return "—" }
        // Never present a margin just below the requested threshold as meeting it.
        let bp = profit * 10_000 / total
        if bp == 0 && profit > 0 { return "<0.01%" }
        return valueText(Double(bp) / 100, to: 2) + "%"
    }

    init(job: Pour, percent: Double) throws {
        guard percent.isFinite, (0...83.33).contains(percent) else { throw ProfitTargetError.invalid }
        let bp = Int64((percent * 100).rounded())
        guard Double(bp) / 100 == percent else { throw ProfitTargetError.invalid }
        let before = try job.estimate()
        guard (job.rate ?? 0) > 0 else { throw ProfitTargetError.noRate }
        let cost = Int64((before.baseCost * 100).rounded())
        guard cost > 0 else { throw ProfitTargetError.noCost }
        // ceil(cost cents / (1 - margin)), exact through the engine's $1B cost limit.
        let divisor = 10_000 - bp
        let price = (cost * 10_000 + divisor - 1) / divisor
        guard price <= 6 * cost else { throw ProfitTargetError.limit }
        var preview = job
        let markup = Double(price - cost) * 100 / Double(cost)
        preview.markupPercent = markup
        let result = try preview.estimate()
        guard Int64((result.total * 100).rounded()) == price else { throw ProfitTargetError.stale }
        original = job
        current = before
        proposed = result
        markupPercent = markup
        deltaCents = price - Int64((before.total * 100).rounded())
    }

    func apply(to job: inout Pour) throws {
        guard job == original else { throw ProfitTargetError.stale }
        job.markupPercent = markupPercent
    }
}
