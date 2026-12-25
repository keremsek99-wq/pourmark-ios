import SwiftUI
import UIKit

struct SectionDraft: Identifiable {
    let id = UUID()
    let original: UUID?
    let line: PourLine
}

struct PourLineEditorView: View {
    let draft: SectionDraft
    let units: PourUnits
    let commit: (PourLine) -> Void
    @State private var line: PourLine
    @State private var discard = false
    @Environment(\.dismiss) private var dismiss

    init(draft: SectionDraft, units: PourUnits, commit: @escaping (PourLine) -> Void) {
        self.draft = draft
        self.units = units
        self.commit = commit
        _line = State(initialValue: draft.line)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    sketch
                }.listRowInsets(EdgeInsets()).listRowBackground(Color.planInk)
                Section {
                    TextField("Section name (optional)", text: Binding(
                        get: { line.name }, set: { line.name = String($0.prefix(40)) }
                    )).submitLabel(.done)
                    Picker("Shape", selection: Binding(
                        get: { line.shape }, set: { newShape in
                            guard newShape != line.shape else { return }
                            clearFocus()
                            line.shape = newShape
                            // A slab width must never carry over as a column diameter.
                            line.first = nil
                            line.second = nil
                            line.depth = nil
                        }
                    )) {
                        ForEach(PourShape.allCases) { shape in Text(shape.rawValue).tag(shape) }
                    }.pickerStyle(.menu)
                }
                dimensions
                Section {
                    NumberLine(label: "Allowance", unit: "%", value: $line.wastePercent)
                    if let net = try? line.netM3() {
                        LabeledContent("Net volume", value: volume(net)).monospacedDigit()
                    }
                } footer: {
                    Text("Applied only to this section. Do not include overlapping volumes twice.")
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.paper.ignoresSafeArea())
            .navigationTitle(draft.original == nil ? "Add section" : "Edit section")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if line == draft.line { dismiss() } else { discard = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        guard (try? line.orderM3()) != nil else { return }
                        commit(line)
                        dismiss()
                    }.disabled((try? line.orderM3()) == nil)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { clearFocus() }
                }
            }
            .interactiveDismissDisabled(line != draft.line)
            .confirmationDialog("Discard section changes?", isPresented: $discard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
        }
    }

    private var dimensions: some View {
        Section {
            Group {
                NumberLine(label: line.shape.first, unit: units.long, value: $line.first, scale: units.metresPerLong)
                NumberLine(label: line.shape.second, unit: line.shape == .slab ? units.long : units.short,
                           value: $line.second, scale: line.shape == .slab ? units.metresPerLong : units.metresPerShort)
                if line.shape != .column {
                    NumberLine(label: line.shape.third, unit: units.short, value: $line.depth, scale: units.metresPerShort)
                }
                if line.shape == .stairs {
                    CountLine(label: "Steps per flight", limit: 100, count: $line.steps)
                }
                CountLine(label: "Pieces", limit: 999, count: $line.count)
            }
        } header: {
            Text("Dimensions per piece")
        } footer: {
            Text(hint + (units == .us ? " Use 8.5 for 8 ft 6 in." : ""))
        }.id(line.shape)
    }

    private var hint: String {
        switch line.shape {
        case .stairs: return "Solid stairs from ground level. Add a landing as a separate slab."
        case .column: return "Solid round section. Enter the full diameter."
        case .curb: return "Straight rectangular curb without a gutter."
        case .slab: return "Uniform rectangular slab."
        case .footing: return "Straight strip of constant rectangular section."
        }
    }

    private func volume(_ value: Double) -> String {
        "\(valueText(value / units.cubicMetresPerBulk)) \(units.bulk)"
    }

    private var sketch: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text("With allowance").font(.subheadline).foregroundStyle(.orange)
                if let adjusted = try? line.orderM3() {
                    Text(volume(adjusted))
                        .font(.system(size: 29, weight: .bold, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    Text("\(line.count) × \(line.shape.rawValue)").font(.footnote)
                } else {
                    Text(problem).font(.subheadline)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            PourSketch(shape: line.shape).frame(width: 104, height: 77)
        }.foregroundStyle(.white).padding(16)
    }

    private var problem: String {
        do { _ = try line.orderM3(); return "" } catch { return error.localizedDescription }
    }
}

@MainActor func clearFocus() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

private struct CountLine: View {
    let label: String
    let limit: Int
    @Binding var count: Int
    @State private var typed: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(label)
                Spacer(minLength: 2)
                TextField("1", text: Binding(
                    get: { typed ?? String(count) },
                    set: { newValue in
                        typed = newValue
                        let parsed = Int(newValue) ?? 0
                        count = (1...limit).contains(parsed) ? parsed : 0
                    }
                )).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    .monospacedDigit().frame(width: 56).accessibilityLabel(label)
                Stepper(label, value: Binding(
                    get: { max(1, count) },
                    set: { count = $0; typed = nil }
                ), in: 1...limit).labelsHidden().fixedSize()
            }
            if count < 1 || count > limit {
                Text("Enter a whole number from 1 to \(limit).").font(.footnote).foregroundStyle(.red)
            }
        }
    }
}

struct NumberLine: View {
    let label: String
    let unit: String
    @Binding var value: Double?
    var scale: Double = 1
    @State private var editing: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(label).layoutPriority(1)
                Spacer(minLength: 0)
                TextField("—", text: Binding(
                    get: { editing ?? value.map { valueText($0 / scale, to: 6) } ?? "" },
                    set: { typed in
                        editing = typed
                        value = typed.count <= 24 ? parseAmount(typed).map { $0 * scale } : nil
                    }
                )).focused($focused).keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing).monospacedDigit()
                    .foregroundStyle(value == nil ? Color.red : Color.planInk)
                    .frame(minWidth: 60, maxWidth: 145)
                    .accessibilityLabel("\(label) in \(unit)")
                    .onChange(of: focused) { _, now in
                        // A zero in front of or behind new digits would change the price tenfold.
                        if now { if value == 0 { editing = "" } }
                        else if value != nil { editing = nil }
                    }
                    .onChange(of: scale) { _, _ in editing = nil; focused = false }
                Text(unit).font(.subheadline).foregroundStyle(.secondary).fixedSize()
            }
            if value == nil, let editing, !editing.isEmpty {
                Text("Use plain numbers such as 1200 or 1.25.").font(.caption).foregroundStyle(.red)
            }
        }
    }
}
