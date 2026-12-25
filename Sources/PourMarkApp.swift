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

    /// Saved jobs in the free edition. Examples never count.
    static let freeJobs = 3

    static func reachedLimit(_ jobs: [Pour], unlocked: Bool) -> Bool {
        !unlocked && jobs.filter { !$0.isExample }.count >= freeJobs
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

    init(units: PourUnits = .us) {
        self.units = units
    }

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
        // The preset is a common real size. Once someone names and prices it,
        // it is their job, so only the ready-made house stays an example.
        job.sampleOrigin = false
        if includeRate {
            guard let ratePerM3, ratePerM3.isFinite, ratePerM3 > 0 else { throw PourError.price }
            job.bulkPerM3 = ratePerM3
        }
        _ = try job.estimate()
        return job
    }
}

/// Saved jobs are ordered by the last successful write. Clock changes must
/// not bring back an older estimate. Examples stay in the list for reference.
struct RecentEstimate {
    let job: Pour
    let estimate: Estimate
    let stage: EstimateStage

    init?(jobs: [Pour], search: String = "") {
        guard search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        for candidate in jobs where !candidate.isExample {
            guard let value = try? candidate.checked() else { continue }
            job = candidate
            estimate = value
            stage = (candidate.rate ?? 0) > 0 && value.total > 0 ? .quote : .costs
            return
        }
        return nil
    }

    var purchase: String {
        if job.supply == .bag { return "\(estimate.bags) bags" }
        return "\(valueText(estimate.truckM3 / job.units.cubicMetresPerBulk)) \(job.units.bulk) billed"
    }
}

struct JobShelf: View {
    private struct EditorDraft: Identifiable {
        let job: Pour
        var start: EstimateStage = .measure
        var fromCalculator = false
        var reusedRates = false
        var id: UUID { job.id }
    }

    @State private var jobs: [Pour] = []
    @State private var search = ""
    @State private var draft: EditorDraft?
    @EnvironmentObject private var access: ProAccess
    @State private var paywall = false
    @State private var pricedAt: Date?
    @State private var offerReady = false
    @State private var deleting: Pour?
    @State private var issue: String?
    @State private var loaded = false
    @State private var quick = QuickPour()
    @State private var quickOpen = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private static let shelfStore: JobStore = {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains(where: { $0 == "--preview-return" || $0 == "--preview-limit" || $0 == "--preview-store" }) {
            // Isolate every read, edit and delete from any saved simulator jobs.
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let store = JobStore(directory: directory)
            if ProcessInfo.processInfo.arguments.contains("--preview-store") {
                try? store.write([storeJob()])
                return store
            }
            var patio = Pour()
            patio.title = "Courtyard slab"
            patio.client = "Westfield Studio"
            patio.updated = Date(timeIntervalSince1970: 1_797_336_000)
            patio.lines = [PourLine(first: 18 * 0.3048, second: 9 * 0.3048, depth: 4 * 0.0254)]
            patio.bulkPerM3 = 150 / patio.units.cubicMetresPerBulk
            patio.minimumM3 = 3 * patio.units.cubicMetresPerBulk
            patio.deliveryCost = 65
            patio.laborCost = 425
            patio.markupPercent = 15
            patio.firstQuoteSaved = true
            var posts = Pour()
            posts.title = "Garden gate"
            posts.updated = patio.updated.addingTimeInterval(-86400)
            posts.lines = [PourLine(shape: .column, first: 1, second: 0.3, count: 4)]
            var walk = posts
            walk.id = UUID()
            walk.title = "Side walk"
            walk.lines = [PourLine(shape: .slab, first: 9, second: 1.2, depth: 0.1)]
            let full = ProcessInfo.processInfo.arguments.contains("--preview-limit")
            try? store.write(full ? [patio, posts, walk] : [patio, posts])
            return store
        }
        #endif
        return JobStore()
    }()
    #if DEBUG && targetEnvironment(simulator)
    /// Fictional names and prices for the App Store screens.
    private static func storeJob() -> Pour {
        var job = Pour()
        let yard = job.units.cubicMetresPerBulk, foot = job.units.metresPerLong, inch = job.units.metresPerShort
        job.sampleOrigin = false
        job.firstQuoteSaved = true
        job.title = "Backyard patio"
        job.client = "Morgan Ellis"
        job.contractor = "Ridgeway Concrete"
        job.lines = [PourLine(name: "Patio", first: 24 * foot, second: 16 * foot, depth: 4 * inch)]
        job.bulkPerM3 = 160 / yard
        job.minimumM3 = 3 * yard
        job.incrementM3 = 0.25 * yard
        job.deliveryCost = 95
        job.laborCost = 1450
        job.markupPercent = 20
        for bid in [SupplierBid(name: "North Ready Mix", rate: 145 / yard, minimum: 6 * yard,
                                increment: 0.5 * yard, delivery: 180),
                    SupplierBid(name: "South Concrete", rate: 158 / yard, minimum: 3 * yard,
                                increment: 0.25 * yard, delivery: 0)] {
            try? job.saveBid(bid)
        }
        return job
    }
    #endif
    private var store: JobStore { Self.shelfStore }
    private var calculatorActive: Bool { loaded && (jobs.isEmpty || quickOpen) }

    private var limited: Bool { JobStore.reachedLimit(jobs, unlocked: access.rights.unlocked) }

    /// Ask before the work starts, never at Save. Saved jobs and examples stay open.
    private func open(_ next: EditorDraft) {
        let saved = jobs.contains { $0.id == next.job.id }
        if limited && !saved && (!next.job.isExample || next.fromCalculator) { paywall = true }
        else { draft = next }
    }

    private var visible: [Pour] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return jobs }
        return jobs.filter { job in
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
                        LiveTakeoff(measure: $quick) { open(EditorDraft(job: .siteExample)) }
                    } else if !loaded {
                        Button("Reload saved jobs") { read() }.buttonStyle(.bordered)
                    } else {
                        savedList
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
                if loaded { actions.proFirstOffer(ready: $offerReady, pitch: ProCatalog.firstQuote) }
            }
            .task { if !loaded { read() } }
            .sheet(isPresented: $paywall) { ProPaywall(pitch: ProCatalog.nextJob) }
            .fullScreenCover(item: $draft, onDismiss: {
                if let pricedAt {
                    self.pricedAt = nil
                    ReviewMilestone.record(completions: [pricedAt])
                    offerReady = true
                }
            }) { current in
                EstimateEditor(initial: current.job, start: current.start, reusedRates: current.reusedRates) { edited in
                    var saved = jobs
                    let completed = try store.save(edited, in: &saved)
                    jobs = saved
                    search = ""
                    quickOpen = false
                    if current.fromCalculator { quick = QuickPour(units: edited.units) }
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
        return "Continue with \(amount) \(quick.units.bulk)" + (limited ? " · Pro" : "")
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if calculatorActive {
                Button {
                    clearFocus()
                    do {
                        let item = try quick.estimateDraft()
                        open(EditorDraft(job: item, start: .costs, fromCalculator: true))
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
                Button(limited ? "Start a blank estimate · Pro" : "Start a blank estimate") {
                    clearFocus()
                    open(EditorDraft(job: Pour()))
                }.font(.subheadline.bold()).tint(Color.planInk).frame(minHeight: 44)
            } else {
                Button {
                    clearFocus()
                    open(EditorDraft(job: Pour()))
                } label: {
                    Label(limited ? "New estimate · Pro" : "New estimate", systemImage: "plus")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 35)
                }.buttonStyle(.borderedProminent)
            }
        }.padding(.horizontal, 16).padding(.vertical, 8).background(.regularMaterial)
    }

    @ViewBuilder private var savedList: some View {
        let recent = RecentEstimate(jobs: jobs, search: search)
        let remaining = visible.filter { $0.id != recent?.job.id }
        if jobs.count > 1 || !search.isEmpty {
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
        }
        if let recent { recentCard(recent) }
        if !remaining.isEmpty {
            HStack {
                Text(recent == nil ? "Saved estimates" : "Other estimates").font(.headline)
                Spacer()
                Text("\(remaining.count)").monospacedDigit()
            }.foregroundStyle(.secondary)
            ForEach(remaining) { job in jobRow(job) }
        } else if recent == nil {
            ContentUnavailableView.search(text: search)
        }
        if limited && search.isEmpty {
            ProLimitRow(title: "Three free jobs saved",
                        detail: "Keep editing these and use the calculator for free. Pro saves every job.") { paywall = true }
        }
    }

    private func recentCard(_ recent: RecentEstimate) -> some View {
        let job = recent.job
        let priced = recent.stage == .quote
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Last saved").font(.subheadline.bold())
                Text(job.updated, style: .date).font(.caption)
                Spacer()
                options(job).tint(.white)
            }.foregroundStyle(.white.opacity(0.85))
            Button {
                open(EditorDraft(job: job, start: recent.stage))
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    Text(job.title).font(.title2.bold())
                    if !job.client.isEmpty {
                        Text(job.client).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    }
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(priced ? "Client total" : "Quantities only")
                                .font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.85))
                            if priced {
                                Text(dollars(recent.estimate.total)).font(.title.bold())
                                    .lineLimit(1).minimumScaleFactor(0.65)
                            }
                            Text(recent.purchase).font(priced ? .subheadline : .title3.bold())
                        }
                        .monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
                        if !typeSize.isAccessibilitySize && job.lines.count == 1 {
                            PourSketch(shape: job.shape).frame(width: 86, height: 64)
                        }
                    }
                    if let last = job.revisions.last {
                        Text("Last saved quote · \(last.label) · \(dollars(last.total))")
                            .font(.footnote).foregroundStyle(.white.opacity(0.85))
                    }
                    HStack {
                        Text(priced ? "Review quote" : "Add supply rate")
                        Spacer()
                        Image(systemName: "arrow.right")
                    }
                    .font(.headline).foregroundStyle(Color(red: 1, green: 0.74, blue: 0.54))
                    .frame(minHeight: 44)
                }
                .multilineTextAlignment(.leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if priced {
                Divider().overlay(.white.opacity(0.32))
                Button {
                    open(EditorDraft(job: job.rateTemplate(), reusedRates: true))
                } label: {
                    Label("New job with these rates", systemImage: "plus.circle")
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.plain)
                .accessibilityHint("Opens a blank estimate with these rates and supplier terms.")
            }
        }
        .foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 8)
        .background(Color.planInk, in: RoundedRectangle(cornerRadius: 21))
    }

    private func options(_ job: Pour) -> some View {
        Menu {
            Button("Edit sections", systemImage: "pencil") { open(EditorDraft(job: job)) }
            Button("Reuse rates", systemImage: "dollarsign.circle") {
                open(EditorDraft(job: job.rateTemplate(), reusedRates: true))
            }
            Button("Duplicate", systemImage: "plus.square.on.square") {
                open(EditorDraft(job: job.duplicateEstimate()))
            }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = job }
        } label: {
            Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel("Options for \(job.title)")
    }

    private func jobRow(_ job: Pour) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(job.lines.count == 1 ? job.shape.rawValue : "\(job.lines.count) sections").font(.subheadline.bold()).foregroundStyle(Color.ember)
                Spacer()
                Text(job.updated, format: .dateTime.month(.abbreviated).day().year()).font(.caption).foregroundStyle(.secondary)
                options(job)
            }
            Button {
                open(EditorDraft(job: job))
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

    private func read() {
        do {
            jobs = try store.load()
            quick = QuickPour(units: RecentEstimate(jobs: jobs)?.job.units ?? .us)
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
