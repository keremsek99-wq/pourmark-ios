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
}

struct JobShelf: View {
    @State private var jobs: [Pour] = []
    @State private var search = ""
    @State private var draft: Pour?
    @State private var deleting: Pour?
    @State private var issue: String?
    @State private var loaded = false
    private let store = JobStore()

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
                    if jobs.isEmpty && loaded {
                        welcome
                    } else if !loaded {
                        Button("Reload saved jobs") { read() }.buttonStyle(.bordered)
                    } else {
                        HStack {
                            Text("Saved estimates").font(.headline)
                            Spacer()
                            Text("\(visible.count)").monospacedDigit()
                        }.foregroundStyle(.secondary)
                        if visible.isEmpty {
                            ContentUnavailableView.search(text: search)
                        }
                        ForEach(visible) { job in jobRow(job) }
                    }
                }.padding()
            }
            .background(Color.paper.ignoresSafeArea())
            .searchable(text: $search, prompt: "Find jobs, clients or sections")
            .navigationTitle("PourMark")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { ProInfoButton(compact: true) }
                if loaded && !jobs.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Sample") { draft = Pour.siteExample }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    draft = Pour()
                } label: {
                    Label("New estimate", systemImage: "plus")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                }.buttonStyle(.borderedProminent).disabled(!loaded)
                    .padding().background(.regularMaterial)
            }
            .task { if !loaded { read() } }
            .fullScreenCover(item: $draft) { current in
                EstimateEditor(initial: current) { edited in
                    var updated = edited
                    updated.title = edited.cleanTitle
                    updated.updated = Date()
                    try persist([updated] + jobs.filter { $0.id != edited.id })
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

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Concrete estimates").font(.subheadline.bold()).foregroundStyle(.orange)
            HStack(spacing: 0) {
                PourSketch(shape: .slab)
                PourSketch(shape: .stairs)
                PourSketch(shape: .column)
            }.frame(height: 86)
            Text("One order for\nthe whole job.").font(.largeTitle.bold())
            Text("Combine shapes, compare supply costs and share a client quote. Jobs stay on this device.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.8))
            Button {
                draft = Pour.siteExample
            } label: {
                Label("Try Cedar House · 3 sections", systemImage: "arrow.up.right.circle.fill")
                    .font(.headline)
            }.tint(.white)
        }.foregroundStyle(.white).padding(24)
            .background(Color.planInk, in: RoundedRectangle(cornerRadius: 24))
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
                        draft = job.duplicateEstimate()
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = job }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 42, height: 36).contentShape(Rectangle())
                }.accessibilityLabel("Job options")
            }
            Button {
                draft = job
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
        draft = next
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
