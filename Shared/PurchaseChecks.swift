import CoreData
import Foundation

// MARK: - Purchase Check ("Can we buy this?")
//
// One spouse asks the other in Messages before a purchase over an amount they set; the
// other answers Yes or Not now on the bubble. The question and the answer are stored here
// so they sync to both iPhones (and the Mac) and show in the app.

/// A "Can we buy this?" question and its answer.
@objc(PurchaseCheck)
final class PurchaseCheck: NSManagedObject, Identifiable {
    @NSManaged var id: UUID?
    @NSManaged var amountCents: Int64
    /// What it is or where it's from ("New stroller", "Target").
    @NSManaged var item: String?
    @NSManaged var note: String?
    /// The category it would come out of.
    @NSManaged var categoryID: UUID?
    @NSManaged var askedBy: String?
    @NSManaged var askedAt: Date?
    /// A `PurchaseCheckStatus` raw value.
    @NSManaged var status: String?
    @NSManaged var answeredBy: String?
    @NSManaged var answeredAt: Date?
    /// The expense logged for it after a yes.
    @NSManaged var expenseID: UUID?
    @NSManaged var household: Household?

    static func request() -> NSFetchRequest<PurchaseCheck> { NSFetchRequest(entityName: "PurchaseCheck") }

    var checkStatus: PurchaseCheckStatus { PurchaseCheckStatus(rawValue: status ?? "") ?? .pending }
    var displayItem: String { item?.nilIfEmpty ?? "A purchase" }
    var isLogged: Bool { expenseID != nil }
}

enum PurchaseCheckStatus: String, CaseIterable, Sendable {
    case pending, yes, notNow

    var label: String {
        switch self {
        case .pending: "Waiting for an answer"
        case .yes: "Yes"
        case .notNow: "Not now"
        }
    }

    var systemImage: String {
        switch self {
        case .pending: "hourglass"
        case .yes: "checkmark.circle.fill"
        case .notNow: "hand.raised.fill"
        }
    }
}

extension Household {
    /// Whether Messages should suggest asking first for a purchase of this amount.
    func suggestsPurchaseCheck(forCents amountCents: Int64) -> Bool {
        isEnabled(.purchaseCheck) && amountCents > 0 && amountCents >= purchaseCheckCents
    }

    /// Every question, newest first, with copies of the same question shown once.
    var purchaseCheckList: [PurchaseCheck] {
        let all = ((purchaseChecks as? Set<PurchaseCheck>) ?? []).filter { !$0.isDeleted }
        return PurchaseChecks.unique(Array(all))
            .sorted { ($0.askedAt ?? .distantPast) > ($1.askedAt ?? .distantPast) }
    }
}

@MainActor
enum PurchaseChecks {
    /// Records a new question. The bubble that carries it is sent from Messages.
    @discardableResult
    static func ask(amountCents: Int64, item: String?, note: String?, category: BudgetCategory?,
                    household: Household, id: UUID = UUID()) throws -> PurchaseCheck {
        let check = BudgetStore.insert(PurchaseCheck.self, near: household, in: BudgetStore.context)
        check.id = id
        check.amountCents = amountCents
        check.item = item?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        check.note = note?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        check.categoryID = category?.id
        check.askedBy = AppConfig.spenderName.nilIfEmpty ?? "Someone"
        check.askedAt = .now
        check.status = PurchaseCheckStatus.pending.rawValue
        check.household = household
        try BudgetStore.save()
        return check
    }

    /// The question with this ID, if it has synced to this device.
    static func check(id: UUID, in household: Household) -> PurchaseCheck? {
        unique(copies(of: id, in: household)).first
    }

    /// Saves an answer. The bubble can arrive before iCloud brings the question over, so a
    /// missing question is recorded from what the bubble carries (`asked`); the copies
    /// are shown as one (see `unique`).
    @discardableResult
    static func answer(id: UUID, with status: PurchaseCheckStatus, household: Household,
                       asked: (amountCents: Int64, item: String?, categoryID: UUID?, askedBy: String?, askedAt: Date?))
        throws -> PurchaseCheck {
        let record: PurchaseCheck
        if let existing = check(id: id, in: household) {
            record = existing
        } else {
            record = BudgetStore.insert(PurchaseCheck.self, near: household, in: BudgetStore.context)
            record.id = id
            record.amountCents = asked.amountCents
            record.item = asked.item?.nilIfEmpty
            record.categoryID = asked.categoryID
            record.askedBy = asked.askedBy?.nilIfEmpty
            record.askedAt = asked.askedAt ?? .now
            record.household = household
        }
        record.status = status.rawValue
        record.answeredBy = AppConfig.spenderName.nilIfEmpty ?? "Someone"
        record.answeredAt = .now
        try BudgetStore.save()
        return record
    }

    /// Logs the purchase after a yes, and remembers which expense it became.
    @discardableResult
    static func logPurchase(_ check: PurchaseCheck, source: ExpenseSource) throws -> Expense? {
        guard let household = check.household, check.expenseID == nil else { return nil }
        let category = check.categoryID.flatMap(BudgetStore.category(id:))
            ?? BudgetStore.fallbackCategory(in: household)
        let expense = try BudgetStore.addExpense(amountCents: check.amountCents, category: category,
                                                 merchant: check.item, note: check.note,
                                                 source: source, household: household, save: false)
        for copy in copies(of: check.id, in: household) { copy.expenseID = expense.id }
        try BudgetStore.save()
        return expense
    }

    private static func copies(of id: UUID?, in household: Household) -> [PurchaseCheck] {
        guard let id else { return [] }
        let request = PurchaseCheck.request()
        request.predicate = NSPredicate(format: "household == %@ AND id == %@", household, id as CVarArg)
        return (try? BudgetStore.context.fetch(request)) ?? []
    }

    /// One record per question. When the asker's and the answerer's copies both exist,
    /// the answered one wins (the latest answer if both are), keeping the logged expense
    /// from either copy.
    nonisolated static func unique(_ checks: [PurchaseCheck]) -> [PurchaseCheck] {
        var best: [UUID: PurchaseCheck] = [:]
        var unidentified: [PurchaseCheck] = []
        for check in checks {
            guard let id = check.id else { unidentified.append(check); continue }
            if let current = best[id] {
                best[id] = preferred(check, current)
            } else {
                best[id] = check
            }
        }
        return Array(best.values) + unidentified
    }

    nonisolated static func preferred(_ a: PurchaseCheck, _ b: PurchaseCheck) -> PurchaseCheck {
        let aAnswered = a.checkStatus != .pending, bAnswered = b.checkStatus != .pending
        if aAnswered != bAnswered { return aAnswered ? a : b }
        if aAnswered, (a.answeredAt ?? .distantPast) != (b.answeredAt ?? .distantPast) {
            return (a.answeredAt ?? .distantPast) > (b.answeredAt ?? .distantPast) ? a : b
        }
        if a.isLogged != b.isLogged { return a.isLogged ? a : b }
        return (a.askedAt ?? .distantFuture) <= (b.askedAt ?? .distantFuture) ? a : b
    }
}
