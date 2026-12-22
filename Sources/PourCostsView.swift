import SwiftUI

/// Compares only procurement. The chosen method is always an explicit user selection.
struct PourCostsView: View {
    @Binding var job: Pour
    let estimate: Estimate?
    @EnvironmentObject private var access: ProAccess
    @State private var comparingBids = false
    @State private var settingMargin = false

    var body: some View {
        Group {
            methods
            if let estimate {
                Section {
                    Button {
                        clearFocus()
                        comparingBids = true
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "truck.box").font(.title3).foregroundStyle(Color.ember)
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Compare supplier bids")
                                    .font(.subheadline.bold()).foregroundStyle(Color.planInk)
                                Text(bidHint(estimate))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Text(access.rights.unlocked ? "Open" : "Pro")
                                .bold().font(.caption).foregroundStyle(.white)
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(Color.planInk, in: Capsule())
                        }.multilineTextAlignment(.leading).frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .sheet(isPresented: $comparingBids) {
                        ProGate(pitch: ProCatalog.bids) { SupplierBidBoard(job: $job) }
                    }
                }
            }
            rates
            extras
            margin
            if let e = estimate, (job.rate ?? 0) > 0 { breakdown(e) }
        }
    }

    private func bidHint(_ estimate: Estimate) -> String {
        if !job.bids.isEmpty {
            let count = job.bids.count
            let label = count == 1 ? "1 saved bid" : "\(count) saved bids"
            if job.isExample || access.rights.unlocked,
               let difference = BidRanking(job: job).quotes.first?.savings, difference > 0 {
                return "\(label) · The lowest delivered cost saves \(dollars(difference)) on supply."
            }
            return "\(label) · Review delivery fees and minimum orders for this job."
        }
        let scale = job.units.cubicMetresPerBulk
        if job.supply == .bag {
            return "Compare \(estimate.bags) bags against delivered ready-mix for this job."
        }
        if estimate.truckM3 > estimate.order + 0.000001 {
            return "Your terms add \(valueText((estimate.truckM3 - estimate.order) / scale)) \(job.units.bulk) to the order. Compare delivered prices."
        }
        return "Compare up to 10 delivered prices for \(valueText(estimate.order / scale)) \(job.units.bulk)."
    }

    private var methods: some View {
        Section {
            ForEach(Supply.allCases) { source in
                Button { job.supply = source } label: {
                    method(source)
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(job.supply == source ? .isSelected : [])
            }
        } header: {
            Text("Choose supply")
        } footer: {
            Text(comparison)
        }
    }

    private func method(_ source: Supply) -> some View {
        let chosen = job.supply == source
        return HStack(spacing: 10) {
            Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(chosen ? Color.ember : Color.secondary)
                .font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                Text(source.rawValue).font(.headline).foregroundStyle(Color.planInk)
                if let e = estimate {
                    if source == .truck {
                        Text("\(valueText(e.truckM3 / job.units.cubicMetresPerBulk)) \(job.units.bulk) billed")
                        if e.truckDelivery > 0 {
                            Text("Includes \(dollars(e.truckDelivery)) delivery")
                        }
                    } else {
                        Text("\(e.bags) whole bags")
                    }
                }
            }.font(.footnote).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            let rate = source == .truck ? job.bulkPerM3 : job.bagCost
            if let e = estimate, (rate ?? 0) > 0 {
                Text(dollars(source == .truck ? e.truckCost : e.bagsCost))
                    .font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.55)
            } else {
                Text((rate ?? 0) > 0 ? "—" : "No rate").font(.subheadline).foregroundStyle(.secondary)
            }
        }.frame(minHeight: 51).contentShape(Rectangle())
    }

    private var comparison: String {
        guard let e = estimate, (job.bulkPerM3 ?? 0) > 0, (job.bagCost ?? 0) > 0 else {
            return "Enter both prices to compare supply costs. A zero price for the chosen method produces quantities only."
        }
        let cents = (abs(e.truckCost - e.bagsCost) * 100).rounded()
        if cents == 0 { return "Both methods have the same supply cost. Labor is shared." }
        let less = e.truckCost < e.bagsCost ? "Ready-mix costs" : "Bags cost"
        return "\(less) \(dollars(cents / 100)) less before markup. Both use the same labor cost."
    }

    @ViewBuilder private var rates: some View {
        Section {
            NumberLine(label: "Rate per \(job.units.bulk)", unit: "$", value: $job.bulkPerM3,
                       scale: 1 / job.units.cubicMetresPerBulk)
            NumberLine(label: "Minimum", unit: job.units.bulk, value: $job.minimumM3,
                       scale: job.units.cubicMetresPerBulk)
            NumberLine(label: "Round up by", unit: job.units.bulk, value: $job.incrementM3,
                       scale: job.units.cubicMetresPerBulk)
            NumberLine(label: "Delivery", unit: "$", value: $job.deliveryCost)
        } header: {
            Text("Ready-mix · USD")
        } footer: {
            Text("The minimum applies before rounding. Use zero to disable either rule. Delivery is charged once, only for ready-mix.")
        }
        Section {
            NumberLine(label: "Price per bag", unit: "$", value: $job.bagCost)
            NumberLine(label: "Yield per bag", unit: job.units.bag, value: $job.yieldM3,
                       scale: job.units.cubicMetresPerBagUnit)
        } header: {
            Text("Bags · USD")
        } footer: {
            Text("Use the yield printed on the bag. Combine all sections before rounding to whole bags.")
        }
    }

    @ViewBuilder private var extras: some View {
        Section {
            NumberLine(label: "Rebar", unit: "bars", value: $job.bars)
            NumberLine(label: "Price per bar", unit: "$", value: $job.barCost)
            NumberLine(label: "Formwork", unit: "panels", value: $job.panels)
            NumberLine(label: "Price per panel", unit: "$", value: $job.panelCost)
        } header: {
            Text("Other materials")
        } footer: {
            Text("Enter whole counts for the entire job from your plans.")
        }
        Section {
            NumberLine(label: "Labor total", unit: "$", value: $job.laborCost)
            NumberLine(label: "Markup", unit: "%", value: $job.markupPercent)
        } header: {
            Text("Labor and markup")
        } footer: {
            Text("Markup applies to materials, selected delivery and labor. Tax is excluded.")
        }
    }

    private var margin: some View {
        Section {
            if let e = estimate, (job.rate ?? 0) > 0, e.baseCost > 0 {
                LabeledContent("Gross contribution", value: dollars(e.markup)).monospacedDigit()
                LabeledContent("Margin on sales", value: ProfitTarget.marginText(e))
                    .bold().monospacedDigit()
                Button {
                    clearFocus()
                    settingMargin = true
                } label: {
                    Label("Price by target margin", systemImage: "scope")
                        .font(.subheadline.bold()).frame(minHeight: 40)
                }
                .sheet(isPresented: $settingMargin) { ProfitTargetSheet(job: $job) }
            } else {
                Text("Enter a supply price and a positive cost to calculate margin.")
                    .foregroundStyle(.secondary).font(.subheadline)
            }
        } header: {
            Text("Gross margin")
        } footer: {
            Text("Markup uses job cost. Margin uses the client price. Both use only the costs entered here.")
        }
    }

    private func breakdown(_ e: Estimate) -> some View {
        Section("Internal costs · USD") {
            LabeledContent("Concrete", value: dollars(e.concrete))
            if job.supply == .truck { LabeledContent("Delivery", value: dollars(e.delivery)) }
            LabeledContent("Rebar", value: dollars(e.rebar))
            LabeledContent("Forms", value: dollars(e.forms))
            LabeledContent("Labor", value: dollars(e.labor))
            LabeledContent("Cost", value: dollars(e.baseCost)).bold()
            LabeledContent("Markup", value: dollars(e.markup))
            LabeledContent("Client total", value: dollars(e.total)).bold()
        }.monospacedDigit()
    }
}
