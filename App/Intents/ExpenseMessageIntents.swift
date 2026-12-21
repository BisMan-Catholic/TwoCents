import AppIntents
import Foundation

// MARK: - Expense message text

/// The text of an expense as a message, matching what the expense bubble in the
/// iMessage app shows. Shortcuts' Send Message action sends it: iOS doesn't let an app
/// send a text on its own, so the shortcut does the sending.
enum ExpenseMessage {
    @MainActor
    static func text(for expense: Expense) -> String {
        let date = expense.date ?? .now
        let category = expense.category
        let emoji = category?.displayEmoji ?? "💵"
        var lines = ["\(emoji) \(Money.format(expense.amountCents)) · \(category?.displayName ?? expense.title)"]

        var details = [expense.merchantName, expense.spenderName?.nilIfEmpty].compactMap { $0 }
        if !Calendar.current.isDateInToday(date) {
            details.append(date.formatted(.dateTime.month(.abbreviated).day()))
        }
        if !details.isEmpty { lines.append(details.joined(separator: " · ")) }

        if expense.excludeFromBudget {
            lines.append("Not counted in the budget")
        } else {
            var left: [String] = []
            if let category {
                let remaining = BudgetStore.remaining(in: category, month: date)
                left.append(remaining >= 0
                    ? "\(Money.format(remaining, showCents: false)) left in \(category.displayName)"
                    : "\(Money.format(-remaining, showCents: false)) over in \(category.displayName)")
            }
            if let household = expense.household {
                let overall = BudgetStore.summary(for: household, month: date).totalRemainingCents
                left.append(overall >= 0
                    ? "\(Money.format(overall, showCents: false)) left overall"
                    : "\(Money.format(-overall, showCents: false)) over overall")
            }
            if !left.isEmpty { lines.append(left.joined(separator: " · ")) }
        }
        return lines.joined(separator: "\n")
    }

    /// The most recently logged expense in the current budget.
    @MainActor
    static func latestExpense() -> Expense? {
        guard let household = BudgetStore.currentHousehold() else { return nil }
        let request = Expense.request()
        request.predicate = NSPredicate(format: "household == %@", household)
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
        request.fetchLimit = 1
        return try? BudgetStore.context.fetch(request).first
    }

    @MainActor
    static func recentExpenses(limit: Int = 25) -> [Expense] {
        guard let household = BudgetStore.currentHousehold() else { return [] }
        let request = Expense.request()
        request.predicate = NSPredicate(format: "household == %@", household)
        request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false),
                                   NSSortDescriptor(key: "createdAt", ascending: false)]
        request.fetchLimit = limit
        return (try? BudgetStore.context.fetch(request)) ?? []
    }
}

// MARK: - Expense entity

struct ExpenseEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Expense"
    static let defaultQuery = ExpenseQuery()

    let id: UUID
    let title: String
    let subtitle: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)")
    }

    @MainActor
    init?(_ expense: Expense) {
        guard let id = expense.id else { return nil }
        self.id = id
        title = [Money.format(expense.amountCents), expense.merchantName ?? expense.title].joined(separator: " · ")
        subtitle = [expense.category?.displayName,
                    expense.date?.formatted(.dateTime.month(.abbreviated).day())]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

struct ExpenseQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ExpenseEntity] {
        identifiers.compactMap { BudgetStore.expense(id: $0) }.compactMap(ExpenseEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [ExpenseEntity] {
        ExpenseMessage.recentExpenses().compactMap(ExpenseEntity.init)
    }
}

// MARK: - Get expense message (for Send Message in Shortcuts)

/// Returns an expense as message text, so a shortcut can text it to someone with
/// Send Message. With no expense picked, it uses the last one logged.
struct GetExpenseMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Expense Message"
    static let description = IntentDescription(
        "Gives an expense as message text, like the expense bubble in Messages. Add Send Message after it to text it to someone. With no expense picked, it uses the last one logged."
    )

    @Parameter(title: "Expense")
    var expense: ExpenseEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Get message for \(\.$expense)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard BudgetStore.currentHousehold() != nil else { throw BudgetIntentError.noBudget }
        let picked = expense.flatMap { BudgetStore.expense(id: $0.id) } ?? ExpenseMessage.latestExpense()
        guard let picked else { throw BudgetIntentError.noExpense }
        return .result(value: ExpenseMessage.text(for: picked))
    }
}
