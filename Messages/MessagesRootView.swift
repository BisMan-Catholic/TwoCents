import SwiftUI
import Messages

struct MessagesRootView: View {
    @ObservedObject var model: MessagesModel

    var body: some View {
        Group {
            if model.household == nil {
                ContentUnavailableView {
                    Label("No budget yet", systemImage: "dollarsign.circle")
                } description: {
                    Text("Open the Two Cents app to create your budget or accept your spouse's invite.")
                }
            } else if let month = model.reviewMonth, let household = model.household, model.style != .compact {
                MonthReviewBubbleDetail(review: BudgetStore.monthReview(for: household, month: month), model: model)
            } else if let selected = model.selected, model.style != .compact {
                if selected.kind == .purchaseCheck {
                    PurchaseCheckDetailView(payload: selected, model: model)
                } else {
                    BubbleDetailView(payload: selected, model: model)
                }
            } else if model.style == .compact {
                CompactView(model: model)
            } else {
                QuickAddView(model: model)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .budgetDataChanged)) { _ in model.reload() }
    }
}

/// The small panel under the keyboard: what's left, plus two big buttons.
private struct CompactView: View {
    @ObservedObject var model: MessagesModel

    var body: some View {
        VStack(spacing: 12) {
            if let summary = model.summary {
                HStack {
                    VStack(alignment: .leading) {
                        Text("Left this month").font(.caption).foregroundStyle(.secondary)
                        Text(Money.format(summary.totalRemainingCents, showCents: false))
                            .font(.title.bold())
                            .foregroundStyle(summary.totalRemainingCents < 0 ? .red : .primary)
                    }
                    Spacer()
                    Gauge(value: summary.progress) { EmptyView() }
                        .gaugeStyle(.accessoryCircularCapacity)
                        .tint(summary.totalRemainingCents < 0 ? .red : .accentColor)
                }
            }
            HStack(spacing: 12) {
                Button { model.selected = nil; model.asking = false; model.expand() } label: {
                    Label("Log Expense", systemImage: "plus.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button { model.shareSummary() } label: {
                    Label("Share Summary", systemImage: "chart.pie.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            if model.household?.isEnabled(.purchaseCheck) == true {
                Button { model.selected = nil; model.asking = true; model.expand() } label: {
                    Label("Can We Buy This?", systemImage: BudgetFeature.purchaseCheck.systemImage)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
    }
}

/// The expanded form for logging an expense.
private struct QuickAddView: View {
    @ObservedObject var model: MessagesModel
    @State private var amountText = ""
    @State private var merchant = ""
    @State private var note = ""
    @State private var categoryID: UUID?
    @State private var pickedByHand = false
    @State private var error: String?
    @FocusState private var amountFocused: Bool

    private var categories: [BudgetCategory] { model.household?.activeCategories ?? [] }
    private var cents: Int64? { Money.cents(from: amountText) }
    private var category: BudgetCategory? { categoryID.flatMap { id in categories.first { $0.id == id } } }
    private var checkOn: Bool { model.household?.isEnabled(.purchaseCheck) == true }
    /// Ask first when they opened the form to ask, or the amount is at or over the
    /// Purchase Check amount.
    private var suggestsAsking: Bool {
        model.asking || (cents.map { model.household?.suggestsPurchaseCheck(forCents: $0) == true } ?? false)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if model.asking {
                    Text("Can we buy this?").font(.headline)
                }
                TextField(Money.format(0), text: $amountText)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .focused($amountFocused)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                    ForEach(categories) { item in
                        let isSelected = item.id == categoryID
                        Button {
                            categoryID = item.id
                            pickedByHand = true
                        } label: {
                            VStack(spacing: 2) {
                                Text(item.displayEmoji).font(.title2)
                                Text(item.displayName).font(.caption).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(isSelected ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12)
                                .stroke(isSelected ? Color.accentColor : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.displayName)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }

                TextField(model.asking ? "What is it? (optional)" : "Where? (optional)", text: $merchant)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: merchant) { _, value in
                        guard !pickedByHand,
                              let suggestion = BudgetStore.suggestedCategory(forMerchant: value, in: model.household)
                        else { return }
                        categoryID = suggestion.id
                    }
                TextField("Note (optional)", text: $note)
                    .textFieldStyle(.roundedBorder)

                if checkOn && suggestsAsking {
                    Button(action: ask) {
                        Text("Ask: Can We Buy This?").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(cents == nil || category == nil)
                    Button(action: log) {
                        Text("Log Without Asking").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(cents == nil || category == nil)
                    if !model.asking, let household = model.household, household.purchaseCheckCents > 0 {
                        Text("You ask each other first for \(Money.format(household.purchaseCheckCents, showCents: false)) or more.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    Button(action: log) {
                        Text("Log & Share").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(cents == nil || category == nil)
                    if checkOn {
                        Button(action: ask) {
                            Text("Ask First").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(cents == nil || category == nil)
                    }
                }

                if model.isGroupChat {
                    Text("Everyone in this chat sees the bubble, so it leaves out what's left in your budget.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            }
            .padding()
        }
        .onAppear { amountFocused = true }
    }

    private func log() {
        guard let cents, let category else { return }
        do {
            try model.logAndShare(amountCents: cents, category: category, merchant: merchant, note: note)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func ask() {
        guard let cents, let category else { return }
        do {
            try model.askFirst(amountCents: cents, category: category, item: merchant, note: note)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Shown when someone taps a "Can we buy this?" bubble: Yes and Not now for the spouse
/// who was asked, and Log It once it's a yes.
private struct PurchaseCheckDetailView: View {
    let payload: BubblePayload
    @ObservedObject var model: MessagesModel
    @State private var error: String?

    var body: some View {
        let current = livePayload
        ScrollView {
            VStack(spacing: 16) {
                BubbleCard(payload: current, summary: model.summary)
                    .frame(maxWidth: 360)
                if let note = model.selectedCheck?.note {
                    Text(note).font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: 360, alignment: .leading)
                }
                switch current.checkStatus {
                case .pending:
                    if model.selectedIsFromMe {
                        Label("Waiting for your spouse to answer.", systemImage: "hourglass")
                            .foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 12) {
                            Button { answer(.yes) } label: {
                                Label("Yes", systemImage: "checkmark").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            Button { answer(.notNow) } label: {
                                Label("Not Now", systemImage: "hand.raised").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                        .controlSize(.large)
                    }
                case .yes:
                    if model.selectedCheck?.isLogged == true {
                        Label("Logged", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                    } else {
                        Button {
                            do { try model.logApproved() } catch { self.error = error.localizedDescription }
                        } label: {
                            Text("Log It").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                case .notNow:
                    EmptyView()
                }
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                Button("Done") { model.selected = nil }
                    .buttonStyle(.bordered)
            }
            .padding()
        }
    }

    private func answer(_ status: PurchaseCheckStatus) {
        do { try model.answer(status) } catch { self.error = error.localizedDescription }
    }

    /// The bubble's answer, or the synced one if it came in through iCloud first, with the
    /// category's current remaining amount.
    private var livePayload: BubblePayload {
        var copy = payload
        if let check = model.selectedCheck, copy.checkStatus == .pending, check.checkStatus != .pending {
            copy.checkStatus = check.checkStatus
            copy.answeredBy = check.answeredBy
        }
        if let row = model.summary?.categories.first(where: { $0.name == payload.categoryName }) {
            copy.remainingCents = row.remainingCents
            copy.limitCents = row.limitCents
        }
        return copy
    }
}

/// Shown when someone taps a bubble: the bubble's numbers, refreshed from the live budget.
private struct BubbleDetailView: View {
    let payload: BubblePayload
    @ObservedObject var model: MessagesModel

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                BubbleCard(payload: livePayload, summary: model.summary)
                    .frame(maxWidth: 360)
                if let summary = model.summary {
                    VStack(spacing: 8) {
                        ForEach(summary.categories) { row in
                            HStack {
                                Text("\(row.emoji) \(row.name)")
                                Spacer()
                                Text(row.limitCents > 0
                                     ? "\(Money.format(row.remainingCents, showCents: false)) left"
                                     : Money.format(row.spentCents, showCents: false))
                                    .foregroundStyle(row.isOver ? .red : .secondary)
                                    .monospacedDigit()
                            }
                            .font(.subheadline)
                        }
                    }
                    .padding()
                    .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 16))
                }
                Button("Log Another Expense") { model.selected = nil }
                    .buttonStyle(.borderedProminent)
            }
            .padding()
        }
    }

    /// Uses the synced category's current remaining amount when it's available.
    private var livePayload: BubblePayload {
        guard payload.kind == .expense,
              let row = model.summary?.categories.first(where: { $0.name == payload.categoryName }) else {
            return payload
        }
        var copy = payload
        copy.remainingCents = row.remainingCents
        copy.limitCents = row.limitCents
        if let summary = model.summary {
            copy.overallRemainingCents = summary.totalRemainingCents
            copy.overallLimitCents = summary.totalLimitCents
        }
        return copy
    }
}

/// Shown when someone taps a month-end review bubble: the review, from the live budget.
private struct MonthReviewBubbleDetail: View {
    let review: MonthReview
    @ObservedObject var model: MessagesModel

    var body: some View {
        List {
            Section { MonthReviewCard(review: review).padding(.vertical, 4) }
            MonthReviewSections(review: review)
            Section {
                Button("Log an Expense") { model.reviewMonth = nil }
            }
        }
    }
}

/// The picture inside the message bubble.
struct BubbleCard: View {
    let payload: BubblePayload
    let summary: MonthSummary?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Messages draws the app icon over the top-left corner, so the header stays on the right.
            HStack {
                Spacer()
                Text(Date.now.formatted(.dateTime.month(.wide))).font(.caption).foregroundStyle(.secondary)
            }
            switch payload.kind {
            case .expense:
                HStack(alignment: .firstTextBaseline) {
                    Text(payload.emoji).font(.largeTitle)
                    VStack(alignment: .leading) {
                        Text(Money.format(payload.amountCents)).font(.title.bold())
                        Text(payload.categoryName).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                meter(remaining: payload.remainingCents, limit: payload.limitCents,
                      label: payload.categoryName)
                if let overall = payload.overallRemainingCents, let overallLimit = payload.overallLimitCents,
                   overallLimit > 0 {
                    Divider().padding(.vertical, 2)
                    HStack(alignment: .firstTextBaseline) {
                        Text("Whole budget").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(overall >= 0
                             ? "\(Money.format(overall, showCents: false)) left"
                             : "\(Money.format(-overall, showCents: false)) over")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(overall < 0 ? .red : .primary)
                    }
                    meter(remaining: overall, limit: overallLimit, label: "Budget")
                }
            case .summary:
                Text(Money.format(payload.remainingCents, showCents: false))
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                Text("left this month").font(.subheadline).foregroundStyle(.secondary)
                meter(remaining: payload.remainingCents, limit: payload.limitCents, label: "Budget")
            case .purchaseCheck:
                Text("Can we buy this?").font(.headline)
                HStack(alignment: .firstTextBaseline) {
                    Text(payload.emoji).font(.largeTitle)
                    VStack(alignment: .leading) {
                        Text(Money.format(payload.amountCents)).font(.title.bold())
                        Text([payload.merchant, payload.categoryName.nilIfEmpty].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                meter(remaining: payload.remainingCents, limit: payload.limitCents,
                      label: payload.categoryName)
                Divider().padding(.vertical, 2)
                HStack {
                    Image(systemName: payload.checkStatus.systemImage)
                    Text(statusLine).font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(payload.checkStatus == .yes ? Color.green
                                 : payload.checkStatus == .notNow ? Color.orange : Color.secondary)
            }
        }
        .padding(16)
        .frame(width: 300)
        .background(Color(.systemBackground))
    }

    private var statusLine: String {
        switch payload.checkStatus {
        case .pending:
            payload.spender.isEmpty ? "Waiting for an answer" : "Asked by \(payload.spender)"
        case .yes, .notNow:
            [payload.checkStatus.label, payload.answeredBy.map { "from \($0)" }].compactMap { $0 }.joined(separator: " ")
        }
    }

    @ViewBuilder
    private func meter(remaining: Int64, limit: Int64, label: String) -> some View {
        if limit > 0 {
            let spent = limit - remaining
            let fraction = min(max(Double(spent) / Double(limit), 0), 1)
            // Drawn by hand: ProgressView doesn't render into the bubble's image.
            Capsule()
                .fill(Color.secondary.opacity(0.2))
                .frame(height: 6)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(remaining < 0 ? Color.red : (fraction > 0.85 ? Color.orange : Color.green))
                            .frame(width: max(proxy.size.width * fraction, fraction > 0 ? 6 : 0))
                    }
                }
            Text(remaining >= 0
                 ? "\(Money.format(remaining, showCents: false)) left of \(Money.format(limit, showCents: false))"
                 : "\(Money.format(-remaining, showCents: false)) over \(label.lowercased()) budget")
                .font(.caption)
                .foregroundStyle(remaining < 0 ? .red : .secondary)
        }
    }
}
