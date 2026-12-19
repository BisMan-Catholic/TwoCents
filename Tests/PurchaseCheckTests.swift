import XCTest
import CoreData
@testable import Two_Cents

/// Purchase Check ("Can we buy this?"): the amount that suggests asking, answers that
/// arrive before the question syncs, and opening a 1.4 store with the new model.
/// All amounts and items here are made up.
final class PurchaseCheckTests: XCTestCase {
    private func inMemoryContext() throws -> NSManagedObjectContext {
        let container = NSPersistentContainer(name: "PurchaseChecks", managedObjectModel: BudgetModel.shared)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        XCTAssertNil(loadError)
        return container.viewContext
    }

    func testSuggestsAskingOnlyWhenOnAndAtOrOverTheAmount() throws {
        let context = try inMemoryContext()
        let household = Household(context: context)
        household.purchaseCheckCents = 100_00
        XCTAssertFalse(household.suggestsPurchaseCheck(forCents: 250_00), "Off by default")

        household.setEnabled(.purchaseCheck, true)
        XCTAssertTrue(household.suggestsPurchaseCheck(forCents: 100_00))
        XCTAssertTrue(household.suggestsPurchaseCheck(forCents: 250_00))
        XCTAssertFalse(household.suggestsPurchaseCheck(forCents: 99_99))

        household.purchaseCheckCents = 0
        XCTAssertTrue(household.suggestsPurchaseCheck(forCents: 1), "No amount set: offer it for everything")
        XCTAssertFalse(household.suggestsPurchaseCheck(forCents: 0))
    }

    func testCopiesOfOneQuestionShowAsOneWithTheAnswer() throws {
        let context = try inMemoryContext()
        let household = Household(context: context)
        let id = UUID()
        let asked = Date(timeIntervalSince1970: 1_800_000_000)

        // The asker's copy, still waiting, and the answerer's copy made from the bubble.
        let mine = PurchaseCheck(context: context)
        mine.id = id
        mine.amountCents = 180_00
        mine.item = "Stroller"
        mine.note = "The one with the big basket"
        mine.askedAt = asked
        mine.status = PurchaseCheckStatus.pending.rawValue
        mine.household = household
        let theirs = PurchaseCheck(context: context)
        theirs.id = id
        theirs.amountCents = 180_00
        theirs.askedAt = asked
        theirs.status = PurchaseCheckStatus.yes.rawValue
        theirs.answeredAt = asked.addingTimeInterval(60)
        theirs.household = household
        let other = PurchaseCheck(context: context)
        other.id = UUID()
        other.amountCents = 60_00
        other.askedAt = asked.addingTimeInterval(120)
        other.household = household

        let list = household.purchaseCheckList
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list.first?.id, other.id, "Newest first")
        XCTAssertEqual(list.last?.checkStatus, .yes, "The answered copy wins")
        XCTAssertEqual(other.checkStatus, .pending, "No status means waiting")

        // A later answer beats an earlier one.
        mine.status = PurchaseCheckStatus.notNow.rawValue
        mine.answeredAt = asked.addingTimeInterval(300)
        XCTAssertEqual(PurchaseChecks.preferred(mine, theirs), mine)
    }

    @MainActor
    func testAnswerBeforeTheQuestionSyncsRecordsIt() throws {
        let context = BudgetStore.context
        let household = BudgetStore.makeHousehold(name: "Test Budget", in: context,
                                                  store: PersistenceController.shared.privateStore)
        BudgetStore.addStarterCategories(to: household, in: context)
        try BudgetStore.save()
        let category = try XCTUnwrap(household.activeCategories.first)
        let id = UUID()

        let answered = try PurchaseChecks.answer(
            id: id, with: .notNow, household: household,
            asked: (amountCents: 75_00, item: "Patio chairs", categoryID: category.id, askedBy: "Spouse", askedAt: nil))
        XCTAssertEqual(answered.checkStatus, .notNow)
        XCTAssertEqual(answered.amountCents, 75_00)
        XCTAssertEqual(answered.askedBy, "Spouse")
        XCTAssertNotNil(answered.answeredAt)

        // Answering again updates the same question instead of adding another.
        try PurchaseChecks.answer(id: id, with: .yes, household: household,
                                  asked: (amountCents: 75_00, item: nil, categoryID: nil, askedBy: nil, askedAt: nil))
        XCTAssertEqual(household.purchaseCheckList.count, 1)
        let check = try XCTUnwrap(PurchaseChecks.check(id: id, in: household))
        XCTAssertEqual(check.checkStatus, .yes)

        // Logging after a yes adds the expense once.
        let expense = try XCTUnwrap(PurchaseChecks.logPurchase(check, source: .app))
        XCTAssertEqual(expense.amountCents, 75_00)
        XCTAssertEqual(expense.category, category)
        XCTAssertEqual(check.expenseID, expense.id)
        XCTAssertNil(try PurchaseChecks.logPurchase(check, source: .app))

        try BudgetStore.delete(household)
    }

    /// A 1.4 store opens with the 1.5 model: nothing lost, no purchase checks, no amount.
    func testOneDotFourStoreMigratesToCurrentModel() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("private.sqlite")

        let old = NSPersistentContainer(name: "V6", managedObjectModel: BudgetModel.v6)
        let oldDescription = NSPersistentStoreDescription(url: url)
        oldDescription.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        old.persistentStoreDescriptions = [oldDescription]
        var loadError: Error?
        old.loadPersistentStores { _, error in loadError = error }
        XCTAssertNil(loadError)
        let household = NSEntityDescription.insertNewObject(forEntityName: "Household", into: old.viewContext)
        household.setValue(UUID(), forKey: "id")
        household.setValue("Our Budget", forKey: "name")
        household.setValue("plan,debts", forKey: "enabledFeatures")
        let rule = NSEntityDescription.insertNewObject(forEntityName: "MerchantRule", into: old.viewContext)
        rule.setValue(UUID(), forKey: "id")
        rule.setValue("cornercoffee", forKey: "merchantKey")
        rule.setValue("Corner Coffee", forKey: "displayName")
        rule.setValue(household, forKey: "household")
        try old.viewContext.save()
        for store in old.persistentStoreCoordinator.persistentStores {
            try old.persistentStoreCoordinator.remove(store)
        }

        let new = NSPersistentContainer(name: "Current", managedObjectModel: BudgetModel.shared)
        let newDescription = NSPersistentStoreDescription(url: url)
        newDescription.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        newDescription.setOption(PersistenceController.stagedMigrationManager(),
                                 forKey: NSPersistentStoreStagedMigrationManagerOptionKey)
        new.persistentStoreDescriptions = [newDescription]
        new.loadPersistentStores { _, error in loadError = error }
        XCTAssertNil(loadError, "Migration failed: \(String(describing: loadError))")
        let migrated = try XCTUnwrap(new.viewContext.fetch(Household.request()).first)
        XCTAssertEqual(migrated.features, [.plan, .debts])
        XCTAssertEqual(migrated.purchaseCheckCents, 0)
        XCTAssertFalse(migrated.isEnabled(.purchaseCheck))
        XCTAssertEqual(try new.viewContext.count(for: PurchaseCheck.request()), 0)
        XCTAssertEqual(try new.viewContext.fetch(MerchantRule.request()).first?.displayName, "Corner Coffee")
    }
}
