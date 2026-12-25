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
        BudgetEntry(date: .now, summary: .gallerySample(for: context.family))
    }

    func getSnapshot(in context: Context, completion: @escaping (BudgetEntry) -> Void) {
        let summary = context.isPreview ? MonthSummary.gallerySample(for: context.family) : SnapshotStore.read()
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
                // Lock Screen amounts stay hidden until the phone is unlocked.
                .privacySensitive()
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Text("Two Cents").font(.caption2).foregroundStyle(.secondary)
                    Group {
                        Text("\(Money.format(summary.totalRemainingCents, showCents: false)) left")
                            .font(.headline)
                            .widgetAccentable()
                        ProgressView(value: summary.progress)
                    }
                    .privacySensitive()
                }
            case .accessoryInline:
                Label("\(Money.format(summary.totalRemainingCents, showCents: false)) left this month",
                      systemImage: "dollarsign.circle")
                    .privacySensitive()
            #endif
            case .systemMedium, .systemLarge:
                MediumView(summary: summary, rows: family == .systemLarge ? 8 : 3)
            case .systemExtraLarge:
                ExtraLargeView(summary: summary)
            default:
                // The tall size is checked here rather than as a case, since the Mac
                // widgets target macOS 15 and the tall size needs macOS 27.
                if family.isTallPortrait {
                    TallView(summary: summary)
                } else {
                    SmallView(summary: summary)
                }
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

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            SmallView(summary: summary).frame(maxWidth: 120)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(summary.closestToRunningOut(rows)) { row in
                    CategoryRow(row: row)
                }
            }
        }
    }
}

/// One category's name, what's left, and a bar.
private struct CategoryRow: View {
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

    private var spenders: [(name: String, cents: Int64)] {
        summary.spentBySpender
            .filter { !$0.key.isEmpty && $0.value > 0 }
            .sorted { $0.value > $1.value }
            .prefix(3)
            .map { (name: $0.key, cents: $0.value) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                SmallView(summary: summary).frame(height: 130)
                ForEach(spenders, id: \.name) { spender in
                    StatTile(title: "\(spender.name) spent", value: spender.cents)
                }
                if let leftToAssign = summary.leftToAssignCents {
                    StatTile(title: "To assign", value: leftToAssign, warnIfNegative: true)
                }
                Spacer(minLength: 0)
            }
            .frame(width: 170)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible())],
                      alignment: .leading, spacing: 10) {
                ForEach(summary.closestToRunningOut(16)) { CategoryRow(row: $0) }
            }
        }
    }
}

/// The tall extra-large widget, new in iOS 27 (a full Home Screen page on iPhone, 4 icons
/// wide by 6 tall): the total up top, who spent what, then the categories at full width.
private struct TallView: View {
    let summary: MonthSummary

    /// About what fits under the header on the smallest iPhone before rows get cut off.
    private let rows = 9

    private var spenders: [(name: String, cents: Int64)] {
        summary.spentBySpender
            .sorted { $0.value > $1.value }
            .prefix(2)
            .map { (name: $0.key, cents: $0.value) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.month.formatted(.dateTime.month(.wide)))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(summary.householdName)
                        .font(.headline)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                AddButton()
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Money.format(abs(summary.totalRemainingCents), showCents: false))
                        .font(.system(.largeTitle, design: .rounded).bold())
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .foregroundStyle(summary.totalRemainingCents < 0 ? .red : .primary)
                    Text(summary.totalRemainingCents < 0
                         ? "over budget"
                         : "left of \(Money.format(summary.totalLimitCents, showCents: false))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                ProgressView(value: summary.progress)
                    .tint(summary.totalRemainingCents < 0 ? .red : .green)
            }

            if !spenders.isEmpty || summary.leftToAssignCents != nil {
                HStack(spacing: 8) {
                    ForEach(spenders, id: \.name) { spender in
                        StatTile(title: "\(spender.name) spent", value: spender.cents)
                    }
                    if let leftToAssign = summary.leftToAssignCents {
                        StatTile(title: "To assign", value: leftToAssign, warnIfNegative: true)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                ForEach(summary.closestToRunningOut(rows)) { row in
                    CategoryRow(row: row)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// A small labeled amount, used for who spent what in the tall and extra-large widgets.
private struct StatTile: View {
    let title: String
    let value: Int64
    var warnIfNegative = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(Money.format(value, showCents: false))
                .font(.callout.weight(.semibold).monospacedDigit())
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .foregroundStyle(warnIfNegative && value < 0 ? .red : .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.fill.secondary, in: RoundedRectangle(cornerRadius: 10))
    }
}

extension MonthSummary {
    /// Categories with a limit, closest to running out first.
    func closestToRunningOut(_ count: Int) -> [CategorySummary] {
        Array(categories
            .filter { $0.limitCents > 0 }
            .sorted { $0.progress > $1.progress }
            .prefix(count))
    }

    /// What the widget gallery shows. The tall size gets a fuller month so the preview
    /// isn't mostly empty; everything here is made up.
    static func gallerySample(for family: WidgetFamily) -> MonthSummary {
        guard family.isTallPortrait else { return .sample }
        var summary = MonthSummary.sample
        summary.categories += [
            CategorySummary(id: UUID(), name: "Household", emoji: "🧺", limitCents: 15_000, spentCents: 9_870),
            CategorySummary(id: UUID(), name: "Utilities", emoji: "💡", limitCents: 35_000, spentCents: 31_220),
            CategorySummary(id: UUID(), name: "Giving", emoji: "⛪️", limitCents: 40_000, spentCents: 20_000),
            CategorySummary(id: UUID(), name: "Clothing", emoji: "👕", limitCents: 10_000, spentCents: 2_499),
            CategorySummary(id: UUID(), name: "Gifts", emoji: "🎁", limitCents: 12_000, spentCents: 7_650),
        ]
        return summary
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
                                                   .systemExtraLarge, .systemExtraLargePortrait,
                                                   .accessoryCircular, .accessoryRectangular,
                                                   .accessoryInline]
    #else
    // Lock Screen sizes don't exist on the Mac. Extra large is a desktop size, and the
    // tall size comes with macOS 27 (the Mac app supports macOS 15).
    private static var families: [WidgetFamily] {
        [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge] + WidgetFamily.tallPortrait
    }
    #endif
}

extension WidgetFamily {
    /// The tall extra-large size (a full Home Screen page on iPhone, iOS 27; a tall card on
    /// the Mac desktop, macOS 27). False on a Mac before macOS 27.
    var isTallPortrait: Bool {
        #if os(iOS)
        return self == .systemExtraLargePortrait
        #else
        if #available(macOS 27, *) { return self == .systemExtraLargePortrait }
        return false
        #endif
    }

    #if os(macOS)
    /// The tall size, where this Mac offers it (macOS 27 and later).
    static var tallPortrait: [WidgetFamily] {
        if #available(macOS 27, *) { return [.systemExtraLargePortrait] }
        return []
    }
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

#if os(iOS)
#Preview("Budget Left, tall", as: .systemExtraLargePortrait) {
    BudgetWidget()
} timeline: {
    BudgetEntry(date: .now, summary: .gallerySample(for: .systemExtraLargePortrait))
}
#endif

#if os(macOS)
#Preview("Budget Left, extra large", as: .systemExtraLarge) {
    BudgetWidget()
} timeline: {
    BudgetEntry(date: .now, summary: .sample)
}
#endif
