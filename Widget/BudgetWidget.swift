import WidgetKit
import SwiftUI
import AppIntents

private let addExpenseURL = URL(string: "twocents://add")!

struct BudgetEntry: TimelineEntry {
    let date: Date
    let summary: MonthSummary?
}

struct BudgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BudgetEntry {
        BudgetEntry(date: .now, summary: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (BudgetEntry) -> Void) {
        let summary = context.isPreview ? MonthSummary.sample : SnapshotStore.read()
        completion(BudgetEntry(date: .now, summary: summary?.rolledForward(to: .now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BudgetEntry>) -> Void) {
        let now = Date.now
        let entry = BudgetEntry(date: now, summary: SnapshotStore.read()?.rolledForward(to: now))
        // The app reloads the widget whenever data changes. This is only a fallback,
        // and also flips the widget over at the start of a new month.
        let nextMonth = Calendar.current.dateInterval(of: .month, for: now)?.end ?? now.addingTimeInterval(3600)
        let next = min(nextMonth, now.addingTimeInterval(3 * 3600))
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct BudgetWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BudgetEntry

    var body: some View {
        if let summary = entry.summary {
            switch family {
            #if os(iOS)
            case .accessoryCircular:
                Gauge(value: summary.progress) {
                    Image(systemName: "dollarsign")
                } currentValueLabel: {
                    Text(Money.format(summary.totalRemainingCents, showCents: false))
                        .minimumScaleFactor(0.5)
                }
                .gaugeStyle(.accessoryCircularCapacity)
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Text("Two Cents").font(.caption2).foregroundStyle(.secondary)
                    Text("\(Money.format(summary.totalRemainingCents, showCents: false)) left")
                        .font(.headline)
                        .widgetAccentable()
                    ProgressView(value: summary.progress)
                }
            case .accessoryInline:
                Label("\(Money.format(summary.totalRemainingCents, showCents: false)) left this month",
                      systemImage: "dollarsign.circle")
            #endif
            case .systemMedium, .systemLarge:
                MediumView(summary: summary, rows: family == .systemLarge ? 8 : 3)
            case .systemExtraLarge:
                ExtraLargeView(summary: summary)
            default:
                SmallView(summary: summary)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "dollarsign.circle.fill").font(.title)
                Text("Open Two Cents to set up your budget").font(.caption).multilineTextAlignment(.center)
            }
        }
    }
}

/// Tapping "+" opens Two Cents straight to the Add Expense sheet.
private struct AddButton: View {
    var body: some View {
        Link(destination: addExpenseURL) {
            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
        }
        .accessibilityLabel("Log expense")
    }
}

private struct SmallView: View {
    let summary: MonthSummary
    /// False in StandBy and on the Mac desktop, where the widget has no background:
    /// the number gets bigger so it reads from across the room.
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The "+" sits in this header row, so in the medium and large widgets it
            // stays in the left column instead of covering the category list.
            HStack(alignment: .center) {
                Text(summary.month.formatted(.dateTime.month(.wide)))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                AddButton()
            }
            Spacer()
            Text(Money.format(summary.totalRemainingCents, showCents: false))
                .font(.system(showsBackground ? .title : .largeTitle, design: .rounded).bold())
                .minimumScaleFactor(0.5)
                .foregroundStyle(summary.totalRemainingCents < 0 ? .red : .primary)
            Text(summary.totalRemainingCents < 0 ? "over budget" : "left")
                .font(.caption)
                .foregroundStyle(.secondary)
            ProgressView(value: summary.progress)
                .tint(summary.totalRemainingCents < 0 ? .red : .green)
        }
    }
}

private struct MediumView: View {
    let summary: MonthSummary
    let rows: Int

    /// Categories closest to running out come first.
    private var top: [CategorySummary] {
        summary.categories
            .filter { $0.limitCents > 0 }
            .sorted { $0.progress > $1.progress }
            .prefix(rows)
            .map { $0 }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            SmallView(summary: summary).frame(maxWidth: 120)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(top) { CategoryRowView(row: $0) }
            }
        }
    }
}

/// One category's name, what's left and its progress bar.
private struct CategoryRowView: View {
    let row: CategorySummary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("\(row.emoji) \(row.name)").font(.caption.weight(.medium)).lineLimit(1)
                Spacer()
                Text(Money.format(row.remainingCents, showCents: false))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(row.isOver ? .red : .secondary)
            }
            ProgressView(value: row.progress)
                .tint(row.isOver ? .red : (row.progress > 0.85 ? .orange : .green))
        }
    }
}

/// The extra-large size (the Mac desktop and iPad): the month and who spent what on the left,
/// and every category with a limit in two columns, closest to running out first.
private struct ExtraLargeView: View {
    let summary: MonthSummary

    private var rows: [CategorySummary] {
        Array(summary.categories
            .filter { $0.limitCents > 0 }
            .sorted { $0.progress > $1.progress }
            .prefix(16))
    }

    private var spenders: [(name: String, cents: Int64)] {
        summary.spentBySpender
            .filter { !$0.key.isEmpty && $0.value > 0 }
            .sorted { $0.value > $1.value }
            .prefix(4)
            .map { (name: $0.key, cents: $0.value) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                SmallView(summary: summary).frame(height: 130)
                if !spenders.isEmpty {
                    Divider()
                    Text("Who spent what").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(spenders, id: \.name) { spender in
                        HStack {
                            Text(spender.name).font(.caption).lineLimit(1)
                            Spacer()
                            Text(Money.format(spender.cents, showCents: false)).font(.caption.monospacedDigit())
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 170)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible())],
                      alignment: .leading, spacing: 10) {
                ForEach(rows) { CategoryRowView(row: $0) }
            }
        }
    }
}

struct BudgetWidget: Widget {
    let kind = "BudgetWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BudgetProvider()) { entry in
            BudgetWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Budget Left")
        .description("See what's left in your shared budget this month.")
        .supportedFamilies(Self.families)
    }

    #if os(iOS)
    private static let families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge,
                                                   .systemExtraLarge,
                                                   .accessoryCircular, .accessoryRectangular,
                                                   .accessoryInline]
    #else
    // Lock Screen sizes don't exist on the Mac; extra large is a desktop size.
    private static let families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge,
                                                   .systemExtraLarge]
    #endif
}

#if os(iOS)
/// Control Center / Lock Screen / Action button control that opens Add Expense.
/// iPhone only: Mac controls need macOS 26, and the Mac app supports macOS 15.
struct QuickLogControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "QuickLogControl") {
            ControlWidgetButton(action: OpenAddExpenseIntent()) {
                Label("Log Expense", systemImage: "dollarsign.circle.fill")
            }
        }
        .displayName("Log Expense")
        .description("Open Two Cents ready to log an expense.")
    }
}
#endif

@main
struct TwoCentsWidgetBundle: WidgetBundle {
    var body: some Widget {
        BudgetWidget()
        CategoryWidget()
        QuickLogWidget()
        #if os(iOS)
        QuickLogControl()
        #endif
    }
}

#Preview(as: .systemMedium) {
    BudgetWidget()
} timeline: {
    BudgetEntry(date: .now, summary: .sample)
}

#if os(macOS)
#Preview("Budget Left, extra large", as: .systemExtraLarge) {
    BudgetWidget()
} timeline: {
    BudgetEntry(date: .now, summary: .sample)
}
#endif
