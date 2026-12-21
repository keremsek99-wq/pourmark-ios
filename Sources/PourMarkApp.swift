import SwiftUI

@main
@MainActor
struct PourMarkApp: App {
    var body: some Scene {
        WindowGroup {
            ProHost {
                JobShelf()
                    .preferredColorScheme(.light)
                    .tint(.ember)
            }
        }
    }
}

extension Color {
    static let planInk = Color(red: 0.075, green: 0.184, blue: 0.208)
    static let ember = Color(red: 0.78, green: 0.25, blue: 0.070)
    static let paper = Color(red: 0.97, green: 0.96, blue: 0.936)
}

struct JobStore {
    let file: URL
    init(directory: URL = URL.applicationSupportDirectory) {
        self.file = directory.appendingPathComponent("PourMark-Jobs.json")
    }

    func load() throws -> [Pour] {
        let bytes: Data
        do { bytes = try Data(contentsOf: file) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
        var jobs = try JSONDecoder().decode([Pour].self, from: bytes)
        // v0.1 only validated the selected rate. An omitted alternative is
        // unpriced, while a missing selected rate must still fail validation.
        for index in jobs.indices {
            switch jobs[index].supply {
            case .truck:
                if jobs[index].bagCost == nil { jobs[index].bagCost = 0 }
            case .bag:
                if jobs[index].bulkPerM3 == nil { jobs[index].bulkPerM3 = 0 }
            }
        }
        return jobs
    }

    func write(_ jobs: [Pour]) throws {
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(jobs).write(to: file, options: [.atomic, .completeFileProtection])
    }

    /// Return a completed milestone only after the same atomic write that stores the quote.
    @discardableResult
    func save(_ edit: Pour, in jobs: inout [Pour], now: Date = .now) throws -> Bool {
        let estimate = try edit.checked()
        let previous = jobs.first { $0.id == edit.id }
        var item = edit
        item.title = edit.cleanTitle
        item.updated = now
        let example = item.isExample || previous?.isExample == true
        if example { item.sampleOrigin = true }
        // A legacy priced estimate or a stored revision already represents a first quote.
        let alreadySaved = previous?.firstQuoteSaved == true || edit.firstQuoteSaved == true ||
            (previous?.rate ?? 0) > 0 || previous?.revisions.isEmpty == false
        let priced = (item.rate ?? 0) > 0 && estimate.total > 0 && estimate.baseCost > 0
        if alreadySaved || priced { item.firstQuoteSaved = true }
        let next = [item] + jobs.filter { $0.id != item.id }
        try write(next)
        jobs = next
        return priced && !alreadySaved && !example
    }
}

/// A single editable takeoff. Changing the selected shape never clears another shape's inputs.
struct QuickPour {
    enum Kind: String, CaseIterable {
        case slab = "Slab", footing = "Footing", column = "Column"

        var example: PourLine {
            let ft = PourUnits.us.metresPerLong, inch = PourUnits.us.metresPerShort
            switch self {
            case .slab: return PourLine(shape: .slab, first: 12 * ft, second: 10 * ft, depth: 4 * inch)
            case .footing: return PourLine(shape: .footing, first: 20 * ft, second: 16 * inch, depth: 8 * inch)
            case .column: return PourLine(shape: .column, first: 8 * ft, second: 12 * inch)
            }
        }
    }

    var units = PourUnits.us
    var kind = Kind.slab
    private var slab = Kind.slab.example
    private var footing = Kind.footing.example
    private var column = Kind.column.example
    var includeRate = false
    var ratePerM3: Double?

    var line: PourLine {
        get {
            switch kind {
            case .slab: return slab
            case .footing: return footing
            case .column: return column
            }
        }
        set {
            switch kind {
            case .slab: slab = newValue
            case .footing: footing = newValue
            case .column: column = newValue
            }
        }
    }

    var sampleSize: Bool {
        let preset = kind.example
        return line.first == preset.first && line.second == preset.second && line.depth == preset.depth
    }

    func estimateDraft() throws -> Pour {
        var job = Pour()
        job.units = units
        job.lines = [line]
        if sampleSize { job.sampleOrigin = true }
        if includeRate {
            guard let ratePerM3, ratePerM3.isFinite, ratePerM3 > 0 else { throw PourError.price }
            job.bulkPerM3 = ratePerM3
        }
        _ = try job.estimate()
        return job
    }
}

struct JobShelf: View {
    private struct EditorDraft: Identifiable {
        let job: Pour
        var startWithCosts = false
        var id: UUID { job.id }
    }

    @State private var jobs: [Pour] = []
    @State private var search = ""
    @State private var draft: EditorDraft?
    @State private var pricedAt: Date?
    @State private var deleting: Pour?
    @State private var issue: String?
    @State private var loaded = false
    @State private var quick = QuickPour()
    @State private var quickOpen = false
    private let store = JobStore()
    private var calculatorActive: Bool { loaded && (jobs.isEmpty || quickOpen) }

    private var visible: [Pour] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return jobs.filter { job in
            if query.isEmpty { return true }
            let sections = job.lines.map { "\($0.displayName) \($0.shape.rawValue)" }
            return ([job.title, job.client, job.contractor] + sections).joined(separator: " ")
                .localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if calculatorActive {
                        LiveTakeoff(measure: $quick) { draft = EditorDraft(job: .siteExample) }
                    } else if !loaded {
                        Button("Reload saved jobs") { read() }.buttonStyle(.bordered)
                    } else {
                        HStack {
                            Text("Saved estimates").font(.headline)
                            Spacer()
                            Text("\(visible.count)").monospacedDigit()
                        }.foregroundStyle(.secondary)
                        HStack(spacing: 9) {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            TextField("Find jobs, clients or sections", text: $search)
                                .autocorrectionDisabled().submitLabel(.search)
                            if !search.isEmpty {
                                Button { search = "" } label: {
                                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                                }.accessibilityLabel("Clear search")
                            }
                        }
                        .padding(.horizontal, 12).frame(minHeight: 46)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14))
                        if visible.isEmpty {
                            ContentUnavailableView.search(text: search)
                        }
                        ForEach(visible) { job in jobRow(job) }
                    }
                }.padding()
            }
            .background(Color.paper.ignoresSafeArea())
            .navigationTitle("PourMark")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { ProInfoButton(compact: true) }
                if loaded && !jobs.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button(quickOpen ? "Saved jobs" : "Quick pour") {
                            clearFocus()
                            quickOpen.toggle()
                        }
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { clearFocus() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if loaded { actions }
            }
            .task { if !loaded { read() } }
            .fullScreenCover(item: $draft, onDismiss: {
                if let pricedAt {
                    self.pricedAt = nil
                    ReviewMilestone.record(completions: [pricedAt])
                }
            }) { current in
                EstimateEditor(initial: current.job, startWithCosts: current.startWithCosts) { edited in
                    var saved = jobs
                    let completed = try store.save(edited, in: &saved)
                    jobs = saved
                    search = ""
                    quickOpen = false
                    if completed { pricedAt = Date() }
                }
            }
            .confirmationDialog("Delete estimate?", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }
            ), titleVisibility: .visible, presenting: deleting) { job in
                Button("Delete \(job.title)", role: .destructive) {
                    do { try persist(jobs.filter { $0.id != job.id }) }
                    catch { issue = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            } message: { job in
                Text(job.revisions.isEmpty ? "This deletes the local estimate." :
                        "The estimate and all \(job.revisions.count) saved revisions will be deleted.")
            }
            .alert("Saved jobs", isPresented: Binding(
                get: { issue != nil }, set: { if !$0 { issue = nil } }
            )) { Button("OK", role: .cancel) {} } message: { Text(issue ?? "") }
        }
    }

    private var continueTitle: String {
        guard let order = try? quick.line.orderM3() else { return "Check measurements" }
        let amount = valueText(order / quick.units.cubicMetresPerBulk, to: 3)
        return "Continue with \(amount) \(quick.units.bulk)"
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if calculatorActive {
                Button {
                    clearFocus()
                    do {
                        let item = try quick.estimateDraft()
                        draft = EditorDraft(job: item, startWithCosts: true)
                    } catch { issue = error.localizedDescription }
                } label: {
                    Label(continueTitle, systemImage: "arrow.right")
                        .font(.headline).monospacedDigit().frame(maxWidth: .infinity, minHeight: 35)
                }
                .buttonStyle(.borderedProminent)
                .disabled((try? quick.estimateDraft()) == nil)
                .accessibilityHint("Opens costs for this estimate. Nothing is saved yet.")
            }
            if calculatorActive {
                Button("Start a blank estimate") {
                    clearFocus()
                    draft = EditorDraft(job: Pour())
                }.font(.subheadline.bold()).tint(Color.planInk).frame(minHeight: 44)
            } else {
                Button {
                    clearFocus()
                    draft = EditorDraft(job: Pour())
                } label: {
                    Label("New estimate", systemImage: "plus")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 35)
                }.buttonStyle(.borderedProminent)
            }
        }.padding(.horizontal, 16).padding(.vertical, 8).background(.regularMaterial)
    }

    private func jobRow(_ job: Pour) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(job.lines.count == 1 ? job.shape.rawValue : "\(job.lines.count) sections").font(.subheadline.bold()).foregroundStyle(Color.ember)
                Spacer()
                Text(job.updated, format: .dateTime.month(.abbreviated).day().year()).font(.caption).foregroundStyle(.secondary)
                Menu {
                    Button("Reuse rates", systemImage: "dollarsign.circle") { reuseRates(from: job) }
                    Button("Duplicate", systemImage: "plus.square.on.square") {
                        draft = EditorDraft(job: job.duplicateEstimate())
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = job }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 42, height: 36).contentShape(Rectangle())
                }.accessibilityLabel("Job options")
            }
            Button {
                draft = EditorDraft(job: job)
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(job.title).font(.title3.bold())
                    if let last = job.revisions.last {
                        Text("Last saved quote · \(last.label) · \(dollars(last.total))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !job.client.isEmpty { Text(job.client).font(.subheadline).foregroundStyle(.secondary) }
                    if let e = try? job.estimate() {
                        HStack {
                            Text("\(valueText(e.order / job.units.cubicMetresPerBulk)) \(job.units.bulk)")
                            Spacer()
                            Text((job.rate ?? 0) > 0 ? dollars(e.total) : "Quantities only").fontWeight(.semibold)
                            Image(systemName: "chevron.right").font(.caption)
                        }.monospacedDigit()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 18)
            .background(.white, in: RoundedRectangle(cornerRadius: 18))
    }

    private func reuseRates(from source: Pour) {
        // New job, no client, measurements, material counts or labor transferred.
        var next = Pour()
        if source.isExample { next.sampleOrigin = true }
        next.contractor = source.contractor
        next.logo = source.logo
        next.units = source.units
        next.supply = source.supply
        next.yieldM3 = source.yieldM3
        next.bulkPerM3 = source.bulkPerM3
        next.bagCost = source.bagCost
        next.deliveryCost = source.deliveryCost
        next.minimumM3 = source.minimumM3
        next.incrementM3 = source.incrementM3
        next.barCost = source.barCost
        next.panelCost = source.panelCost
        next.markupPercent = source.markupPercent
        draft = EditorDraft(job: next)
    }

    private func read() {
        do {
            jobs = try store.load()
            loaded = true
        } catch { issue = "Could not open your jobs. The original file is untouched. " + error.localizedDescription }
    }

    private func persist(_ changes: [Pour]) throws {
        try store.write(changes)
        jobs = changes
    }
}

private struct LiveTakeoff: View {
    @Binding var measure: QuickPour
    let sample: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    private var units: PourUnits { measure.units }
    private var line: PourLine { measure.line }
    private var sizeOK: Bool { (try? line.orderM3()) != nil }
    private var estimate: Estimate? { try? measure.estimateDraft().estimate() }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            result
            Picker("Section type", selection: $measure.kind) {
                ForEach(QuickPour.Kind.allCases, id: \.self) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }.pickerStyle(.segmented)
            measurements
            Button {
                clearFocus()
                sample()
            } label: {
                HStack(spacing: 12) {
                    PourSketch(shape: .stairs).frame(width: 56, height: 48)
                        .background(Color.planInk, in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Try Cedar House · 3 sections").font(.subheadline.bold())
                        Text("See an estimate with rates, labor and a client PDF.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption)
                }.multilineTextAlignment(.leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Text("Add stairs, curbs or more sections in the full estimate. Nothing is saved until you choose Save.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(measure.sampleSize ? "Example · Concrete needed" : "Concrete needed")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color(red: 1, green: 0.74, blue: 0.54))
                    if let order = try? line.orderM3(), let net = try? line.netM3() {
                        Text("\(valueText(order / units.cubicMetresPerBulk, to: 3)) \(units.bulk)")
                            .font(.largeTitle.bold()).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text("\(valueText(net / units.cubicMetresPerBulk, to: 3)) \(units.bulk) net  +  \(valueText(line.wastePercent ?? 0))%")
                            .font(.subheadline).monospacedDigit()
                    } else {
                        Text("Enter the dimensions below").font(.title3.bold())
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize {
                    PourSketch(shape: line.shape).frame(width: 94, height: 76)
                }
            }.accessibilityElement(children: .combine)
            Divider().overlay(.white.opacity(0.32))
            if measure.includeRate, let e = estimate {
                LabeledContent("Concrete only", value: dollars(e.concrete))
                    .font(.headline).monospacedDigit()
            } else {
                Text(measure.sampleSize ? "Enter your own measurements below." :
                        "One \(line.shape.rawValue.lowercased()) · Before supplier minimums")
                    .font(.footnote.weight(.medium))
            }
        }.foregroundStyle(.white).padding(18)
            .background(Color.planInk, in: RoundedRectangle(cornerRadius: 21))
    }

    private var measurements: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Dimensions").font(.headline)
                Spacer(minLength: 6)
                Picker("Units", selection: $measure.units) {
                    ForEach(PourUnits.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).frame(maxWidth: 158)
            }
            VStack(spacing: 1) {
                NumberLine(label: line.shape.first, unit: units.long, value: $measure.line.first,
                           scale: units.metresPerLong).frame(minHeight: 44)
                Divider()
                NumberLine(label: line.shape.second, unit: line.shape == .slab ? units.long : units.short,
                           value: $measure.line.second, scale: line.shape == .slab ? units.metresPerLong : units.metresPerShort)
                    .frame(minHeight: 44)
                if line.shape != .column {
                    Divider()
                    NumberLine(label: line.shape.third, unit: units.short, value: $measure.line.depth,
                               scale: units.metresPerShort).frame(minHeight: 44)
                }
                Divider()
                NumberLine(label: "Extra allowance", unit: "%", value: $measure.line.wastePercent)
                    .frame(minHeight: 44)
            }.id(measure.kind)
            Divider()
            Toggle("Include ready-mix price", isOn: $measure.includeRate)
                .font(.subheadline.bold()).tint(Color.ember).frame(minHeight: 44)
            if measure.includeRate {
                NumberLine(label: "Price per \(units.bulk)", unit: "USD", value: $measure.ratePerM3,
                           scale: 1 / units.cubicMetresPerBulk).frame(minHeight: 44)
                Text("Delivery, minimums, labor and markup can be added in Costs.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if !sizeOK {
                Text("Use positive dimensions and 0–100% extra. Check the units beside each value.")
                    .font(.footnote).foregroundStyle(Color.ember)
            } else if estimate == nil {
                Text("Check the order size and enter a positive unit price or switch off pricing.")
                    .font(.footnote).foregroundStyle(Color.ember)
            }
        }.padding(.horizontal, 16).padding(.vertical, 12)
            .background(.white, in: RoundedRectangle(cornerRadius: 18))
    }
}
