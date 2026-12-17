import SwiftUI
import CoreData

// Purchase Check ("Can we buy this?"): the questions you've asked each other in Messages
// and their answers, and the amount that suggests asking first. Shared by the iPhone,
// iPad and Mac apps.

struct PurchaseChecksView: View {
    @ObservedObject var household: Household
    @FetchRequest private var all: FetchedResults<PurchaseCheck>
    @State private var amountText = ""
    @State private var error: String?
    private var canEdit: Bool { PersistenceController.shared.canEdit(household) }

    init(household: Household) {
        self.household = household
        _all = FetchRequest(sortDescriptors: [NSSortDescriptor(key: "askedAt", ascending: false)],
                            predicate: NSPredicate(format: "household == %@", household))
    }

    var body: some View {
        let checks = PurchaseChecks.unique(Array(all))
            .sorted { ($0.askedAt ?? .distantPast) > ($1.askedAt ?? .distantPast) }
        let waiting = checks.filter { $0.checkStatus == .pending }
        let answered = checks.filter { $0.checkStatus != .pending }
        Form {
            Section {
                TextField("Any amount", text: $amountText)
                    .decimalKeyboard()
                    .onSubmit(saveAmount)
                    .disabled(!canEdit)
            } header: {
                Text("Ask first for purchases of")
            } footer: {
                Text("In Messages, Two Cents suggests asking \"Can we buy this?\" for anything this much or more. Leave it empty to offer it for every purchase. You can always log without asking.")
            }
            Section("Waiting for an answer") {
                if waiting.isEmpty { Text("Nothing waiting.").foregroundStyle(.secondary) }
                ForEach(waiting) { PurchaseCheckRow(check: $0, error: $error) }
            }
            if !answered.isEmpty {
                Section("Answered") {
                    ForEach(answered) { PurchaseCheckRow(check: $0, error: $error) }
                }
            }
            if let error {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
        }
        .readableContentWidth()
        .navigationTitle("Purchase Checks")
        .onAppear {
            amountText = household.purchaseCheckCents > 0 ? Money.plain(household.purchaseCheckCents) : ""
        }
        .onDisappear(perform: saveAmount)
    }

    private func saveAmount() {
        let cents = Money.cents(from: amountText) ?? 0
        guard canEdit, cents != household.purchaseCheckCents else { return }
        household.purchaseCheckCents = cents
        do { try BudgetStore.save() } catch { self.error = error.localizedDescription }
    }
}

struct PurchaseCheckRow: View {
    @ObservedObject var check: PurchaseCheck
    @Binding var error: String?

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: check.checkStatus.systemImage)
                .foregroundStyle(check.checkStatus == .yes ? Color.green
                                 : check.checkStatus == .notNow ? Color.orange : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(check.displayItem)
                Text(detail).font(.caption).foregroundStyle(.secondary)
                if let note = check.note {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(Money.format(check.amountCents)).monospacedDigit()
                if check.checkStatus == .yes && !check.isLogged {
                    Button("Log It") {
                        do { try PurchaseChecks.logPurchase(check, source: .app) } catch {
                            self.error = error.localizedDescription
                        }
                    }
                    .buttonStyle(.borderless)
                    .font(.caption.weight(.semibold))
                } else if check.isLogged {
                    Text("Logged").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var detail: String {
        let asked = [check.askedBy.map { "Asked by \($0)" },
                     check.askedAt?.formatted(date: .abbreviated, time: .shortened)]
            .compactMap { $0 }.joined(separator: ", ")
        switch check.checkStatus {
        case .pending:
            return asked
        case .yes, .notNow:
            let answer = [check.checkStatus.label, check.answeredBy.map { "from \($0)" }]
                .compactMap { $0 }.joined(separator: " ")
            return "\(answer) · \(asked)"
        }
    }
}

/// On the Budget screen: questions waiting for an answer, and answers from the last few days.
struct PurchaseChecksSection: View {
    @ObservedObject var household: Household
    @FetchRequest private var all: FetchedResults<PurchaseCheck>
    @State private var error: String?

    init(household: Household) {
        self.household = household
        let since = Date.now.addingTimeInterval(-3 * 24 * 3600)
        _all = FetchRequest(sortDescriptors: [NSSortDescriptor(key: "askedAt", ascending: false)],
                            predicate: NSPredicate(format: "household == %@ AND (status == %@ OR askedAt >= %@)",
                                                   household, PurchaseCheckStatus.pending.rawValue, since as NSDate))
    }

    var body: some View {
        let checks = PurchaseChecks.unique(Array(all))
            .sorted { ($0.askedAt ?? .distantPast) > ($1.askedAt ?? .distantPast) }
        if !checks.isEmpty {
            Section {
                ForEach(checks.prefix(3)) { PurchaseCheckRow(check: $0, error: $error) }
                NavigationLink("All Purchase Checks") { PurchaseChecksView(household: household) }
            } header: {
                Text("Can We Buy This?")
            }
        }
    }
}
