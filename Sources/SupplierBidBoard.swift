import SwiftUI

struct SupplierBidBoard: View {
    @Binding var job: Pour
    @Environment(\.dismiss) private var dismiss
    @State private var editing: SupplierBid?
    @State private var pending: BidQuote?
    @State private var removing: SupplierBid?
    @State private var problem: String?

    private var unit: Double { job.units.cubicMetresPerBulk }
    private func volume(_ value: Double) -> String {
        "\(valueText(value / unit)) \(job.units.bulk)"
    }

    var body: some View {
        let rank = BidRanking(job: job)
        NavigationStack {
            List {
                if let current = try? job.estimate() {
                    currentSummary(current)
                        .listRowBackground(Color.planInk)
                }
                Section {
                    Button("Add supplier", systemImage: "plus.circle.fill") {
                        editing = SupplierBid(rate: nil)
                    }
                    if (job.bulkPerM3 ?? 0) > 0 {
                        Button("Copy ready-mix terms to a bid", systemImage: "doc.on.doc") {
                            editing = .current(job)
                        }
                    }
                } footer: {
                    Text("Compare one delivery of the same mix. Each bid uses this job’s labor and markup. Save the estimate to keep your bids.")
                }.disabled(job.bids.count >= SupplierBid.limit)
                if !rank.quotes.isEmpty {
                    Section {
                        ForEach(rank.quotes) { quote in
                            bidRow(quote, lowest: rank.quotes.first?.estimate.truckCost == quote.estimate.truckCost)
                        }
                    } header: {
                        Text("Delivered cost · USD · \(job.bids.count) of \(SupplierBid.limit)")
                    } footer: {
                        Text("Changing or deleting a saved bid leaves the estimate unchanged until you apply new terms.")
                    }
                }
                if !rank.issues.isEmpty {
                    Section("Excluded from comparison") {
                        ForEach(job.bids) { bid in
                            if let issue = rank.issues[bid.id] {
                                VStack(alignment: .leading) {
                                    bidHeader(bid)
                                    Text(issue).font(.footnote).foregroundStyle(.red)
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.paper.ignoresSafeArea())
            .navigationTitle("Supplier bids")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $editing) { bid in
                BidEditor(job: job, original: bid) { try job.saveBid($0) }
            }
            .alert("Apply ready-mix terms?", isPresented: Binding(
                get: { pending != nil }, set: { if !$0 { pending = nil } }
            ), presenting: pending) { quote in
                Button("Apply to estimate") {
                    do {
                        try quote.apply(to: &job)
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            } message: { quote in
                Text("\(quote.bid.name) will replace your ready-mix terms and select ready-mix. The client total will be \(dollars(quote.estimate.total)). This does not place an order.")
            }
            .confirmationDialog("Delete this saved bid?", isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), titleVisibility: .visible, presenting: removing) { bid in
                Button("Delete \(bid.name)", role: .destructive) { job.removeBid(bid.id) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Check supplier", isPresented: Binding(
                get: { problem != nil }, set: { if !$0 { problem = nil } }
            )) { Button("OK", role: .cancel) {} } message: { Text(problem ?? "") }
        }
    }

    private func currentSummary(_ estimate: Estimate) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Current · \(job.supply.rawValue)").font(.subheadline.bold()).foregroundStyle(.orange)
            Text("\(volume(estimate.order)) needed").font(.title3.bold())
            if (job.rate ?? 0) > 0 {
                LabeledContent("Supply", value: dollars(job.supply == .truck ? estimate.truckCost : estimate.bagsCost))
                LabeledContent("Client total", value: dollars(estimate.total))
            } else { Text("Quantities only") }
        }.foregroundStyle(.white).monospacedDigit().padding(.vertical, 6)
    }

    private func bidHeader(_ bid: SupplierBid) -> some View {
        HStack {
            Text(bid.name).font(.headline).foregroundStyle(Color.planInk)
            Spacer()
            Menu {
                Button("Edit", systemImage: "pencil") { editing = bid }
                Button("Delete", systemImage: "trash", role: .destructive) { removing = bid }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44)
            }.buttonStyle(.borderless).accessibilityLabel("Options for \(bid.name)")
        }
    }

    private func bidRow(_ quote: BidQuote, lowest: Bool) -> some View {
        let bid = quote.bid
        let e = quote.estimate
        return VStack(alignment: .leading, spacing: 7) {
            bidHeader(bid)
            HStack {
                Text(dollars(e.truckCost)).font(.title2.bold()).foregroundStyle(Color.planInk)
                if lowest {
                    Text("Lowest bid").font(.caption.bold()).foregroundStyle(Color.ember)
                }
            }
            Text("\(volume(e.truckM3)) × $\(valueText((bid.rate ?? 0) * unit, to: 6)) + \(dollars(e.delivery)) delivery")
                .font(.subheadline)
            Text("Minimum \(volume(bid.minimum ?? 0)) · Step \(volume(bid.increment ?? 0))")
                .font(.footnote).foregroundStyle(.secondary)
            Divider()
            LabeledContent("Client total", value: dollars(e.total)).font(.subheadline.bold())
            if let change = quote.savings {
                Text(change == 0 ? "Same supply cost" :
                     "\(dollars(abs(change))) \(change > 0 ? "less" : "more") than current supply")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if bid.matches(job) {
                Label("Matches current terms", systemImage: "checkmark.circle.fill").font(.subheadline.bold())
            } else {
                Button("Use these terms") { pending = quote }
                    .buttonStyle(.bordered).accessibilityHint("Review before applying \(bid.name)")
            }
        }.monospacedDigit().padding(.bottom, 7)
    }
}

private struct BidEditor: View {
    let job: Pour
    private let original: SupplierBid
    let save: (SupplierBid) throws -> Void
    @State private var draft: SupplierBid
    @State private var problem: String?
    @State private var confirmingDiscard = false
    @Environment(\.dismiss) private var dismiss

    init(job: Pour, original: SupplierBid, save: @escaping (SupplierBid) throws -> Void) {
        self.job = job
        self.original = original
        _draft = State(initialValue: original)
        self.save = save
    }

    var body: some View {
        let unit = job.units.cubicMetresPerBulk
        NavigationStack {
            Form {
                Section("Supplier · USD") {
                    TextField("Supplier name", text: $draft.name)
                        .onChange(of: draft.name) { _, label in
                            if label.count > 40 { draft.name = String(label.prefix(40)) }
                        }
                    NumberLine(label: "Rate per \(job.units.bulk)", unit: "$", value: $draft.rate, scale: 1 / unit)
                    NumberLine(label: "Minimum", unit: job.units.bulk, value: $draft.minimum, scale: unit)
                    NumberLine(label: "Round up by", unit: job.units.bulk, value: $draft.increment, scale: unit)
                    NumberLine(label: "Delivery", unit: "$", value: $draft.delivery)
                }
                if let preview = try? draft.quote(for: job) {
                    let e = preview.estimate
                    Section("If applied") {
                        LabeledContent("Billed", value: "\(valueText(e.truckM3 / unit)) \(job.units.bulk)")
                        LabeledContent("Delivered cost", value: dollars(e.truckCost))
                        LabeledContent("Client total", value: dollars(e.total))
                    }.monospacedDigit()
                }
                Section {
                    Button("Save bid") {
                        do { try save(draft); dismiss() }
                        catch { problem = error.localizedDescription }
                    }
                } footer: { Text("Use 0 for no minimum or step. Saving only updates the comparison.") }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Ready-mix bid")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if draft == original { dismiss() }
                        else { confirmingDiscard = true }
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { clearFocus() }
                }
            }
            .interactiveDismissDisabled(draft != original)
            .confirmationDialog("Discard changes to this bid?", isPresented: $confirmingDiscard,
                                titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
            .alert("Check bid", isPresented: Binding(
                get: { problem != nil }, set: { if !$0 { problem = nil } }
            )) { Button("OK", role: .cancel) {} } message: { Text(problem ?? "") }
        }
    }
}
