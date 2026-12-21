import SwiftUI

struct ProfitTargetSheet: View {
    @Binding var job: Pour
    @Environment(\.dismiss) private var dismiss
    @State private var input = "20"
    @State private var issue: String?

    var body: some View {
        let preview = Result { try ProfitTarget(job: job, percent: ProfitTarget.parse(input)) }
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Target margin")
                        Spacer()
                        TextField("20", text: $input)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing).monospacedDigit()
                            .frame(maxWidth: 110).accessibilityLabel("Target margin in percent")
                        Text("%").foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        ForEach([15, 20, 25, 30], id: \.self) { preset in
                            Button {
                                clearFocus()
                                input = String(preset)
                            } label: {
                                Text("\(preset)%").font(.subheadline.bold())
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(input == String(preset) ? Color.white : Color.planInk)
                                    .background(input == String(preset) ? Color.planInk : Color.paper,
                                                in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain)
                        }
                    }
                } footer: {
                    Text("For a 20% margin, $80 of costs requires a $100 sale. The markup is 25%.")
                }
                switch preview {
                case .success(let plan):
                    comparison(plan)
                case .failure(let error):
                    Text(error.localizedDescription).font(.subheadline).foregroundStyle(.red)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.paper.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Target margin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { clearFocus() }
                }
            }
            .alert("Review pricing", isPresented: Binding(
                get: { issue != nil }, set: { if !$0 { issue = nil } }
            )) { Button("OK", role: .cancel) {} } message: { Text(issue ?? "") }
        }
    }

    @ViewBuilder private func comparison(_ plan: ProfitTarget) -> some View {
        Section("Before tax · USD") {
            LabeledContent("Job cost", value: dollars(plan.current.baseCost))
            LabeledContent("Current price", value: dollars(plan.current.total))
            LabeledContent("Minimum price", value: dollars(plan.proposed.total)).bold()
            LabeledContent("Price change", value: (plan.deltaCents > 0 ? "+" : "") +
                dollars(Double(plan.deltaCents) / 100))
        }.monospacedDigit()
        Section {
            LabeledContent("Gross contribution", value: dollars(plan.proposed.markup))
            LabeledContent("Margin on sales", value: ProfitTarget.marginText(plan.proposed))
            LabeledContent("Markup on cost", value: valueText(plan.markupPercent, to: 6) + "%")
            let applied = job.markupPercent == plan.markupPercent
            Button {
                do {
                    var edited = job
                    try plan.apply(to: &edited)
                    job = edited
                    dismiss()
                } catch { issue = error.localizedDescription }
            } label: {
                Text(applied ? "Already applied" : "Apply price \(dollars(plan.proposed.total))")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.borderedProminent).disabled(applied)
        } header: {
            Text("Proposed pricing")
        } footer: {
            Text("The price rounds up to the next cent when needed. Applying changes the markup for this estimate. Check the margin again if costs change.")
        }
    }
}
