import SwiftUI
import CoreData

// MARK: - Planning → Subscriptions

/// Charges that repeat, found in imported and logged expenses. Confirm the ones that are
/// subscriptions (Two Cents then tells you when their price goes up), add one to Recurring
/// Bills, or leave it out. Shared by the iPhone, iPad and Mac apps.
struct SubscriptionsView: View {
    @ObservedObject var household: Household
    @State private var subscriptions: [FoundSubscription] = []
    @State private var loaded = false

    private var tracked: [FoundSubscription] { subscriptions.filter(\.isTracked) }
    private var found: [FoundSubscription] { subscriptions.filter { $0.status == .new } }
    private var ignored: [FoundSubscription] { subscriptions.filter { $0.status == .ignored } }

    var body: some View {
        List {
            if loaded && subscriptions.isEmpty {
                ContentUnavailableView {
                    Label("No repeating charges yet", systemImage: BudgetFeature.subscriptions.systemImage)
                } description: {
                    Text("Import a few months of card transactions. Charges from the same merchant for the same amount every month, 3 months or year show up here.")
                }
            } else if loaded {
                Section {
                    LabeledContent("Your subscriptions", value: "\(Money.format(yearly(tracked))) a year")
                        .font(.headline)
                    if !found.isEmpty {
                        LabeledContent("Found, not looked at yet", value: "\(Money.format(yearly(found))) a year")
                    }
                } footer: {
                    Text("Confirm the ones that are subscriptions, and Two Cents tells you when one's price goes up. Both of you see the same list.")
                }
                if !found.isEmpty { rows("Found", found) }
                if !tracked.isEmpty { rows("Your Subscriptions", tracked) }
                if !ignored.isEmpty { rows("Not Subscriptions", ignored) }
            }
        }
        .readableContentWidth()
        .navigationTitle("Subscriptions")
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: .budgetDataChanged)) { _ in reload() }
    }

    private func rows(_ title: String, _ list: [FoundSubscription]) -> some View {
        Section(title) {
            ForEach(list) { sub in
                NavigationLink {
                    SubscriptionDetailView(household: household, subscription: sub)
                } label: {
                    SubscriptionRow(subscription: sub)
                }
            }
        }
    }

    private func yearly(_ list: [FoundSubscription]) -> Int64 { list.reduce(0) { $0 + $1.detected.yearlyCents } }

    private func reload() {
        subscriptions = SubscriptionFinder.subscriptions(in: household)
        loaded = true
    }
}

private struct SubscriptionRow: View {
    let subscription: FoundSubscription
    private var sub: DetectedSubscription { subscription.detected }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(sub.merchantName).font(.body.weight(.medium))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                if sub.hasRecentIncrease(), let increase = sub.priceIncreaseCents {
                    Label("Up \(Money.format(increase))", systemImage: "arrow.up.circle.fill")
                        .font(.caption.weight(.medium)).foregroundStyle(.orange)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Money.format(sub.amountCents)).monospacedDigit()
                Text("\(Money.format(sub.yearlyCents, showCents: false))/yr")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .opacity(subscription.status == .ignored ? 0.5 : 1)
    }

    private var subtitle: String {
        var parts = [sub.cadence.label]
        if subscription.status == .bill { parts.append("Recurring bill") }
        if subscription.status != .ignored {
            parts.append("next around \(sub.nextDate().formatted(.dateTime.month(.abbreviated).day()))")
        }
        return parts.joined(separator: " · ")
    }
}

struct SubscriptionDetailView: View {
    let household: Household
    let subscription: FoundSubscription
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    private var sub: DetectedSubscription { subscription.detected }
    private var canEdit: Bool { PersistenceController.shared.canEdit(household) }

    var body: some View {
        List {
            Section {
                LabeledContent(sub.cadence.label, value: Money.format(sub.amountCents))
                LabeledContent("A year", value: Money.format(sub.yearlyCents))
                if subscription.status != .ignored {
                    LabeledContent("Next charge around",
                                   value: sub.nextDate().formatted(.dateTime.month(.wide).day().year()))
                }
            } footer: {
                if sub.rawMerchant != sub.merchantName {
                    Text("Charged as \(sub.rawMerchant).")
                }
            }

            if let increase = sub.priceIncreaseCents, let previous = sub.previousAmountCents, let date = sub.priceChangedOn {
                Section {
                    Label {
                        Text("Went up from \(Money.format(previous)) to \(Money.format(sub.amountCents)) on \(date.formatted(.dateTime.month(.abbreviated).day())). That's \(Money.format(increase * sub.cadence.perYear)) more a year.")
                    } icon: {
                        Image(systemName: "arrow.up.circle.fill").foregroundStyle(.orange)
                    }
                }
            }

            if canEdit { actions }

            Section("Charges") {
                ForEach(sub.charges.reversed(), id: \.id) { charge in
                    LabeledContent(charge.date.formatted(date: .abbreviated, time: .omitted),
                                   value: Money.format(charge.amountCents))
                        .monospacedDigit()
                }
            }
        }
        .readableContentWidth()
        .navigationTitle(sub.merchantName)
        .alert("Couldn't save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    @ViewBuilder private var actions: some View {
        switch subscription.status {
        case .new:
            Section {
                Button("It's a Subscription") { run { try SubscriptionFinder.mark(sub, as: .confirmed, in: household) } }
                addBillButton
                Button("Not a Subscription", role: .destructive) {
                    run { try SubscriptionFinder.mark(sub, as: .ignored, in: household) }
                }
            } footer: {
                Text("A recurring bill is added to the budget on its due day. It isn't added in a month that already has this charge, so imports don't count it twice.")
            }
        case .confirmed:
            Section {
                addBillButton
                Button("Not a Subscription", role: .destructive) {
                    run { try SubscriptionFinder.mark(sub, as: .ignored, in: household) }
                }
            } footer: {
                Text("Two Cents tells you when this one's price goes up.")
            }
        case .bill:
            Section {
                if let billAmount = subscription.billAmountCents {
                    Button("Change the Bill from \(Money.format(billAmount)) to \(Money.format(sub.amountCents))") {
                        run { try SubscriptionFinder.updateBillAmount(subscription) }
                    }
                }
            } footer: {
                Text("This is one of your recurring bills. Change or remove it in Recurring Bills.")
            }
        case .ignored:
            Section {
                Button("It's a Subscription") { run { try SubscriptionFinder.mark(sub, as: .confirmed, in: household) } }
            } footer: {
                Text("You said this isn't a subscription, so it's left out of your totals.")
            }
        }
    }

    private var addBillButton: some View {
        Button("Add to Recurring Bills") { run { _ = try SubscriptionFinder.makeBill(from: sub, in: household) } }
    }

    private func run(_ action: () throws -> Void) {
        do {
            try action()
            NotificationCenter.default.post(name: .budgetDataChanged, object: nil)
            dismiss()
        } catch {
            BudgetStore.context.rollback()
            self.error = error.localizedDescription
        }
    }
}
