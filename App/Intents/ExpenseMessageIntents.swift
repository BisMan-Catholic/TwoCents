import AppIntents
import Foundation

// MARK: - Expense message text

/// The parts an expense message can include. Each person picks theirs in Settings →
/// Expense Message. They're saved on this device only, since each spouse texts from
/// their own iPhone. With nothing changed, the message is the same as it's always been.
enum ExpenseMessagePart: String, CaseIterable, Identifiable {
    case emoji, amount, category, merchant, note, spender, date, categoryLeft, overallLeft

    var id: String { rawValue }

    var title: String {
        switch self {
        case .emoji: "Category emoji"
        case .amount: "Amount"
        case .category: "Category"
        case .merchant: "Merchant"
        case .note: "Note"
        case .spender: "Who logged it"
        case .date: "Date, when it wasn't today"
        case .categoryLeft: "What's left in the category"
        case .overallLeft: "What's left overall"
        }
    }

    /// Notes can be private, so they're left out until someone turns them on.
    var isOnByDefault: Bool { self != .note }

    private var key: String { "expenseMessage.\(rawValue)" }

    static func isIncluded(_ part: ExpenseMessagePart, in defaults: UserDefaults = AppConfig.sharedDefaults) -> Bool {
        defaults.object(forKey: part.key) as? Bool ?? part.isOnByDefault
    }

    static func setIncluded(_ part: ExpenseMessagePart, _ included: Bool,
                            in defaults: UserDefaults = AppConfig.sharedDefaults) {
        defaults.set(included, forKey: part.key)
    }

    static func included(in defaults: UserDefaults = AppConfig.sharedDefaults) -> Set<ExpenseMessagePart> {
        Set(allCases.filter { isIncluded($0, in: defaults) })
    }

    static var defaultParts: Set<ExpenseMessagePart> { Set(allCases.filter(\.isOnByDefault)) }
}

/// What an expense message can say, worked out from the expense and the budget, before
/// the person's choice of parts is applied.
struct ExpenseMessageContent {
    var emoji: String
    var amountCents: Int64
    var categoryName: String
    var merchant: String?
    var note: String?
    var spender: String?
    /// The day it was spent, or nil when it was today.
    var day: Date?
    var excludedFromBudget = false
    /// What's left in the category this month (negative when it's over).
    var categoryRemainingCents: Int64?
    /// What's left in the whole budget this month (negative when it's over).
    var overallRemainingCents: Int64?
}

/// The text of an expense as a message, matching what the expense bubble in the
/// iMessage app shows. Shortcuts' Send Message action sends it: iOS doesn't let an app
/// send a text on its own, so the shortcut does the sending.
enum ExpenseMessage {
    @MainActor
    static func text(for expense: Expense,
                     parts: Set<ExpenseMessagePart> = ExpenseMessagePart.included()) -> String {
        text(for: content(of: expense), parts: parts)
    }

    @MainActor
    static func content(of expense: Expense) -> ExpenseMessageContent {
        let date = expense.date ?? .now
        let category = expense.category
        var content = ExpenseMessageContent(
            emoji: category?.displayEmoji ?? "💵",
            amountCents: expense.amountCents,
            categoryName: category?.displayName ?? expense.title,
            merchant: expense.merchantName?.nilIfEmpty,
            note: expense.note?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            spender: expense.spenderName?.nilIfEmpty,
            day: Calendar.current.isDateInToday(date) ? nil : date,
            excludedFromBudget: expense.excludeFromBudget)
        if !expense.excludeFromBudget {
            if let category {
                content.categoryRemainingCents = BudgetStore.remaining(in: category, month: date)
            }
            if let household = expense.household {
                content.overallRemainingCents = BudgetStore.summary(for: household, month: date).totalRemainingCents
            }
        }
        return content
    }

    /// The message with only the parts the person chose. If they turned everything off,
    /// the amount is still sent, so a shortcut never texts an empty message.
    static func text(for content: ExpenseMessageContent, parts: Set<ExpenseMessagePart>) -> String {
        var lines: [String] = []

        var heading: [String] = []
        if parts.contains(.amount) { heading.append(Money.format(content.amountCents)) }
        if parts.contains(.category) { heading.append(content.categoryName) }
        var first = heading.joined(separator: " · ")
        if parts.contains(.emoji) { first = first.isEmpty ? content.emoji : "\(content.emoji) \(first)" }
        if !first.isEmpty { lines.append(first) }

        var details: [String] = []
        if parts.contains(.merchant), let merchant = content.merchant { details.append(merchant) }
        if parts.contains(.spender), let spender = content.spender { details.append(spender) }
        if parts.contains(.date), let day = content.day {
            details.append(day.formatted(.dateTime.month(.abbreviated).day()))
        }
        if !details.isEmpty { lines.append(details.joined(separator: " · ")) }

        if parts.contains(.note), let note = content.note { lines.append(note) }

        if content.excludedFromBudget {
            if parts.contains(.categoryLeft) || parts.contains(.overallLeft) {
                lines.append("Not counted in the budget")
            }
        } else {
            var left: [String] = []
            if parts.contains(.categoryLeft), let remaining = content.categoryRemainingCents {
                left.append(remaining >= 0
                    ? "\(Money.format(remaining, showCents: false)) left in \(content.categoryName)"
                    : "\(Money.format(-remaining, showCents: false)) over in \(content.categoryName)")
            }
            if parts.contains(.overallLeft), let overall = content.overallRemainingCents {
                left.append(overall >= 0
                    ? "\(Money.format(overall, showCents: false)) left overall"
                    : "\(Money.format(-overall, showCents: false)) over overall")
            }
            if !left.isEmpty { lines.append(left.joined(separator: " · ")) }
        }

        if lines.isEmpty { return Money.format(content.amountCents) }
        return lines.joined(separator: "\n")
    }

    /// A made-up expense for the preview in Settings → Expense Message.
    static let sample = ExpenseMessageContent(
        emoji: "🛒", amountCents: 42_10, categoryName: "Groceries", merchant: "Corner Market",
        note: "Snacks for the trip", spender: "Sam", day: nil,
        categoryRemainingCents: 158_00, overallRemainingCents: 1_240_00)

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
