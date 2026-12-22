import SwiftUI
import Charts
import CoreData

/// Spending for a day, week, month, quarter, half year or year: a chart split into days,
/// weeks or months, totals by category with the change from the period before, giving,
/// and CSV / PDF export.
struct ReportsView: View {
    let household: Household
    @AppStorage("reportsPeriod") private var period: ReportPeriod = .year
    /// A date inside the period on screen. Today until Previous or Next moves it.
    @State private var anchor = Date.now

    var body: some View {
        let interval = period.interval(containing: anchor)
        PeriodReport(household: household, period: $period, interval: interval)
            .id("\(period.rawValue)-\(interval.start.timeIntervalSinceReferenceDate)")
            .navigationTitle("Reports")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 12) {
                        Button { anchor = period.moving(anchor, by: -1) } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel("Previous \(period.noun)")
                        Text(period.title(for: interval)).font(.headline).monospacedDigit().lineLimit(1)
                        Button { anchor = period.moving(anchor, by: 1) } label: { Image(systemName: "chevron.right") }
                            .accessibilityLabel("Next \(period.noun)")
                            .disabled(!period.hasNext(after: interval))
                    }
                }
            }
            .onAppear {
                // Screenshots always show the year, whatever was picked last on that device.
                if ScreenshotMode.isActive { period = .year; anchor = .now }
            }
    }
}

@MainActor
struct ReportData {
    struct Bucket: Identifiable {
        let start: Date
        let spent: Int64
        let income: Int64
        var id: Date { start }
    }
    struct CategoryTotal: Identifiable {
        let id: String
        let name: String
        let emoji: String
        let total: Int64
        /// Spending in the comparison's current window (the whole period once it's over).
        let thisWindow: Int64
        /// Spending in the same stretch of the period before.
        let lastWindow: Int64
        let isGiving: Bool
    }

    let period: ReportPeriod
    let interval: DateInterval
    let title: String
    let comparison: ReportPeriod.Comparison
    /// The chart's bars. Empty for a single day.
    let buckets: [Bucket]
    let categories: [CategoryTotal]
    /// Expenses in the period, without the period before.
    let expenses: [Expense]
    let totalSpent: Int64
    let totalIncome: Int64
    let averageBucket: Int64
    let givingTotal: Int64
    /// Period totals by card, biggest first. Expenses without a card are left out.
    let byCard: [(card: String, total: Int64)]

    /// The income line goes on month bars only; on days and weeks paychecks are spikes.
    var showsIncomeLine: Bool { totalIncome > 0 && period.bucketUnit == .month }

    /// `expenses` may include the period before (for the arrows); `incomes` may too.
    init(period: ReportPeriod, interval: DateInterval, expenses: [Expense], incomes: [Income],
         calendar: Calendar = .current, now: Date = .now) {
        self.period = period
        self.interval = interval
        title = period.title(for: interval, now: now, calendar: calendar)
        let comparison = period.comparison(for: interval, now: now, calendar: calendar)
        self.comparison = comparison

        func inside(_ date: Date?, _ range: DateInterval) -> Bool {
            guard let date else { return false }
            return date >= range.start && date < range.end
        }
        let current = expenses.filter { inside($0.date, interval) }
        let currentIncome = incomes.filter { inside($0.date, interval) }
        self.expenses = current
        totalSpent = current.reduce(0) { $0 + $1.amountCents }
        totalIncome = currentIncome.reduce(0) { $0 + $1.amountCents }

        let spent = period.bucketTotals(current.compactMap { e in e.date.map { (date: $0, cents: e.amountCents) } },
                                        in: interval, calendar: calendar)
        let earned = period.bucketTotals(currentIncome.compactMap { i in i.date.map { (date: $0, cents: i.amountCents) } },
                                         in: interval, calendar: calendar)
        buckets = zip(spent, earned).map { Bucket(start: $0.start, spent: $0.cents, income: $1.cents) }
        averageBucket = ReportPeriod.average(of: spent, now: now)

        struct Totals { var name: String; var emoji: String; var total: Int64 = 0; var this: Int64 = 0; var last: Int64 = 0; var giving = false }
        var totals: [String: Totals] = [:]
        var giving: Int64 = 0
        for expense in expenses {
            let inPeriod = inside(expense.date, interval)
            let inThis = inside(expense.date, comparison.current)
            let inLast = inside(expense.date, comparison.previous)
            guard inPeriod || inLast else { continue }
            let key = expense.category?.id?.uuidString ?? "uncategorized"
            var row = totals[key] ?? Totals(name: expense.category?.displayName ?? "Uncategorized",
                                            emoji: expense.category?.displayEmoji ?? "❔",
                                            giving: expense.category?.isGiving ?? false)
            if inPeriod {
                row.total += expense.amountCents
                if row.giving { giving += expense.amountCents }
            }
            if inThis { row.this += expense.amountCents }
            if inLast { row.last += expense.amountCents }
            totals[key] = row
        }
        // Categories only spent in the period before don't get a row.
        categories = totals.filter { $0.value.total != 0 }.map { key, row in
            CategoryTotal(id: key, name: row.name, emoji: row.emoji, total: row.total,
                          thisWindow: row.this, lastWindow: row.last, isGiving: row.giving)
        }
        .sorted { $0.total > $1.total }
        givingTotal = giving
        byCard = Dictionary(grouping: current.filter { $0.paymentCard != nil }, by: { $0.paymentCard! })
            .map { (card: $0.key, total: $0.value.reduce(0) { $0 + $1.amountCents }) }
            .sorted { $0.total > $1.total }
    }

    /// The chart's x range: from the first bar's start to the end of the last bar.
    var chartDomain: ClosedRange<Date> {
        guard let first = buckets.first?.start, let last = buckets.last?.start, let unit = period.bucketUnit,
              let end = Calendar.current.dateInterval(of: unit, for: last)?.end
        else { return interval.start...interval.end }
        return first...end
    }

    // MARK: Export

    func csv() -> String {
        func field(_ value: String) -> String {
            value.contains(where: { ",\"\n".contains($0) }) ? "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\"" : value
        }
        let dateFormat = Date.ISO8601FormatStyle().year().month().day()
        var lines = ["Date,Merchant,Category,Amount,Person,Card,Tags,Note"]
        for e in expenses.sorted(by: { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }) {
            lines.append([
                e.date.map { $0.formatted(dateFormat) } ?? "",
                field(e.merchantName ?? ""),
                field(e.category?.displayName ?? "Uncategorized"),
                Money.plain(e.amountCents),
                field(e.spenderName ?? ""),
                field(e.paymentCard ?? ""),
                field(e.tagList.joined(separator: " ")),
                field(e.note ?? ""),
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func writeCSV(householdName: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(householdName) \(title) Expenses.csv".replacingOccurrences(of: "/", with: "-"))
        try csv().write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @MainActor
    func writePDF(householdName: String) -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(householdName) \(title) Report.pdf".replacingOccurrences(of: "/", with: "-"))
        let renderer = ImageRenderer(content: PrintableReport(data: self, householdName: householdName))
        renderer.proposedSize = ProposedViewSize(width: 612, height: nil) // US Letter width in points
        var ok = false
        renderer.render { size, draw in
            var box = CGRect(x: 0, y: 0, width: 612, height: max(size.height, 792))
            guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            context.beginPDFPage(nil)
            context.translateBy(x: 0, y: box.height - size.height)
            draw(context)
            context.endPDFPage()
            context.closePDF()
            ok = true
        }
        return ok ? url : nil
    }
}

private struct PeriodReport: View {
    let household: Household
    @Binding var period: ReportPeriod
    let interval: DateInterval
    /// This period's expenses and the period before's (for the arrows).
    @FetchRequest private var expenses: FetchedResults<Expense>
    @FetchRequest private var incomes: FetchedResults<Income>
    @State private var csvURL: URL?
    @State private var pdfURL: URL?

    init(household: Household, period: Binding<ReportPeriod>, interval: DateInterval) {
        self.household = household
        _period = period
        self.interval = interval
        let previousStart = period.wrappedValue.comparison(for: interval).previous.start
        _expenses = FetchRequest(sortDescriptors: [NSSortDescriptor(key: "date", ascending: true)],
                                 predicate: NSPredicate(format: "household == %@ AND excludeFromBudget == NO AND date >= %@ AND date < %@",
                                                        household, previousStart as NSDate, interval.end as NSDate))
        _incomes = FetchRequest(sortDescriptors: [],
                                predicate: NSPredicate(format: "household == %@ AND date >= %@ AND date < %@",
                                                       household, interval.start as NSDate, interval.end as NSDate))
    }

    var body: some View {
        let data = ReportData(period: period, interval: interval, expenses: Array(expenses), incomes: Array(incomes))
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Period", selection: $period) {
                        ForEach(ReportPeriod.allCases) { option in
                            Text(option.shortLabel).accessibilityLabel(option.name).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading) {
                            Text(period.heading("Spent", for: interval)).font(.subheadline).foregroundStyle(.secondary)
                            Text(Money.format(data.totalSpent, showCents: false))
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            if let averageLabel = period.averageLabel {
                                Text(averageLabel).font(.caption).foregroundStyle(.secondary)
                                Text(Money.format(data.averageBucket, showCents: false)).font(.headline).monospacedDigit()
                            } else {
                                Text("Expenses").font(.caption).foregroundStyle(.secondary)
                                Text(data.expenses.count.formatted()).font(.headline).monospacedDigit()
                            }
                        }
                    }
                    if !data.buckets.isEmpty {
                        PeriodChart(data: data).frame(height: 200)
                    }
                }
                .padding(.vertical, 6)
            }

            if data.givingTotal > 0 {
                Section {
                    LabeledContent {
                        Text(Money.format(data.givingTotal)).monospacedDigit()
                    } label: {
                        Label(period.heading("Given", for: interval), systemImage: "heart.fill").foregroundStyle(.pink)
                    }
                    if data.totalIncome > 0 {
                        Text("\((Double(data.givingTotal) / Double(data.totalIncome) * 100).formatted(.number.precision(.fractionLength(1))))% of logged income")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Spending in categories marked Giving. Keep your receipts for tax time.")
                }
            }

            Section {
                if data.categories.isEmpty {
                    Text("No spending \(period == .day ? "on" : "in") \(data.title).").foregroundStyle(.secondary)
                }
                ForEach(data.categories) { row in
                    HStack {
                        Text(row.emoji)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name)
                            ChangeText(this: row.thisWindow, last: row.lastWindow, period: period)
                        }
                        Spacer()
                        Text(Money.format(row.total, showCents: false)).monospacedDigit()
                    }
                }
            } header: {
                Text("By Category")
            } footer: {
                Text(changeFooter(data))
            }

            if !data.byCard.isEmpty {
                Section("By Card") {
                    ForEach(data.byCard, id: \.card) { row in
                        LabeledContent {
                            Text(Money.format(row.total, showCents: false)).monospacedDigit()
                        } label: {
                            Label(row.card, systemImage: "creditcard")
                        }
                    }
                }
            }

            Section("Export") {
                if let csvURL {
                    ShareLink(item: csvURL) { Label("Expenses (CSV)", systemImage: "tablecells") }
                }
                if let pdfURL {
                    ShareLink(item: pdfURL) { Label("\(period.name) Summary (PDF)", systemImage: "doc.richtext") }
                }
            }
        }
        .readableContentWidth(820)
        .task(id: expenses.count) {
            csvURL = try? data.writeCSV(householdName: household.displayName)
            pdfURL = data.writePDF(householdName: household.displayName)
        }
    }

    private func changeFooter(_ data: ReportData) -> String {
        if data.comparison.isPartial {
            return "Arrows compare this \(period.noun) so far with the same days of the \(period.noun) before."
        }
        return "Arrows compare \(data.title) with the \(period.noun) before."
    }
}

private struct ChangeText: View {
    let this: Int64
    let last: Int64
    let period: ReportPeriod

    var body: some View {
        if last == 0 && this == 0 {
            EmptyView()
        } else if last == 0 {
            Text("New since \(period.previousPhrase)").font(.caption).foregroundStyle(.secondary)
        } else {
            let change = Double(this - last) / Double(last)
            HStack(spacing: 2) {
                Image(systemName: change > 0 ? "arrow.up.right" : "arrow.down.right")
                Text("\(abs(change).formatted(.percent.precision(.fractionLength(0)))) vs \(period.previousPhrase)")
            }
            .font(.caption)
            .foregroundStyle(change > 0.1 ? Color.orange : Color.secondary)
        }
    }
}

/// Bars for each day, week or month of the period, with income as a line on month bars.
private struct PeriodChart: View {
    let data: ReportData

    var body: some View {
        let unit = data.period.bucketUnit ?? .month
        Chart {
            ForEach(data.buckets) { bucket in
                BarMark(x: .value("Date", bucket.start, unit: unit),
                        y: .value("Spent", Double(bucket.spent) / 100))
                    .foregroundStyle(Color.accentColor)
            }
            if data.showsIncomeLine {
                ForEach(data.buckets) { bucket in
                    LineMark(x: .value("Date", bucket.start, unit: unit),
                             y: .value("Income", Double(bucket.income) / 100))
                        .foregroundStyle(.green)
                        .interpolationMethod(.monotone)
                        .symbol(.circle)
                }
            }
        }
        .chartXScale(domain: data.chartDomain)
        .chartXAxis {
            AxisMarks(values: .stride(by: axisStride.component, count: axisStride.count)) { _ in
                AxisValueLabel(format: axisFormat)
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Double.self) { Text(Money.format(Money.cents(from: v), showCents: false)) }
                }
            }
        }
        .accessibilityLabel("Spending by \(barName)\(data.showsIncomeLine ? " with income" : "")")
    }

    private var axisStride: (component: Calendar.Component, count: Int) {
        switch data.period {
        case .day, .week: (.day, 1)
        case .month: (.day, 7)
        case .quarter, .halfYear, .year: (.month, 1)
        }
    }

    private var axisFormat: Date.FormatStyle {
        switch data.period {
        case .day, .week: .dateTime.weekday(.narrow)
        case .month: .dateTime.day()
        case .quarter, .halfYear: .dateTime.month(.abbreviated)
        case .year: .dateTime.month(.narrow)
        }
    }

    private var barName: String {
        switch data.period.bucketUnit {
        case .day: "day"
        case .weekOfYear: "week"
        default: "month"
        }
    }
}

/// The page rendered into the PDF export.
private struct PrintableReport: View {
    let data: ReportData
    let householdName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("\(householdName) · \(data.title)").font(.title.bold())
            HStack(spacing: 32) {
                stat("Spent", data.totalSpent)
                if let averageLabel = data.period.averageLabel { stat(averageLabel, data.averageBucket) }
                if data.totalIncome > 0 { stat("Income", data.totalIncome) }
                if data.givingTotal > 0 { stat("Given", data.givingTotal) }
            }
            if !data.buckets.isEmpty { PeriodChart(data: data).frame(height: 220) }
            Text("By category").font(.headline)
            ForEach(data.categories) { row in
                HStack {
                    Text("\(row.emoji) \(row.name)")
                    Spacer()
                    Text(Money.format(row.total)).monospacedDigit()
                }
                .font(.callout)
                Divider()
            }
            Text("Made with Two Cents").font(.caption).foregroundStyle(.secondary)
        }
        .padding(40)
        .frame(width: 612, alignment: .leading)
        .foregroundStyle(.black)
        .background(.white)
        .environment(\.colorScheme, .light)
    }

    private func stat(_ title: String, _ cents: Int64) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.gray)
            Text(Money.format(cents, showCents: false)).font(.title3.bold())
        }
    }
}
