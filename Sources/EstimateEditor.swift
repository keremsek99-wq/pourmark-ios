import SwiftUI
import PhotosUI
import UIKit

enum EstimateStage: String, CaseIterable, Identifiable {
    case measure = "Sections"
    case costs = "Costs"
    case quote = "Quote"
    var id: String { rawValue }
}

struct EstimateEditor: View {
    @State private var lastSaved: Pour
    let save: (Pour) throws -> Void
    private let reusedRates: Bool
    @State private var job: Pour
    @State private var stage: EstimateStage
    @State private var issue: String?
    @State private var closing = false
    @State private var editing: SectionDraft?
    @State private var removing: PourLine?
    @State private var logoPicker: PhotosPickerItem?
    @State private var preview: QuoteFile?
    @State private var showHistory = false
    @Environment(\.dismiss) private var dismiss

    init(initial: Pour, start: EstimateStage = .measure, reusedRates: Bool = false,
         save: @escaping (Pour) throws -> Void) {
        _lastSaved = State(initialValue: initial)
        _stage = State(initialValue: start)
        self.save = save
        self.reusedRates = reusedRates
        _job = State(initialValue: initial)
    }

    private var estimate: Estimate? { try? job.estimate() }
    private var priced: Bool { (job.rate ?? 0) > 0 }
    private var missing: PourLine? { job.lines.first { (try? $0.orderM3()) == nil } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Estimate stage", selection: $stage) {
                    ForEach(EstimateStage.allCases) { item in Text(item.rawValue).tag(item) }
                }.pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 9)
                Form {
                    Section { summary }.listRowInsets(EdgeInsets()).listRowBackground(Color.planInk)
                    if reusedRates && lastSaved.cleanTitle.isEmpty && stage != .costs {
                        Section {
                            Button {
                                clearFocus()
                                stage = .costs
                            } label: {
                                Label("Check copied rates, delivery and markup", systemImage: "checklist")
                                    .font(.subheadline.bold())
                            }
                        }
                    }
                    switch stage {
                    case .measure: measure
                    case .costs:
                        if lastSaved.cleanTitle.isEmpty {
                            Section {
                                TextField("Job name (required to save)", text: limited($job.title))
                                    .submitLabel(.done)
                            }
                        }
                        PourCostsView(job: $job, estimate: estimate)
                    case .quote: details
                    }
                }
                .id(stage)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) { controls }
            }
            .background(Color.paper.ignoresSafeArea())
            .navigationTitle(job.cleanTitle.isEmpty ? "New estimate" : job.cleanTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        if job == lastSaved { dismiss() } else { closing = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveEstimate() }.disabled(logoPicker != nil)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { clearFocus() }
                }
            }
            .confirmationDialog("Discard unsaved changes?", isPresented: $closing, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
            .confirmationDialog("Remove this section?", isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), titleVisibility: .visible, presenting: removing) { line in
                Button("Remove \(line.displayName)", role: .destructive) {
                    guard job.lines.count > 1 else { return }
                    job.lines = job.lines.filter { $0.id != line.id }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Estimate", isPresented: Binding(
                get: { issue != nil }, set: { if !$0 { issue = nil } }
            )) { Button("OK", role: .cancel) {} } message: { Text(issue ?? "") }
            .sheet(item: $preview) { document in QuotePreview(document: document) }
            .sheet(isPresented: $showHistory) { QuoteHistoryView(job: $job) }
            .sheet(item: $editing) { draft in
                PourLineEditorView(draft: draft, units: job.units) { commit($0, replacing: draft.original) }
            }
            .task(id: logoPicker) { await receiveLogo() }
        }
    }

    private func volume(_ cubicMetres: Double) -> String {
        "\(valueText(cubicMetres / job.units.cubicMetresPerBulk)) \(job.units.bulk)"
    }

    private func purchase(_ e: Estimate) -> String {
        job.supply == .truck ? "\(volume(e.truckM3)) ready-mix" : "\(e.bags) whole bags"
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("With allowance").font(.subheadline.bold()).foregroundStyle(.orange)
                    if let e = estimate {
                        Text(volume(e.order)).font(.system(size: 33, weight: .bold, design: .rounded))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.45)
                        Text("\(volume(e.net)) net").font(.footnote.monospacedDigit())
                    } else if let missing {
                        Text("Set dimensions for \(missing.displayName).").font(.headline)
                    } else {
                        Text(problem).font(.subheadline)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                PourSketch(shape: job.shape).frame(width: 94, height: 76)
            }
            if let e = estimate {
                Divider().overlay(.white.opacity(0.4))
                Label(purchase(e), systemImage: job.supply == .truck ? "truck.box" : "shippingbox")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                if job.isExample {
                    Text("Started from an example · Check measurements and rates before sharing.")
                        .font(.footnote).foregroundStyle(.white.opacity(0.85))
                }
            }
        }.foregroundStyle(.white).padding(17)
    }

    private var problem: String {
        do { _ = try job.estimate(); return "" } catch { return error.localizedDescription }
    }

    @ViewBuilder private var measure: some View {
        Section {
            TextField("Job name", text: limited($job.title)).submitLabel(.done)
            Picker("Dimensions", selection: $job.units) {
                ForEach(PourUnits.allCases) { item in Text(item.rawValue).tag(item) }
            }.pickerStyle(.segmented)
        }
        Section {
            ForEach(job.lines) { line in sectionRow(line) }
            if missing == nil {
                Button {
                    editing = SectionDraft(original: nil, line: PourLine())
                } label: {
                    Label("Add section", systemImage: "plus.circle.fill")
                }.disabled(job.lines.count >= 50)
            }
        } header: {
            Text("Sections · \(job.lines.count) / 50")
        } footer: {
            Text("Combine sections of the same mix in one order. Tap a section to change dimensions or allowance. Overlaps are not deducted.")
        }
    }

    private func sectionRow(_ line: PourLine) -> some View {
        HStack(spacing: 8) {
            Button { edit(line) } label: {
                HStack(spacing: 11) {
                    PourSketch(shape: line.shape).frame(width: 43, height: 44)
                        .background(Color.planInk, in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(line.displayName).font(.headline).foregroundStyle(Color.planInk)
                        if let order = try? line.orderM3() {
                            Text("\(line.count) × \(line.shape.rawValue) · \(line.dimensions(job.units))")
                                .font(.footnote).foregroundStyle(.secondary)
                            Text("\(volume(order)) · \(valueText(line.wastePercent ?? 0))% extra")
                                .font(.footnote.bold()).monospacedDigit().foregroundStyle(Color.ember)
                        } else {
                            Text("Enter dimensions").font(.subheadline).foregroundStyle(Color.ember)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Menu {
                Button("Edit", systemImage: "pencil") { edit(line) }
                Button("Duplicate", systemImage: "plus.square.on.square") {
                    var copy = line
                    copy.id = UUID()
                    copy.name = String(line.displayName.prefix(35)) + " copy"
                    editing = SectionDraft(original: nil, line: copy)
                }.disabled(job.lines.count >= 50 || missing != nil)
                Button("Remove", systemImage: "trash", role: .destructive) {
                    removing = line
                }.disabled(job.lines.count <= 1)
            } label: {
                Image(systemName: "ellipsis").frame(width: 36, height: 44).contentShape(Rectangle())
            }.buttonStyle(.borderless).accessibilityLabel("Options for \(line.displayName)")
        }.padding(.vertical, 4)
    }

    private func edit(_ line: PourLine) {
        editing = SectionDraft(original: line.id, line: line)
    }

    private func commit(_ line: PourLine, replacing original: UUID?) {
        var lines = job.lines
        if let original {
            guard let index = lines.firstIndex(where: { $0.id == original }) else { return }
            lines[index] = line
        } else {
            guard lines.count < 50 else { return }
            lines.append(line)
        }
        job.lines = lines
    }

    @ViewBuilder private var details: some View {
        Section("Client copy") {
            TextField("Job name (required)", text: limited($job.title)).submitLabel(.done)
            TextField("Prepared for", text: limited($job.client)).submitLabel(.done)
            TextField("Your business", text: limited($job.contractor)).submitLabel(.done)
            HStack {
                if let data = job.logo, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit().frame(width: 55, height: 36)
                }
                PhotosPicker(selection: $logoPicker, matching: .images) {
                    Text(job.logo == nil ? "Add company logo" : "Replace logo")
                }.buttonStyle(.borderless).disabled(logoPicker != nil)
                Spacer()
                if logoPicker != nil {
                    ProgressView().accessibilityLabel("Loading logo")
                    Button("Cancel") { logoPicker = nil }.buttonStyle(.borderless)
                } else if job.logo != nil {
                    Button("Remove", role: .destructive) { logoPicker = nil; job.logo = nil }
                        .buttonStyle(.borderless)
                }
            }
        }
        Section("Order summary") {
            LabeledContent("Sections", value: String(job.lines.count))
            if let e = estimate {
                LabeledContent("Net volume", value: volume(e.net))
                LabeledContent("With allowance", value: volume(e.order))
                LabeledContent("Purchase", value: purchase(e))
                if priced {
                    LabeledContent("Client total", value: dollars(e.total)).bold()
                } else {
                    Text("Quantities only. Set a supply rate in Costs to include a quote.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                Button(missing == nil ? "Review costs" : "Review sections") {
                    stage = missing == nil ? .costs : .measure
                }
            }
        }.monospacedDigit()
        historySection
        Section {
            Button {
                makeFile(internalCopy: true)
            } label: {
                Label("Preview internal PDF", systemImage: "lock.doc")
            }.disabled(logoPicker != nil)
        } header: {
            Text("For your team")
        } footer: {
            Text("The internal PDF is for your team. The client PDF hides unit prices, costs and markup. Use Save to keep a copy of this job on your device.")
        }
    }

    private var historySection: some View {
        let latest = job.revisions.last
        let identical = job.matchingLatestRevision != nil
        let full = job.revisions.count >= QuoteHistory.limit
        return Section {
            if let latest {
                Button {
                    clearFocus()
                    showHistory = true
                } label: {
                    HStack {
                        Label("Compare revisions", systemImage: "clock.arrow.circlepath")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                }.disabled(logoPicker != nil)
                LabeledContent("\(latest.label) · saved", value: dollars(latest.total))
                if identical {
                    Label("Draft matches \(latest.label)", systemImage: "checkmark.circle.fill")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if latest.inputs.client != job.client {
                    Label("Different client. Old PDFs keep their original recipient.", systemImage: "person.crop.circle.badge.exclamationmark")
                        .font(.footnote).foregroundStyle(Color.ember)
                } else if let e = estimate, priced {
                    let delta = ((e.total - latest.total) * 100).rounded() / 100
                    Text(delta == 0 ? "New details, same quote total." :
                            "Draft is \(dollars(abs(delta))) \(delta > 0 ? "higher" : "lower") than \(latest.label).")
                        .font(.footnote)
                }
            }
            if !full && !identical {
                Button {
                    clearFocus()
                    do {
                        let saved = try job.savingRevision(persist: save)
                        job = saved
                        lastSaved = saved
                    } catch { issue = error.localizedDescription }
                } label: {
                    Label("Save revision " + String(format: "R%02d", job.revisions.count + 1),
                          systemImage: "doc.badge.plus")
                }.disabled(logoPicker != nil)
            }
        } header: {
            Text("Quote history · \(job.revisions.count) / \(QuoteHistory.limit)")
        } footer: {
            Text(full ? QuoteHistoryError.full.localizedDescription :
                    "Saving a revision stores this job and a dated quote on your device. Later edits leave the saved quote intact.")
        }
    }

    private var action: String {
        switch stage {
        case .measure: return missing == nil ? "Compare costs" : "Set dimensions"
        case .costs: return "Quote details"
        case .quote: return "Client PDF"
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if let e = estimate {
                VStack(alignment: .leading, spacing: 3) {
                    Text(priced ? "Quote · USD" : "Supply rate missing").font(.caption).foregroundStyle(.secondary)
                    Text(priced ? dollars(e.total) : "Quantities only")
                        .font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.55)
                }
            }
            Spacer(minLength: 0)
            Button {
                clearFocus()
                switch stage {
                case .measure:
                    if let line = missing { edit(line) } else { stage = .costs }
                case .costs:
                    if let line = missing { stage = .measure; edit(line) }
                    else if estimate == nil { issue = problem }
                    else { stage = .quote }
                case .quote:
                    makeFile(internalCopy: false)
                }
            } label: {
                Label(action, systemImage: stage == .quote ? "doc.text" : "arrow.right")
                    .font(.subheadline.bold()).padding(.vertical, 6)
            }.buttonStyle(.borderedProminent).disabled(stage == .quote && logoPicker != nil)
        }.padding(.horizontal).padding(.vertical, 12).background(.regularMaterial)
    }

    private func validate() throws {
        clearFocus()
        if estimate == nil {
            stage = missing == nil ? .costs : .measure
            _ = try job.estimate()
        }
        if job.cleanTitle.isEmpty { stage = .quote }
        _ = try job.checked()
    }

    private func saveEstimate() {
        guard logoPicker == nil else { return }
        do {
            try validate()
            try save(job)
            dismiss()
        } catch { issue = error.localizedDescription }
    }

    private func makeFile(internalCopy: Bool) {
        guard logoPicker == nil else { return }
        do {
            try validate()
            let match = internalCopy ? nil : job.matchingLatestRevision
            preview = try QuoteFile.create(job, internalCopy: internalCopy,
                                           revision: match?.number, issuedAt: match?.issuedAt ?? .now,
                                           issuedZone: match?.issuedZone ?? .current)
        } catch { issue = error.localizedDescription }
    }

    private func limited(_ text: Binding<String>) -> Binding<String> {
        Binding(get: { text.wrappedValue }, set: { text.wrappedValue = String($0.prefix(60)) })
    }

    @MainActor private func receiveLogo() async {
        guard let selected = logoPicker else { return }
        defer {
            if !Task.isCancelled, logoPicker == selected { logoPicker = nil }
        }
        do {
            let bytes = try await selected.loadTransferable(type: Data.self)
            guard !Task.isCancelled, logoPicker == selected else { return }
            guard let data = bytes,
                  let image = UIImage(data: data), max(image.size.width, image.size.height) > 0 else {
                if !Task.isCancelled { issue = "Choose another image." }
                return
            }
            guard !Task.isCancelled else { return }
            let scale = min(1, 512 / max(image.size.width, image.size.height))
            let size = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            job.logo = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
        } catch { if !Task.isCancelled, logoPicker == selected { issue = "This logo could not be imported." } }
    }
}
