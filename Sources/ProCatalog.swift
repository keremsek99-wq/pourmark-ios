import SwiftUI

enum ProCatalog {
    static let app = "PourMark"
    static let id = "com.keremsekerci.pourmark.pro"
    static let symbol = "shippingbox.fill"
    static let title = "Unlimited jobs"
    static let headline = "Quote every job."
    static let lead = "The calculator and three saved jobs are free. Pro removes the limit."
    static let points = ["Unlimited saved jobs and reused rates.", "Compare up to 10 ready-mix suppliers per job.", "See minimums and delivery before you pick one."]
    static let nextStep = "Save as many jobs as you need. Compare supplier bids in Costs."
    static let free = "The calculator, three saved jobs and both PDF formats."
    static let data = "Jobs, addresses, company details and pricing stay on your device until you choose to share. Check the report type before exporting. Internal PDFs can include private costs."
    static let spanishPoints = points
    static let spanishTitle = title
    static let spanishHeadline = headline
    static let spanishLead = lead
    static let spanishNextStep = nextStep
    static let spanishFree = free
    static let spanishData = data
    static let privacyURL = "https://keremsek99-wq.github.io/privacy/pourmark.html"
    static let ink = Color.planInk

    static let nextJob = ProPitch(headline: "Save your next job.",
                                  lead: "Your three free jobs stay open. Pro saves every job with one payment.")
    static let bids = ProPitch(headline: "Compare delivered prices.",
                               lead: "Pro ranks up to 10 suppliers for this job, with minimums and delivery included.")
    static let firstQuote = ProPitch(headline: "Your first quote is saved.",
                                     lead: "Three jobs are free. Pro saves every job and compares supplier prices.")
    static let accent = Color.ember
}

private struct ExampleLabel: View {
    let caption: String
    var body: some View {
        Text(caption.uppercased()).font(.caption.bold()).tracking(0.6)
            .foregroundStyle(.white.opacity(0.86)).fixedSize(horizontal: false, vertical: true)
    }
}

private struct ExampleToggle: View {
    let label: String
    let change: () -> Void
    var body: some View {
        Button(action: change) {
            Label(label, systemImage: "arrow.left.arrow.right")
                .font(.subheadline.bold()).padding(.horizontal, 13).frame(minHeight: 44)
                .foregroundStyle(ProCatalog.ink).background(Color.white, in: Capsule())
        }.buttonStyle(.plain)
    }
}

struct ProExample: View {
    let es: Bool
    @State private var delivered = true
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ExampleLabel(caption: "Sample order · 5 yd³")
            ForEach(0..<2, id: \.self) { i in
                let base = i == 0 ? 725 : 750
                let fee = i == 0 ? 90 : 20
                let best = delivered ? i == 1 : i == 0
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(i == 0 ? "North" : "South").font(.headline)
                        if best {
                            Image(systemName: "checkmark.circle.fill")
                                .accessibilityLabel("Lower cost")
                        }
                        Spacer()
                        Text("$\(base + (delivered ? fee : 0))").bold().monospacedDigit()
                    }
                    Text(delivered ? "$\(base) + $\(fee) delivery" : "$\(base / 5) per yd³")
                        .font(.caption)
                }.accessibilityElement(children: .combine)
            }
            ExampleToggle(label: delivered ? "Compare before delivery" : "Include delivery") { delivered.toggle() }
        }
    }
}
