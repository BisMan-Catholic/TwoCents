import Messages
import SwiftUI
import UIKit

/// The Two Cents iMessage app. Logging an expense here saves it straight to your shared
/// budget (synced over iCloud) and drops a bubble into the conversation showing what's left.
final class MessagesViewController: MSMessagesAppViewController {
    private let model = MessagesModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        AppConfig.processAuthor = "messages"
        _ = PersistenceController.shared
        model.controller = self

        let root = MessagesRootView(model: model)
            .environment(\.managedObjectContext, PersistenceController.shared.container.viewContext)
        let host = UIHostingController(rootView: root)
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)
    }

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        model.style = presentationStyle
        model.select(conversation.selectedMessage, in: conversation)
        model.reload()
    }

    override func didTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.didTransition(to: presentationStyle)
        model.style = presentationStyle
    }

    override func didSelect(_ message: MSMessage, conversation: MSConversation) {
        super.didSelect(message, conversation: conversation)
        model.select(message, in: conversation)
    }

    override func didReceive(_ message: MSMessage, conversation: MSConversation) {
        super.didReceive(message, conversation: conversation)
        // An answer to the bubble that's open: show it.
        if let payload = BubblePayload(message: message), payload.kind == .purchaseCheck,
           payload.checkID != nil, payload.checkID == model.selected?.checkID {
            model.select(message, in: conversation)
        }
    }

    override func didResignActive(with conversation: MSConversation) {
        super.didResignActive(with: conversation)
        try? BudgetStore.save()
    }
}

/// What a bubble carries in its URL, so it reads correctly even before iCloud catches up.
struct BubblePayload: Equatable {
    enum Kind: String { case expense, summary, purchaseCheck = "check" }

    var kind: Kind
    var expenseID: UUID?
    var amountCents: Int64 = 0
    var categoryName: String = ""
    var emoji: String = "💵"
    var merchant: String?
    var spender: String = ""
    var remainingCents: Int64 = 0
    var limitCents: Int64 = 0
    /// What's left of the whole month's budget when the expense was logged (nil in
    /// bubbles sent by older versions).
    var overallRemainingCents: Int64?
    var overallLimitCents: Int64?
    // Purchase Check ("Can we buy this?"): `spender` is who asked, `merchant` what it is.
    var checkID: UUID?
    var categoryID: UUID?
    var checkStatus: PurchaseCheckStatus = .pending
    var answeredBy: String?
    var askedAt: Date?

    var url: URL {
        var components = URLComponents()
        components.scheme = "twocents"
        components.host = kind.rawValue
        var items: [URLQueryItem] = [
            URLQueryItem(name: "amount", value: String(amountCents)),
            URLQueryItem(name: "category", value: categoryName),
            URLQueryItem(name: "emoji", value: emoji),
            URLQueryItem(name: "spender", value: spender),
            URLQueryItem(name: "remaining", value: String(remainingCents)),
            URLQueryItem(name: "limit", value: String(limitCents)),
        ]
        if let expenseID { items.append(URLQueryItem(name: "id", value: expenseID.uuidString)) }
        if let merchant { items.append(URLQueryItem(name: "merchant", value: merchant)) }
        if let overallRemainingCents, let overallLimitCents {
            items.append(URLQueryItem(name: "overallRemaining", value: String(overallRemainingCents)))
            items.append(URLQueryItem(name: "overallLimit", value: String(overallLimitCents)))
        }
        if kind == .purchaseCheck {
            if let checkID { items.append(URLQueryItem(name: "check", value: checkID.uuidString)) }
            if let categoryID { items.append(URLQueryItem(name: "categoryID", value: categoryID.uuidString)) }
            items.append(URLQueryItem(name: "status", value: checkStatus.rawValue))
            if let answeredBy { items.append(URLQueryItem(name: "answeredBy", value: answeredBy)) }
            if let askedAt {
                items.append(URLQueryItem(name: "askedAt", value: String(Int(askedAt.timeIntervalSince1970))))
            }
        }
        components.queryItems = items
        return components.url!
    }

    init(kind: Kind) { self.kind = kind }

    /// The same bubble without what's left in the category or the whole budget, for a
    /// group chat, where everyone in it would see those amounts.
    func withoutBudgetTotals() -> BubblePayload {
        var copy = self
        copy.remainingCents = 0
        copy.limitCents = 0
        copy.overallRemainingCents = nil
        copy.overallLimitCents = nil
        return copy
    }

    init?(message: MSMessage) {
        guard let url = message.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let kind = components.host.flatMap(Kind.init(rawValue:)) else { return nil }
        let q = Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") },
                           uniquingKeysWith: { a, _ in a })
        self.kind = kind
        expenseID = q["id"].flatMap(UUID.init(uuidString:))
        amountCents = Int64(q["amount"] ?? "") ?? 0
        categoryName = q["category"] ?? ""
        emoji = q["emoji"] ?? "💵"
        merchant = q["merchant"]
        spender = q["spender"] ?? ""
        remainingCents = Int64(q["remaining"] ?? "") ?? 0
        limitCents = Int64(q["limit"] ?? "") ?? 0
        overallRemainingCents = q["overallRemaining"].flatMap { Int64($0) }
        overallLimitCents = q["overallLimit"].flatMap { Int64($0) }
        checkID = q["check"].flatMap(UUID.init(uuidString:))
        categoryID = q["categoryID"].flatMap(UUID.init(uuidString:))
        checkStatus = q["status"].flatMap(PurchaseCheckStatus.init(rawValue:)) ?? .pending
        answeredBy = q["answeredBy"]?.nilIfEmpty
        askedAt = q["askedAt"].flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0) }
    }
}

@MainActor
final class MessagesModel: ObservableObject {
    weak var controller: MSMessagesAppViewController?

    @Published var style: MSMessagesAppPresentationStyle = .compact
    @Published var selected: BubblePayload?
    /// Whether this person sent the selected bubble. For an unanswered purchase check,
    /// that means they asked it, so they can't answer it.
    @Published var selectedIsFromMe = false
    /// Opens the form in "Can we buy this?" mode.
    @Published var asking = false
    @Published var household: Household?
    @Published var summary: MonthSummary?
    /// The month of a month-end review bubble someone tapped.
    @Published var reviewMonth: Date?
    /// The conversation has more than one other person in it, so expense and "Can we buy
    /// this?" bubbles leave out the budget totals.
    @Published var isGroupChat = false

    func reload() {
        household = BudgetStore.currentHousehold()
        summary = household.map { BudgetStore.summary(for: $0) }
    }

    func select(_ message: MSMessage?, in conversation: MSConversation) {
        selected = message.flatMap(BubblePayload.init(message:))
        reviewMonth = MonthReview.month(from: message?.url)
        selectedIsFromMe = message.map { $0.senderParticipantIdentifier == conversation.localParticipantIdentifier } ?? false
        isGroupChat = conversation.remoteParticipantIdentifiers.count > 1
    }

    func expand() { reviewMonth = nil; controller?.requestPresentationStyle(.expanded) }
    func collapse() { controller?.requestPresentationStyle(.compact) }

    /// Saves the expense, then puts a bubble in the message field ready to send.
    @discardableResult
    func logAndShare(amountCents: Int64, category: BudgetCategory, merchant: String, note: String,
                     session: MSSession? = nil) throws -> Expense? {
        guard let household else { return nil }
        let expense = try BudgetStore.addExpense(amountCents: amountCents, category: category,
                                                 merchant: merchant, note: note,
                                                 source: .messages, household: household)
        var payload = BubblePayload(kind: .expense)
        payload.expenseID = expense.id
        payload.amountCents = amountCents
        payload.categoryName = category.displayName
        payload.emoji = category.displayEmoji
        payload.merchant = expense.merchantName
        payload.spender = expense.spenderName ?? ""
        payload.remainingCents = BudgetStore.remaining(in: category)
        payload.limitCents = category.monthlyLimitCents
        reload()
        if let summary {
            payload.overallRemainingCents = summary.totalRemainingCents
            payload.overallLimitCents = summary.totalLimitCents
        }
        insert(payload, session: session)
        return expense
    }

    // MARK: Purchase Check

    /// Records a "Can we buy this?" question and puts its bubble in the message field.
    func askFirst(amountCents: Int64, category: BudgetCategory, item: String, note: String) throws {
        guard let household else { return }
        let check = try PurchaseChecks.ask(amountCents: amountCents, item: item, note: note,
                                           category: category, household: household)
        var payload = BubblePayload(kind: .purchaseCheck)
        payload.checkID = check.id
        payload.categoryID = category.id
        payload.amountCents = amountCents
        payload.categoryName = category.displayName
        payload.emoji = category.displayEmoji
        payload.merchant = check.item
        payload.spender = check.askedBy ?? ""
        payload.askedAt = check.askedAt
        payload.remainingCents = BudgetStore.remaining(in: category)
        payload.limitCents = category.monthlyLimitCents
        if let summary {
            payload.overallRemainingCents = summary.totalRemainingCents
            payload.overallLimitCents = summary.totalLimitCents
        }
        asking = false
        insert(payload, session: MSSession())
    }

    /// Saves the answer and sends the bubble back with it, replacing the question in the
    /// conversation.
    func answer(_ status: PurchaseCheckStatus) throws {
        guard var payload = selected, payload.kind == .purchaseCheck, let id = payload.checkID,
              let household else { return }
        let check = try PurchaseChecks.answer(
            id: id, with: status, household: household,
            asked: (payload.amountCents, payload.merchant, payload.categoryID, payload.spender, payload.askedAt))
        payload.checkStatus = status
        payload.answeredBy = check.answeredBy
        selected = payload
        reload()
        insert(payload, session: controller?.activeConversation?.selectedMessage?.session, sendNow: true)
    }

    /// The synced question for the selected bubble, if it's on this device yet.
    var selectedCheck: PurchaseCheck? {
        guard let id = selected?.checkID, let household else { return nil }
        return PurchaseChecks.check(id: id, in: household)
    }

    /// After a yes: logs the purchase and shares it like any other expense.
    func logApproved() throws {
        guard let payload = selected, payload.kind == .purchaseCheck, let household else { return }
        let category = payload.categoryID.flatMap(BudgetStore.category(id:))
            ?? BudgetStore.category(named: payload.categoryName)
            ?? BudgetStore.fallbackCategory(in: household)
        let expense = try logAndShare(amountCents: payload.amountCents, category: category,
                                      merchant: payload.merchant ?? "", note: selectedCheck?.note ?? "",
                                      session: MSSession())
        if let check = selectedCheck, let expense {
            check.expenseID = expense.id
            try BudgetStore.save()
        }
        selected = nil
    }

    func shareSummary() {
        guard let summary else { return }
        var payload = BubblePayload(kind: .summary)
        payload.amountCents = summary.totalSpentCents
        payload.remainingCents = summary.totalRemainingCents
        payload.limitCents = summary.totalLimitCents
        payload.categoryName = summary.householdName
        payload.spender = AppConfig.spenderName
        insert(payload)
    }

    private func insert(_ original: BubblePayload, session: MSSession? = nil, sendNow: Bool = false) {
        guard let conversation = controller?.activeConversation else { return }
        // In a group chat, an expense or a question shows its own amount but not what's left
        // in the budget, which everyone in the chat would see. A summary they chose to
        // share is all totals, so it goes as it is.
        let showsTotals = conversation.remoteParticipantIdentifiers.count <= 1 || original.kind == .summary
        let payload = showsTotals ? original : original.withoutBudgetTotals()

        let layout = MSMessageTemplateLayout()
        let renderer = ImageRenderer(content: BubbleCard(payload: payload, summary: summary))
        renderer.scale = 3
        layout.image = renderer.uiImage

        switch payload.kind {
        case .expense:
            layout.caption = "\(payload.emoji) \(Money.format(payload.amountCents)) · \(payload.categoryName)"
            layout.subcaption = [payload.merchant, payload.spender.nilIfEmpty].compactMap { $0 }.joined(separator: " · ")
            if showsTotals {
                layout.trailingSubcaption = payload.remainingCents >= 0
                    ? "\(Money.format(payload.remainingCents, showCents: false)) left"
                    : "\(Money.format(-payload.remainingCents, showCents: false)) over"
            }
            if let overall = payload.overallRemainingCents {
                layout.trailingCaption = overall >= 0
                    ? "\(Money.format(overall, showCents: false)) left overall"
                    : "\(Money.format(-overall, showCents: false)) over overall"
            }
        case .summary:
            layout.caption = "\(payload.categoryName): \(Money.format(payload.remainingCents, showCents: false)) left"
            layout.subcaption = "\(Money.format(payload.amountCents, showCents: false)) of \(Money.format(payload.limitCents, showCents: false)) spent this month"
        case .purchaseCheck:
            layout.caption = "Can we buy this? \(Money.format(payload.amountCents))"
            layout.subcaption = [payload.merchant, "\(payload.emoji) \(payload.categoryName)"]
                .compactMap { $0 }.joined(separator: " · ")
            switch payload.checkStatus {
            case .pending:
                if showsTotals {
                    layout.trailingSubcaption = payload.remainingCents >= 0
                        ? "\(Money.format(payload.remainingCents, showCents: false)) left"
                        : "\(Money.format(-payload.remainingCents, showCents: false)) over"
                }
            case .yes, .notNow:
                layout.trailingCaption = [payload.checkStatus.label, payload.answeredBy.map { "from \($0)" }]
                    .compactMap { $0 }.joined(separator: " ")
            }
        }

        let message = MSMessage(session: session ?? conversation.selectedMessage?.session ?? MSSession())
        message.layout = layout
        message.url = payload.url
        message.summaryText = payload.kind == .purchaseCheck && payload.checkStatus != .pending
            ? "\(payload.checkStatus.label): \(layout.caption ?? "")"
            : layout.caption

        if sendNow {
            conversation.send(message) { error in
                if let error { print("Send failed: \(error)") }
            }
        } else {
            conversation.insert(message) { error in
                if let error { print("Insert failed: \(error)") }
            }
        }
        collapse()
    }
}
