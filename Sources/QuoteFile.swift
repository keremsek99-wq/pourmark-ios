import SwiftUI
import PDFKit
import UIKit

struct QuoteFile: Identifiable {
    let id = UUID()
    let url: URL
    var internalCopy = false

    // Matching rates alone cannot identify a supplier. All four terms must match
    // exactly and two identical offers must never be attributed to either seller.
    static func appliedSupplier(_ job: Pour) -> String? {
        guard job.supply == .truck, (job.bulkPerM3 ?? 0) > 0 else { return nil }
        let matches = job.bids.filter { $0.matches(job) }
        guard matches.count == 1 else { return nil }
        let name = matches[0].name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    @MainActor static func create(_ job: Pour, internalCopy: Bool = false,
                                  revision: Int? = nil, issuedAt: Date = .now,
                                  issuedZone: TimeZone = .current) throws -> QuoteFile {
        let estimate = try job.checked()
        let report = try QuoteReport(job, estimate, internalCopy: internalCopy, revision: revision,
                                     issuedAt: issuedAt, issuedZone: issuedZone)
        let kind = internalCopy ? "Internal" : (report.priced ? "Estimate" : "Quantities")
        let version = revision.map { "-R\($0)" } ?? ""
        let name = "PourMark-\(kind)\(version)-\(UUID().uuidString.prefix(8)).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try report.write(to: url)
            return QuoteFile(url: url, internalCopy: internalCopy)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}

@MainActor
private struct QuoteReport {
    private struct Row {
        let number: Int
        let title, dimensions: String
        let net, extra, needed: String
    }

    private let job: Pour
    private let cost: Estimate
    private let internalCopy: Bool
    private let rows: [Row]
    private let logo: UIImage?
    private let date: String
    private let revision: Int?
    private let ink = UIColor(red: 0.075, green: 0.184, blue: 0.208, alpha: 1)
    private let muted = UIColor(red: 0.30, green: 0.38, blue: 0.39, alpha: 1)
    private let ember = UIColor(red: 0.70, green: 0.215, blue: 0.046, alpha: 1)
    private let pale = UIColor(red: 0.938, green: 0.952, blue: 0.944, alpha: 1)
    private let rule = UIColor(white: 0.84, alpha: 1)
    private let rowTop: CGFloat = 258
    private let rowHeight: CGFloat = 44
    private var units: PourUnits { job.units }
    var priced: Bool { (job.rate ?? 0) > 0 }

    init(_ job: Pour, _ cost: Estimate, internalCopy: Bool, revision: Int?, issuedAt: Date,
         issuedZone: TimeZone) throws {
        self.job = job
        self.cost = cost
        self.internalCopy = internalCopy
        self.revision = revision
        let style = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian),
                                     timeZone: issuedZone).month(.abbreviated).day().year()
        self.date = issuedAt.formatted(style)
        self.logo = job.logo.flatMap { UIImage(data: $0) }
        let scale = job.units.cubicMetresPerBulk
        self.rows = try job.lines.enumerated().map { index, item in
            let shape: String
            switch item.shape {
            case .stairs: shape = "Solid stairs"
            case .column: shape = "Round column"
            default: shape = item.shape.rawValue
            }
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = name.isEmpty || name == shape ? shape : "\(name) · \(shape)"
            return Row(number: index + 1, title: label,
                       dimensions: "\(item.count) × \(item.dimensions(job.units))",
                       net: valueText(try item.netM3() / scale),
                       extra: valueText(item.wastePercent ?? 0) + "%",
                       needed: valueText(try item.orderM3() / scale))
        }
    }

    func write(to url: URL) throws {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        // All pages share the same title, purchase summary, column labels and footer.
        // The final page also has to fit the full scope or the internal breakdown.
        let capacity = Int((720 - rowTop) / rowHeight)
        let lastCapacity = Int((728 - rowTop - (internalCopy ? 294 : 150)) / rowHeight)
        var pages: [ArraySlice<Row>] = []
        var pending = rows[...]
        while pending.count > lastCapacity {
            let beforeLast = (pending.count - lastCapacity + capacity - 1) / capacity
            let count = max(pending.count - lastCapacity - (beforeLast - 1) * capacity,
                            (pending.count + beforeLast) / (beforeLast + 1))
            pages.append(pending.prefix(count))
            pending = pending.dropFirst(count)
        }
        pages.append(pending)
        try renderer.writePDF(to: url) { context in
            for (i, pageRows) in pages.enumerated() {
                context.beginPage()
                header()
                var y = rowTop
                for row in pageRows {
                    section(row, at: y)
                    y += rowHeight
                }
                if i == pages.count - 1 {
                    totals(at: y)
                    if internalCopy { costs(at: y + 46) }
                    else { scope(at: y + 46) }
                } else {
                    line("Continued on the next page", 42, y + 6, 528, 10, .medium, muted, right: true)
                }
                box(42, 738, 528, 0.7, rule)
                let footer = internalCopy ? "Internal costing  /  Confidential" : "PourMark  /  \(date)"
                line(footer, 42, 750, 366, 10, .semibold, internalCopy ? ember : muted)
                line("\(i + 1)  /  \(pages.count)", 426, 750, 144, 10, .semibold, ink, right: true)
            }
        }
    }

    private func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ h: CGFloat, _ color: UIColor) {
        color.setFill()
        UIRectFill(CGRect(x: x, y: y, width: width, height: h))
    }

    private func line(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat,
                      _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor, right: Bool = false) {
        // Keep user-entered strings inside their own field, including pasted line breaks.
        let string = text.components(separatedBy: .newlines).joined(separator: " ") as NSString
        var font = UIFont.systemFont(ofSize: size, weight: weight)
        let natural = string.size(withAttributes: [.font: font]).width
        if natural > width {
            font = UIFont.systemFont(ofSize: max(8, (width - 2) * size / natural), weight: weight)
        }
        let style = NSMutableParagraphStyle()
        style.alignment = right ? .right : .left
        style.lineBreakMode = .byTruncatingTail
        let rect = CGRect(x: x, y: y + (size - font.pointSize) / 2, width: width, height: ceil(font.lineHeight) + 1)
        string.draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    private func volume(_ m3: Double) -> String {
        valueText(m3 / units.cubicMetresPerBulk) + " " + units.bulk
    }

    private var purchase: String {
        job.supply == .truck ? volume(cost.truckM3) : "\(cost.bags) bags"
    }

    private func header() {
        box(42, 28, 26, 4, ember)
        let company = job.contractor.trimmingCharacters(in: .whitespacesAndNewlines)
        line(company.isEmpty ? "PourMark" : company, 42, 39, 405, 14, .bold, ink)
        if let image = logo, image.size.width > 0, image.size.height > 0 {
            let scale = min(108 / image.size.width, 42 / image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: 570 - size.width, y: 24, width: size.width, height: size.height))
        }
        let kind = internalCopy ? "Internal costing" : (priced ? "Concrete estimate" : "Material takeoff")
        let version = revision.map { "   /   Revision \($0)" } ?? ""
        line(kind + version + "   /   " + date, 42, 61, 405, 10, .semibold, ember)
        line(job.cleanTitle, 42, 81, 528, 21, .bold, ink)
        let client = job.client.trimmingCharacters(in: .whitespacesAndNewlines)
        let identity = client.isEmpty ? "Concrete work" : "Prepared for " + client
        line(identity, 42, 111, 407, 11, .regular, muted)
        let count = rows.count == 1 ? "1 section" : "\(rows.count) sections"
        line(count, 454, 111, 116, 11, .semibold, ink, right: true)
        box(42, 138, 528, 76, ink)
        let soft = UIColor(white: 0.87, alpha: 1)
        let totalTitle = internalCopy ? "Selling price · USD" : "Estimated total · USD"
        line(priced ? totalTitle : "Material list", 58, 151, 232, 11, .medium, soft)
        line(priced ? dollars(cost.total) : "QUANTITIES ONLY", 58, 171, 232, priced ? 22 : 18, .bold, .white)
        box(306, 151, 0.6, 49, muted)
        line(job.supply == .truck ? "Ready-mix order" : "Bag order", 324, 151, 230, 11, .medium, soft)
        line(purchase, 324, 171, 230, 22, .bold, .white)
        line("Section and dimensions", 42, 231, 254, 10, .semibold, muted)
        line("Net (\(units.bulk))", 302, 231, 84, 10, .semibold, muted, right: true)
        line("Extra", 394, 231, 60, 10, .semibold, muted, right: true)
        line("Needed (\(units.bulk))", 462, 231, 108, 10, .semibold, muted, right: true)
        box(42, 254, 528, 1, ink)
    }

    private func section(_ row: Row, at y: CGFloat) {
        line(String(format: "%02d", row.number), 42, y + 6, 22, 10, .bold, ember)
        line(row.title, 66, y + 5, 230, 11, .semibold, ink)
        line(row.dimensions, 66, y + 21, 230, 10, .regular, muted)
        line(row.net, 302, y + 12, 84, 11, .regular, ink, right: true)
        line(row.extra, 394, y + 12, 60, 11, .regular, muted, right: true)
        line(row.needed, 462, y + 12, 108, 11, .semibold, ink, right: true)
        box(42, y + rowHeight - 2, 528, 0.55, rule)
    }

    private func totals(at y: CGFloat) {
        box(42, y, 528, 33, pale)
        line("Combined volume", 51, y + 9, 243, 11, .bold, ink)
        line(volume(cost.net), 297, y + 9, 89, 11, .semibold, ink, right: true)
        line(volume(cost.order), 451, y + 9, 110, 11, .bold, ink, right: true)
    }

    private var bagYield: String {
        valueText((job.yieldM3 ?? 0) / units.cubicMetresPerBagUnit) + " " + units.bag
    }

    private func scope(at y: CGFloat) {
        line("Scope", 42, y, 528, 13, .bold, ink)
        let bars = Int(job.bars ?? 0)
        let panels = Int(job.panels ?? 0)
        // A client copy lists only materials that are part of the job.
        let materials = [bars > 0 ? "Rebar pieces   \(bars)" : nil,
                         panels > 0 ? "Formwork panels   \(panels)" : nil].compactMap { $0 }
        if !materials.isEmpty {
            line(materials.joined(separator: "      /      "), 42, y + 23, 528, 11, .medium, ink)
        }
        let rules = materials.isEmpty ? y + 23 : y + 44
        let ruleText = job.supply == .truck
            ? "The order includes any extra volume required by the supplier’s minimum and batch size."
            : "The order uses a yield of \(bagYield) per bag, rounded up to whole bags after combining all sections."
        line(ruleText, 42, rules, 528, 10, .regular, muted)
        line("One mix and one order. Volumes are added as entered, with no deduction for overlaps.",
             42, rules + 16, 528, 10, .regular, muted)
        let note = priced ? "Tax is excluded. Confirm dimensions and material quantities before ordering."
                          : "This document lists quantities only. Confirm dimensions and material quantities before ordering."
        line(note, 42, rules + 32, 528, 10, .regular, muted)
    }

    private func costs(at y: CGFloat) {
        // This entire block is excluded from the client document, not obscured with a layer.
        line("Supply comparison · USD", 42, y, 199, 12, .bold, ink)
        line("Quantity × rate", 245, y + 1, 147, 10, .semibold, muted, right: true)
        line("Delivery", 396, y + 1, 76, 10, .semibold, muted, right: true)
        line("Supply cost", 479, y + 1, 91, 10, .semibold, muted, right: true)

        for (i, method) in [Supply.truck, Supply.bag].enumerated() {
            let top = y + 24 + CGFloat(i) * 25
            let truck = method == .truck
            let rate = truck ? (job.bulkPerM3 ?? 0) * units.cubicMetresPerBulk : (job.bagCost ?? 0)
            let quantity = truck ? volume(cost.truckM3) : "\(cost.bags) bags"
            let amount = truck ? cost.truckCost : cost.bagsCost
            let selected = job.supply == method
            let priceText = rate > 0 ? "$" + valueText(rate, to: 6) : "unpriced"
            if selected { box(42, top - 4, 528, 23, pale) }
            line(method.rawValue + (selected ? " · selected" : ""), 48, top, 151, 11, .semibold, selected ? ember : ink)
            line(quantity + " × " + priceText, 201, top, 191, 10, .regular, ink, right: true)
            line(truck ? dollars(cost.truckDelivery) : "—", 396, top, 76, 10, .regular, muted, right: true)
            line(rate > 0 ? dollars(amount) : "Unpriced", 479, top, 85, 10, .bold, ink, right: true)
        }
        let settings = "Truck minimum   " + volume(job.minimumM3 ?? 0)
            + "     /     Increment   " + volume(job.incrementM3 ?? 0)
            + "     /     Bag yield   " + bagYield
        line(settings, 42, y + 76, 528, 10, .regular, muted)
        box(42, y + 100, 528, 0.7, rule)
        let bars = valueText(job.bars ?? 0) + " × $" + valueText(job.barCost ?? 0, to: 6)
        let panels = valueText(job.panels ?? 0) + " × $" + valueText(job.panelCost ?? 0, to: 6)
        let shared = [("Rebar", bars, cost.rebar), ("Formwork", panels, cost.forms), ("Labor", "Flat", cost.labor)]
        let signoff = [
            ("Selected supply", job.supply == .truck ? cost.truckCost : cost.bagsCost),
            ("Base cost", cost.baseCost),
            ("Markup · " + valueText(job.markupPercent ?? 0) + "%", cost.markup)
        ]
        for i in shared.indices {
            let top = y + 113 + CGFloat(i) * 25
            line(shared[i].0, 42, top, 70, 10, .medium, ink)
            line(shared[i].1, 114, top, 112, 10, .regular, muted, right: true)
            line(dollars(shared[i].2), 229, top, 82, 10, .semibold, ink, right: true)
            line(signoff[i].0, 338, top, 132, 10, .medium, ink)
            line(priced ? dollars(signoff[i].1) : "Pending", 474, top, 96, 10, .semibold, ink, right: true)
        }
        box(324, y + 112, 0.6, 65, rule)
        box(42, y + 184, 528, 27, ink)
        let margin: String
        if priced && cost.total > 0 {
            margin = ProfitTarget.marginText(cost)
        } else {
            margin = priced ? "N/A" : "Pending"
        }
        line("Gross contribution", 50, y + 191, 132, 10, .semibold, .white)
        line(priced ? dollars(cost.markup) : "Pending", 184, y + 191, 126, 10, .bold, .white, right: true)
        line("Margin on sales", 338, y + 191, 132, 10, .semibold, .white)
        line(margin, 474, y + 191, 88, 10, .bold, .white, right: true)
        let supplier = QuoteFile.appliedSupplier(job).map { "Supplier   " + $0 }
        let terms = job.supply == .truck ? "Ready-mix terms   /   No unique supplier match" : "Bagged mix   /   No truck delivery"
        line(supplier ?? terms, 42, y + 217, 528, 10, .semibold, ink)
        let explanation = priced ? "Contribution is the selling price less direct costs. Taxes and unlisted expenses are excluded."
                                 : "Enter a positive price for the selected supply to calculate the selling price."
        line(explanation, 42, y + 233, 528, 10, .regular, muted)
    }
}

struct QuotePreview: View {
    let document: QuoteFile
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if document.internalCopy {
                    Label("Includes costs and markup. Share only with your team.", systemImage: "lock.fill")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(12)
                        .foregroundStyle(Color.ember)
                        .background(Color.paper)
                }
                PDFPageView(url: document.url)
            }
            .navigationTitle(document.internalCopy ? "Internal costing" : "Client estimate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: document.url)
                        .accessibilityLabel(document.internalCopy ? "Share internal costs" : "Share client estimate")
                }
            }
        }.onDisappear { try? FileManager.default.removeItem(at: document.url) }
    }
}

private struct PDFPageView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(url: url)
        view.autoScales = true
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}
