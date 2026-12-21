import SwiftUI

struct QuoteHistoryView: View {
    @Binding var job: Pour
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Int
    @State private var overwrite = false
    @State private var preview: QuoteFile?
    @State private var issue: String?

    init(job: Binding<Pour>) {
        _job = job
        _selected = State(initialValue: job.wrappedValue.revisions.last?.number ?? 1)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Saved revision", selection: $selected) {
                        ForEach(job.revisions.reversed()) { item in
                            Text("\(item.label) · \(dollars(item.total))").tag(item.number)
                        }
                    }
                }
                if let entry = job.revisions.first(where: { $0.number == selected }),
                   let change = try? QuoteComparison(working: job, number: selected) {
                    saved(entry, change)
                    comparison(change)
                    costChanges(change)
                    scope(change)
                    restore(entry, change)
                } else {
                    Text(QuoteHistoryError.unavailable.localizedDescription)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.paper.ignoresSafeArea())
            .navigationTitle("Quote history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $preview) { file in QuotePreview(document: file) }
            .alert("Quote history", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(issue ?? "") }
        }
    }

    private func saved(_ entry: QuoteRevision, _ change: QuoteComparison) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.displayDate)
                    .font(.subheadline).foregroundStyle(.secondary)
                Text(change.original.cleanTitle).font(.title3.bold())
                Text(client(change.original))
                if !change.original.contractor.isEmpty {
                    Text(change.original.contractor).font(.caption).foregroundStyle(.secondary)
                }
                Text(dollars(entry.total)).font(.title.bold().monospacedDigit())
            }.padding(.vertical, 4)
            if change.clientChanged {
                Label("Different client. The draft is for \(client(job)). Check the recipient before sharing.",
                      systemImage: "person.crop.circle.badge.exclamationmark")
                    .font(.subheadline).foregroundStyle(Color.ember)
            }
            Button {
                do {
                    preview = try QuoteFile.create(change.original, internalCopy: false,
                                                   revision: entry.number, issuedAt: entry.issuedAt, issuedZone: entry.issuedZone)
                } catch { issue = error.localizedDescription }
            } label: {
                Label("Preview \(entry.label) client PDF", systemImage: "doc.text")
            }
        } header: { Text("Saved copy") }
    }

    private func comparison(_ change: QuoteComparison) -> some View {
        Section {
            if let current = change.after {
                let previous = change.before
                financialRow("Client total", old: previous.total, new: current.total, delta: change.totalDelta)
                financialRow("Total cost", old: previous.baseCost, new: current.baseCost, delta: change.costDelta)
                financialRow("Gross contribution", old: previous.markup, new: current.markup, delta: change.contributionDelta)
                LabeledContent("Gross margin",
                               value: "\(ProfitTarget.marginText(previous)) → \(ProfitTarget.marginText(current))")
                    .monospacedDigit()
                if !change.changed {
                    Label("This revision matches the draft.", systemImage: "checkmark.circle")
                } else if change.totalDelta == 0 {
                    Text(change.scopeChanged ? "The scope changed at the same price." :
                            "The price is the same, but the estimate changed.")
                        .foregroundStyle(Color.ember)
                }
            } else {
                Text("The draft needs a job name, valid measurements and a positive supply price. The saved PDF is still available.")
            }
        } header: { Text("Saved → Draft · USD") }
        footer: { Text("Contribution is the client total less entered costs. Margin divides that amount by the client total.") }
    }

    private func financialRow(_ name: String, old: Double, new: Double, delta: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name).font(.subheadline.bold())
                Spacer()
                if let delta {
                    Text(delta == 0 ? "Same" : (delta > 0 ? "+" : "−") + dollars(abs(delta)))
                        .foregroundStyle(Color.planInk).font(.subheadline.bold())
                }
            }
            Text("\(dollars(old)) → \(dollars(new))").font(.subheadline).foregroundStyle(.secondary)
        }.monospacedDigit()
    }

    private func client(_ value: Pour) -> String {
        value.client.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "No client name" : value.client
    }

    @ViewBuilder private func costChanges(_ change: QuoteComparison) -> some View {
        if let current = change.after {
            let prior = change.before
            let items: [(String, Double, Double)] = [
                ("Concrete", prior.concrete, current.concrete),
                ("Delivery", prior.delivery, current.delivery),
                ("Rebar", prior.rebar, current.rebar),
                ("Forms", prior.forms, current.forms),
                ("Labor", prior.labor, current.labor)
            ].filter { $0.1 != $0.2 }
            if !items.isEmpty || change.original.markupPercent != job.markupPercent {
                Section {
                    ForEach(items.indices, id: \.self) { index in
                        let key = items[index].0
                        let old = items[index].1
                        let new = items[index].2
                        financialRow(key, old: old, new: new, delta: ((new - old) * 100).rounded() / 100)
                    }
                    if let old = change.original.markupPercent, let new = job.markupPercent, old != new {
                        LabeledContent("Markup", value: "\(valueText(old))% → \(valueText(new))%")
                    }
                } header: { Text("Changed amounts · USD") }
            }
        }
    }

    private func scope(_ change: QuoteComparison) -> some View {
        let old = change.original
        let before = old.lines
        let after = job.lines
        return Section {
            if old.title != job.cleanTitle {
                LabeledContent("Draft job", value: job.cleanTitle.isEmpty ? "Untitled" : job.cleanTitle)
            }
            if old.contractor != job.contractor || old.logo != job.logo {
                Text("Business name or logo changed.")
            }
            if old.units != job.units {
                Text("Display units changed. Both scopes below use \(job.units.rawValue) units.")
            }
            if old.supply != job.supply {
                Text("\(old.supply.rawValue) → \(job.supply.rawValue)")
            }
            if let current = change.after {
                let scale = job.units.cubicMetresPerBulk
                let oldVolume = valueText(change.before.order / scale)
                let newVolume = valueText(current.order / scale)
                LabeledContent("With allowance", value: "\(oldVolume) → \(newVolume) \(job.units.bulk)")
            }
            if change.scopeChanged {
                ForEach(0..<max(before.count, after.count), id: \.self) { index in
                    let prior = before.indices.contains(index) ? before[index] : nil
                    let current = after.indices.contains(index) ? after[index] : nil
                    if prior != current {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Section \(index + 1)").font(.headline)
                            Text("Saved · \(description(prior))").foregroundStyle(.secondary)
                            Text("Draft · \(description(current))")
                        }.font(.footnote).padding(.vertical, 4)
                    }
                }
            } else {
                Text("All \(before.count) sections match.").font(.subheadline)
            }
        } header: { Text("Scope and details") }
    }

    private func description(_ line: PourLine?) -> String {
        guard let line else { return "No section" }
        let extra = line.wastePercent.map { valueText($0) + "%" } ?? "unset"
        return "\(line.displayName) · \(line.count) × \(line.shape.rawValue) · \(line.dimensions(job.units)) · extra \(extra)"
    }

    private func restore(_ entry: QuoteRevision, _ change: QuoteComparison) -> some View {
        Section {
            Button("Restore \(entry.label) to draft", systemImage: "arrow.uturn.backward") { overwrite = true }
                .disabled(!change.changed)
                .confirmationDialog("Replace the draft with \(entry.label)?", isPresented: $overwrite,
                                    titleVisibility: .visible) {
                    Button("Replace draft", role: .destructive) {
                        do {
                            try job.restoreRevision(entry.number)
                            dismiss()
                        } catch { issue = error.localizedDescription }
                    }
                    Button("Keep editing", role: .cancel) {}
                } message: {
                    Text("Unsaved changes will be lost. The client will be \(client(change.original)). All revisions and saved supplier bids stay with this job.")
                }
        } footer: {
            Text("Restoring changes the working estimate only. Tap Save in the editor to keep it.")
        }
    }
}
