#if !os(watchOS)
import SwiftUI
#if os(iOS)
import Messages
#endif

// The month-end review's views, shared by the iPhone and Mac apps and the iMessage app.

/// The review's headline: what was left (or over) of the month's budget, and the
/// categories that went over. Also the picture inside a review bubble in Messages.
struct MonthReviewCard: View {
    let review: MonthReview

    private func money(_ cents: Int64) -> String { Money.format(cents, showCents: false) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Messages draws the app icon over the top-left corner, so the header stays on the right.
            HStack {
                Spacer()
                Text("\(review.monthName()) review").font(.caption).foregroundStyle(.secondary)
            }
            Text(money(abs(review.remainingCents)))
                .font(.system(size: 36, weight: .bold, design: .rounded))
                .foregroundStyle(review.remainingCents < 0 ? Color.red : Color.primary)
            Text(review.remainingCents >= 0
                 ? "left of the \(money(review.budgetCents)) budget"
                 : "over the \(money(review.budgetCents)) budget")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            meter
            if !review.over.isEmpty {
                Divider().padding(.vertical, 2)
                ForEach(review.over.prefix(3)) { line in
                    HStack {
                        Text("\(line.emoji) \(line.name)").lineLimit(1)
                        Spacer()
                        Text("\(money(line.cents)) over").foregroundStyle(.red).monospacedDigit()
                    }
                    .font(.subheadline)
                }
                if review.over.count > 3 {
                    Text("and \(review.over.count - 3) more over").font(.caption).foregroundStyle(.secondary)
                }
            } else if review.spentCents > 0 {
                Text("Every category stayed within its limit.").font(.caption).foregroundStyle(.secondary)
            }
            if review.leftoverCents > 0 {
                Text("\(money(review.leftoverCents)) left over").font(.caption.weight(.semibold))
            }
        }
    }

    /// Drawn by hand: ProgressView doesn't render into the bubble's image.
    @ViewBuilder
    private var meter: some View {
        if review.budgetCents > 0 {
            let fraction = min(max(Double(review.spentCents) / Double(review.budgetCents), 0), 1)
            Capsule()
                .fill(Color.secondary.opacity(0.2))
                .frame(height: 6)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(review.remainingCents < 0 ? Color.red : (fraction > 0.85 ? Color.orange : Color.green))
                            .frame(width: max(proxy.size.width * fraction, fraction > 0 ? 6 : 0))
                    }
                }
        }
    }
}

/// The review's details, as list sections: what went over, what was left and where the
/// leftover went.
struct MonthReviewSections: View {
    let review: MonthReview

    private func money(_ cents: Int64) -> String { Money.format(cents, showCents: false) }

    var body: some View {
        if review.isEmpty {
            Section {
                Text("Nothing was budgeted or spent in \(review.monthName()).").foregroundStyle(.secondary)
            }
        } else {
            if !review.over.isEmpty {
                Section("Went over") {
                    ForEach(review.over) { line in
                        row(line, value: "\(money(line.cents)) over", color: .red)
                    }
                }
            }
            if !review.left.isEmpty {
                Section("Money left") {
                    ForEach(review.left) { line in
                        row(line, value: "\(money(line.cents)) left", color: .secondary)
                    }
                }
            }
            Section {
                HStack {
                    Text(review.leftoverCents >= 0 ? "Left over" : "Short").font(.body.weight(.semibold))
                    Spacer()
                    Text(money(abs(review.leftoverCents)))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(review.leftoverCents < 0 ? Color.red : Color.primary)
                        .monospacedDigit()
                }
                ForEach(review.uses) { use in
                    HStack {
                        Label(review.label(for: use), systemImage: icon(for: use))
                        Spacer()
                        Text(money(use.cents)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.subheadline)
                }
            } header: {
                Text("Where the leftover went")
            } footer: {
                Text(footer)
            }
        }
    }

    private var footer: String {
        if review.leftoverCents < 0 {
            return review.leftoverIsFromIncome
                ? "\(money(-review.leftoverCents)) more went out than came in."
                : "\(money(-review.leftoverCents)) more was spent than budgeted."
        }
        return review.leftoverIsFromIncome
            ? "Income logged in \(review.monthName()) minus what was spent."
            : "The budget minus what was spent. Log income to measure against what came in."
    }

    private func icon(for use: MonthReview.Use) -> String {
        switch use.kind {
        case .goal: "arrow.down.to.line.circle"
        case .rollover: "arrow.uturn.forward.circle"
        case .notMoved: "tray"
        }
    }

    private func row(_ line: MonthReview.Line, value: String, color: Color) -> some View {
        HStack {
            Text("\(line.emoji) \(line.name)")
            Spacer()
            Text(value).foregroundStyle(color).monospacedDigit()
        }
    }
}

#if os(iOS)
/// A review bubble for Messages. Tapping it opens the same review in the iMessage app.
@MainActor
enum MonthReviewBubble {
    static func message(for review: MonthReview, session: MSSession? = nil) -> MSMessage {
        let layout = MSMessageTemplateLayout()
        let card = MonthReviewCard(review: review)
            .padding(16)
            .frame(width: 300)
            .background(Color(uiColor: .systemBackground))
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        layout.image = renderer.uiImage

        let budget = Money.format(review.budgetCents, showCents: false)
        layout.caption = review.remainingCents >= 0
            ? "\(review.monthName()) review: \(Money.format(review.remainingCents, showCents: false)) left"
            : "\(review.monthName()) review: \(Money.format(-review.remainingCents, showCents: false)) over"
        layout.subcaption = "\(Money.format(review.spentCents, showCents: false)) of \(budget) spent"
        if !review.over.isEmpty {
            layout.trailingSubcaption = review.over.count == 1 ? "1 category over" : "\(review.over.count) categories over"
        }

        let message = MSMessage(session: session ?? MSSession())
        message.layout = layout
        message.url = review.url
        message.summaryText = layout.caption
        return message
    }
}
#endif
#endif
