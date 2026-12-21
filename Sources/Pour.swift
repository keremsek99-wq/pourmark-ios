import Foundation

enum PourShape: String, Codable, CaseIterable, Identifiable {
    case slab = "Slab"
    case footing = "Footing"
    case column = "Column"
    case stairs = "Stairs"
    case curb = "Curb"
    var id: String { rawValue }

    var first: String { self == .column ? "Height" : (self == .stairs ? "Flight width" : "Length") }
    var second: String { self == .column ? "Diameter" : (self == .stairs ? "Tread run" : "Width") }
    var third: String { self == .slab ? "Thickness" : (self == .stairs ? "Riser" : "Depth") }
}

enum PourUnits: String, Codable, CaseIterable, Identifiable {
    case us = "US"
    case metric = "Metric"
    var id: String { rawValue }
    var long: String { self == .us ? "ft" : "m" }
    var short: String { self == .us ? "in" : "cm" }
    var bulk: String { self == .us ? "yd³" : "m³" }
    var bag: String { self == .us ? "ft³" : "L" }

    // All lengths and yields are stored in SI. Changing display units does not reprice the job.
    var metresPerLong: Double { self == .us ? 0.3048 : 1 }
    var metresPerShort: Double { self == .us ? 0.0254 : 0.01 }
    var cubicMetresPerBulk: Double { self == .us ? 0.764554857984 : 1 }
    var cubicMetresPerBagUnit: Double { self == .us ? 0.028316846592 : 0.001 }
}

enum Supply: String, Codable, CaseIterable, Identifiable {
    case truck = "Ready-mix"
    case bag = "Bags"
    var id: String { rawValue }
}

struct Estimate: Equatable {
    let net: Double  // m³
    let order: Double  // m³ after each line's allowance, before supplier rounding
    let bags: Int
    let truckM3: Double
    let truckCost: Double  // concrete and a single delivery charge
    let truckDelivery: Double  // rounded fee for comparison even when bags are selected
    let bagsCost: Double
    let concrete: Double
    let delivery: Double
    let rebar: Double
    let forms: Double
    let materials: Double  // USD
    let labor: Double
    let baseCost: Double
    let markup: Double
    let total: Double
}

enum PourError: String, LocalizedError {
    case dimensions = "Enter positive dimensions for the selected shape."
    case count = "Use between 1 and 999 identical pieces."
    case steps = "Use between 1 and 100 equal steps."
    case extras = "Use whole bar and panel counts and nonnegative unit prices."
    case waste = "Set the extra allowance between 0 and 100%."
    case yield = "Enter the volume produced by one bag."
    case lines = "Use between 1 and 50 sections per estimate."
    case supplier = "Enter nonnegative delivery, minimum and increment values. Use zero to disable."
    case price = "Enter valid, nonnegative costs and a markup from 0 to 500%."
    case scale = "These quantities are outside the calculator’s supported range."
    case title = "Give this job a name before saving or sharing."
    var errorDescription: String? { rawValue }
}

struct PourLine: Identifiable, Equatable, Codable {
    var id = UUID()
    var name = ""
    var shape: PourShape = .slab
    var first: Double? = nil
    var second: Double? = nil
    var depth: Double? = nil
    var count = 1
    var steps = 5
    var wastePercent: Double? = 10

    var displayName: String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? shape.rawValue : clean
    }

    func netM3() throws -> Double {
        guard let a = first, let b = second, a.isFinite, b.isFinite, a > 0, b > 0 else {
            throw PourError.dimensions
        }
        guard (1...999).contains(count) else { throw PourError.count }
        let single: Double
        if shape == .column {
            single = Double.pi * b * b * 0.25 * a
        } else {
            guard let depth, depth.isFinite, depth > 0 else { throw PourError.dimensions }
            if shape == .stairs {
                guard (1...100).contains(steps) else { throw PourError.steps }
                single = a * b * depth * Double(steps * (steps + 1)) / 2
            } else {
                single = a * b * depth
            }
        }
        let net = single * Double(count)
        guard (0.000001...1_000_000).contains(net) else { throw PourError.scale }
        return net
    }

    func orderM3() throws -> Double {
        try applyingAllowance(to: netM3())
    }

    fileprivate func applyingAllowance(to net: Double) throws -> Double {
        guard let wastePercent, wastePercent.isFinite, (0...100).contains(wastePercent) else { throw PourError.waste }
        let order = net * (1 + wastePercent / 100)
        guard order <= 1_000_000 else { throw PourError.scale }
        return order
    }

    func dimensions(_ units: PourUnits) -> String {
        guard let first, let second else { return "" }
        let x = valueText(first / units.metresPerLong) + " " + units.long
        let secondScale = shape == .slab ? units.metresPerLong : units.metresPerShort
        let y = valueText(second / secondScale) + " " + (shape == .slab ? units.long : units.short)
        if shape == .column { return "\(x) high × \(y) diameter" }
        guard let depth else { return "" }
        let z = valueText(depth / units.metresPerShort) + " " + units.short
        if shape == .stairs { return "\(x) wide, \(steps) × (\(y) run, \(z) rise)" }
        return "\(x) × \(y) × \(z)"
    }
}

// A missing terms object is a v0.1 job or a job with standard terms. An
// individual nil amount inside an object means the user cleared that field.
private struct TruckTerms: Codable, Equatable {
    var deliveryCost: Double? = 0
    var minimumM3: Double? = 0
    var incrementM3: Double? = 0
}

private struct VolumeSum {
    private(set) var total = 0.0
    private var compensation = 0.0

    // A sequence of small sections must not push an exact order into the next bag.
    mutating func add(_ quantity: Double) {
        let y = quantity - compensation
        let next = total + y
        compensation = (next - total) - y
        total = next
    }
}

struct Pour: Codable, Equatable, Identifiable {
    init() {}

    var id = UUID()
    var updated = Date()
    var title = ""
    var client = ""
    var contractor = ""
    var units: PourUnits = .us
    var shape: PourShape = .slab
    var first: Double?
    var second: Double?
    var depth: Double?
    var count = 1
    var steps = 5
    var bars: Double? = 0
    var barCost: Double? = 0
    var panels: Double? = 0
    var panelCost: Double? = 0
    var logo: Data?
    var wastePercent: Double? = 10
    var yieldM3: Double? = 0.6 * PourUnits.us.cubicMetresPerBagUnit
    var supply: Supply = .truck
    var bulkPerM3: Double? = 0
    var bagCost: Double? = 0
    var laborCost: Double? = 0
    var markupPercent: Double? = 0
    private var firstLineName: String?
    private var additionalLines: [PourLine]?
    private var supplierTerms: TruckTerms?
    // Earlier estimates have no saved offers. These records are private to this job.
    private var supplierBids: [SupplierBid]?
    // Optional so pre-history estimates keep decoding without a migration.
    var quoteHistory: QuoteHistory?
    // Kept out of quote comparisons. Older files predate both markers.
    var sampleOrigin: Bool?
    var firstQuoteSaved: Bool?

    var isExample: Bool {
        if let sampleOrigin { return sampleOrigin }
        return cleanTitle == "Cedar House" || cleanTitle == "Patio sample" ||
            contractor == "Fieldstone Concrete" || bids.contains { $0.name.hasSuffix(" · sample") }
    }

    // A revision contains only the terms that produced the estimate. The
    // history owns a pool of unique logos and the job owns the list of bids.
    var revisionInputs: Pour {
        var copy = self
        copy.title = cleanTitle
        copy.updated = Date(timeIntervalSinceReferenceDate: 0)
        copy.logo = nil
        copy.supplierBids = nil
        copy.quoteHistory = nil
        copy.sampleOrigin = nil
        copy.firstQuoteSaved = nil
        return copy
    }

    func duplicateEstimate() -> Pour {
        var copy = self
        copy.id = UUID()
        copy.title = String(title.prefix(50)) + " copy"
        copy.quoteHistory = nil
        if isExample { copy.sampleOrigin = true }
        // Resaving an already priced copy isn't a newly completed takeoff.
        if (rate ?? 0) > 0 || !revisions.isEmpty { copy.firstQuoteSaved = true }
        return copy
    }

    /// Only pricing inputs are portable between clients. Keep the original
    /// SI values so display preferences never introduce a second rounding.
    func rateTemplate() -> Pour {
        var blank = Pour()
        blank.units = units
        blank.supply = supply
        blank.yieldM3 = yieldM3
        blank.bulkPerM3 = bulkPerM3
        blank.bagCost = bagCost
        blank.supplierTerms = supplierTerms
        blank.barCost = barCost
        blank.panelCost = panelCost
        blank.markupPercent = markupPercent
        if isExample { blank.sampleOrigin = true }
        return blank
    }

    mutating func restoreRevision(_ number: Int) throws {
        var original = try frozenQuote(number)
        original.supplierBids = supplierBids
        original.quoteHistory = quoteHistory
        original.updated = updated
        original.sampleOrigin = sampleOrigin
        original.firstQuoteSaved = firstQuoteSaved
        self = original
    }

    var bids: [SupplierBid] { supplierBids ?? [] }

    mutating func saveBid(_ draft: SupplierBid) throws {
        var all = bids
        var bid = draft
        bid.name = bid.name.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try bid.quote(for: self)
        guard !all.contains(where: {
            $0.id != bid.id && $0.name.caseInsensitiveCompare(bid.name) == .orderedSame
        }) else { throw BidError.duplicate }
        if let index = all.firstIndex(where: { $0.id == bid.id }) {
            all[index] = bid
        } else {
            guard all.count < SupplierBid.limit else { throw BidError.limit }
            all.append(bid)
        }
        supplierBids = all
    }

    mutating func removeBid(_ id: UUID) {
        let rest = bids.filter { $0.id != id }
        supplierBids = rest.isEmpty ? nil : rest
    }

    private var terms: TruckTerms {
        get { supplierTerms ?? TruckTerms() }
        set { supplierTerms = newValue == TruckTerms() ? nil : newValue }
    }
    var deliveryCost: Double? {
        get { terms.deliveryCost }
        set { terms.deliveryCost = newValue }
    }
    var minimumM3: Double? {
        get { terms.minimumM3 }
        set { terms.minimumM3 = newValue }
    }
    var incrementM3: Double? {
        get { terms.incrementM3 }
        set { terms.incrementM3 = newValue }
    }

    // The first section is always the v0.1 record itself. This also preserves the
    // values of existing bindings to the original shape and dimension fields.
    private var firstLine: PourLine {
        PourLine(id: id, name: firstLineName ?? "", shape: shape, first: first,
                 second: second, depth: depth, count: count, steps: steps, wastePercent: wastePercent)
    }
    var lines: [PourLine] {
        get { [firstLine] + (additionalLines ?? []) }
        set {
            guard let line = newValue.first else { return }
            firstLineName = line.name.isEmpty ? nil : line.name
            shape = line.shape
            first = line.first
            second = line.second
            depth = line.depth
            count = line.count
            steps = line.steps
            wastePercent = line.wastePercent
            var used: Set<UUID> = [id]
            let remaining = newValue.dropFirst().map { item in
                var copy = item
                while !used.insert(copy.id).inserted { copy.id = UUID() }
                return copy
            }
            additionalLines = remaining.isEmpty ? nil : remaining
        }
    }

    var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var secondScale: Double { shape == .slab ? units.metresPerLong : units.metresPerShort }
    var secondUnit: String { shape == .slab ? units.long : units.short }
    var rate: Double? { supply == .truck ? bulkPerM3.map { $0 * units.cubicMetresPerBulk } : bagCost }

    static var example: Pour {
        var p = Pour()
        p.sampleOrigin = true
        p.title = "Patio sample"
        p.first = 18 * p.units.metresPerLong
        p.second = 12 * p.units.metresPerLong
        p.depth = 4 * p.units.metresPerShort
        p.bulkPerM3 = 150 / p.units.cubicMetresPerBulk
        p.bagCost = 6
        p.laborCost = 300
        p.markupPercent = 15
        return p
    }

    static var siteExample: Pour {
        var p = Pour.example
        p.title = "Cedar House"
        p.client = "Morgan Ellis"
        p.contractor = "Fieldstone Concrete"
        let ft = p.units.metresPerLong
        let inch = p.units.metresPerShort
        let yard = p.units.cubicMetresPerBulk
        var patio = p.firstLine
        patio.name = "Patio"
        let stairs = PourLine(name: "Entry steps", shape: .stairs, first: 4 * ft,
                              second: 12 * inch, depth: 6 * inch, steps: 3)
        let posts = PourLine(name: "Gate posts", shape: .column, first: 3 * ft,
                             second: 12 * inch, count: 2)
        p.lines = [patio, stairs, posts]
        p.minimumM3 = 3 * yard
        p.incrementM3 = 0.25 * yard
        p.deliveryCost = 95
        p.bars = 8
        p.barCost = 6.50
        p.panels = 4
        p.panelCost = 14
        p.laborCost = 450
        p.supplierBids = [
            SupplierBid(name: "Central · sample", rate: p.bulkPerM3, minimum: p.minimumM3,
                        increment: p.incrementM3, delivery: p.deliveryCost),
            SupplierBid(name: "River · sample", rate: 140 / yard, minimum: 5 * yard,
                        increment: 0.5 * yard, delivery: 0),
            SupplierBid(name: "North · sample", rate: 160 / yard, minimum: 2 * yard,
                        increment: 0.25 * yard, delivery: 10)
        ]
        return p
    }

    func estimate() throws -> Estimate {
        let sections = lines
        guard (1...50).contains(sections.count) else { throw PourError.lines }
        var net = VolumeSum()
        var needed = VolumeSum()
        for section in sections {
            let volume = try section.netM3()
            net.add(volume)
            needed.add(try section.applyingAllowance(to: volume))
        }
        let order = needed.total
        guard order <= 1_000_000 else { throw PourError.scale }
        guard let yieldM3, yieldM3.isFinite, yieldM3 > 0 else { throw PourError.yield }
        guard let minimumM3, minimumM3.isFinite, (0...1_000_000).contains(minimumM3),
              let incrementM3, incrementM3.isFinite, (0...1_000_000).contains(incrementM3),
              let deliveryCost, deliveryCost.isFinite, deliveryCost >= 0 else {
            throw PourError.supplier
        }
        // Round only after pooling same-mix sections. Allow a few ULPs for
        // exact quantities represented through binary unit conversions.
        func wholeUnits(_ ratio: Double) throws -> Double {
            guard ratio > 0, ratio <= 1_000_000_000 else { throw PourError.scale }
            return max(1, ceil(ratio - 8 * ratio.ulp))
        }
        let bags = Int(try wholeUnits(order / yieldM3))
        let target = max(order, minimumM3)
        var truckM3 = target
        if incrementM3 > 0 {
            truckM3 = try wholeUnits(target / incrementM3) * incrementM3
        }
        guard truckM3 <= 1_000_000 else { throw PourError.scale }
        guard let bulkPerM3, bulkPerM3.isFinite, bulkPerM3 >= 0,
              let bagCost, bagCost.isFinite, bagCost >= 0,
              let laborCost, laborCost.isFinite, laborCost >= 0,
              let markupPercent, markupPercent.isFinite, (0...500).contains(markupPercent) else { throw PourError.price }
        func itemCost(_ quantity: Double?, _ unit: Double?) throws -> Double {
            guard let quantity, quantity.rounded() == quantity, (0...1_000_000).contains(quantity),
                  let unit, unit.isFinite, unit >= 0 else { throw PourError.extras }
            return quantity * unit
        }
        let rawTruck = bulkPerM3 * truckM3
        let rawBags = bagCost * Double(bags)
        let rawBars = try itemCost(bars, barCost)
        let rawForms = try itemCost(panels, panelCost)
        let largest = max(rawTruck + deliveryCost, rawBags)
        guard largest + rawBars + rawForms + laborCost <= 1_000_000_000 else { throw PourError.scale }
        func cents(_ value: Double) -> Double {
            let scaled = value * 100
            return (scaled + scaled.ulp * 4).rounded() / 100
        }
        let truckConcrete = cents(rawTruck)
        let fee = cents(deliveryCost)
        let truckCost = cents(truckConcrete + fee)
        let bagsCost = cents(rawBags)
        let concrete = supply == .truck ? truckConcrete : bagsCost
        let delivery = supply == .truck ? fee : 0
        let rebar = cents(rawBars)
        let forms = cents(rawForms)
        let materials = cents(concrete + rebar + forms)
        let labor = cents(laborCost)
        let baseCost = cents(materials + delivery + labor)
        let markup = cents(baseCost * markupPercent / 100)
        return Estimate(net: net.total, order: order, bags: bags, truckM3: truckM3,
                        truckCost: truckCost, truckDelivery: fee, bagsCost: bagsCost, concrete: concrete,
                        delivery: delivery, rebar: rebar, forms: forms, materials: materials,
                        labor: labor, baseCost: baseCost, markup: markup, total: cents(baseCost + markup))
    }

    func checked() throws -> Estimate {
        guard !cleanTitle.isEmpty else { throw PourError.title }
        return try estimate()
    }

    var dimensions: String { firstLine.dimensions(units) }
}

func valueText(_ value: Double, to digits: Int = 4) -> String {
    if value > 0 && value < pow(10.0, -Double(digits)) { return "<" + valueText(pow(10.0, -Double(digits)), to: digits) }
    return value.formatted(.number.locale(Locale(identifier: "en_US")).precision(.fractionLength(0...digits)).grouping(.never))
}

func dollars(_ value: Double) -> String {
    value.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")))
}

func parseAmount(_ input: String) -> Double? {
    var clean = input.trimmingCharacters(in: .whitespacesAndNewlines)
    // A lone comma in "1,200" is ambiguous. Never silently turn $1,200 into $1.20.
    if clean.contains(",") {
        func matches(_ pattern: String) -> Bool {
            clean.range(of: pattern, options: .regularExpression) != nil
        }
        if matches(#"^[1-9][0-9]{0,2},[0-9]{3}$"#) { return nil }
        if matches(#"^[1-9][0-9]{0,2}(,[0-9]{3})+(\.[0-9]+)?$"#) {
            clean = clean.replacingOccurrences(of: ",", with: "")
        } else if matches(#"^[1-9][0-9]{0,2}(\.[0-9]{3})+,[0-9]+$"#) {
            clean = clean.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        } else if matches(#"^[0-9]*,[0-9]*$"#) {
            clean = clean.replacingOccurrences(of: ",", with: ".")
        } else {
            return nil
        }
    }
    guard !clean.isEmpty, clean.allSatisfy({ "0123456789.".contains($0) }),
          let amount = Double(clean), amount.isFinite, amount <= 1_000_000_000 else { return nil }
    return amount
}
