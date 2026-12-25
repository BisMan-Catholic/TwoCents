import XCTest
import CoreData
@testable import Two_Cents

/// Merchant names: tidying raw names, suggesting matches, and showing linked names.
/// All merchant names here are made up.
final class MerchantNamesTests: XCTestCase {
    func testTidyDropsProcessorPrefixesAndFixesCase() {
        XCTAssertEqual(MerchantNames.tidy("Giv*saint Bridget And P"), "Saint Bridget And P")
        XCTAssertEqual(MerchantNames.tidy("GIV*CATHEDRAL OF THE H"), "Cathedral Of The H")
        XCTAssertEqual(MerchantNames.tidy("SQ *CORNER COFFEE"), "Corner Coffee")
        XCTAssertEqual(MerchantNames.tidy("TST* Main Street Diner"), "Main Street Diner")
        XCTAssertEqual(MerchantNames.tidy("PAYPAL *SAMPLECHARITY"), "Samplecharity")
        XCTAssertEqual(MerchantNames.tidy("  Trader   Joe's "), "Trader Joe's", "Mixed case is left alone")
        XCTAssertEqual(MerchantNames.tidy("Amazon*Mktp"), "Amazon*Mktp", "Only known processor codes are dropped")
        XCTAssertEqual(MerchantNames.tidy("SQ *"), "SQ *", "Never returns an empty name")
    }

    func testSimilarityCatchesCutOffAndSameStartNames() {
        let key = MerchantNames.groupKey
        XCTAssertGreaterThan(MerchantNames.similarity(key("Stmarysiste"), key("St Mary Sisters")), 0,
                             "A statement name cut short")
        XCTAssertGreaterThan(MerchantNames.similarity(key("Saint Bridget And P"), key("Saint Bridget's Maternity Home")), 0,
                             "Same start, different ending")
        XCTAssertEqual(MerchantNames.similarity(key("Corner Coffee"), key("Corner Hardware")), 0,
                       "A short shared word isn't enough")
        XCTAssertEqual(MerchantNames.similarity(key("Target"), key("Trader Joe's")), 0)
    }

    func testSuggestionPicksTheClosestKnownMerchant() {
        let known = ["St Mary Sisters", "Saint Bridget's Maternity Home", "Corner Coffee"]
        XCTAssertEqual(MerchantNames.suggestion(for: "STMARYSISTE", among: known, in: nil), "St Mary Sisters")
        XCTAssertEqual(MerchantNames.suggestion(for: "GIV*SAINT BRIDGET AND P", among: known, in: nil),
                       "Saint Bridget's Maternity Home")
        XCTAssertNil(MerchantNames.suggestion(for: "Corner Coffee", among: known, in: nil), "Already the same name")
        XCTAssertNil(MerchantNames.suggestion(for: "Hardware Barn", among: known, in: nil))
    }

    func testLinkedRawNamesShowTheMerchantName() throws {
        let container = NSPersistentContainer(name: "MerchantNames", managedObjectModel: BudgetModel.shared)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        XCTAssertNil(loadError)
        let context = container.viewContext

        let household = Household(context: context)
        household.id = UUID()
        for raw in ["GIV*SAINT BRIDGET AND P", "Saint Bridget And"] {
            let rule = MerchantRule(context: context)
            rule.id = UUID()
            rule.merchantKey = BudgetStore.merchantKey(raw)
            rule.displayName = "Saint Bridget's Maternity Home"
            rule.household = household
        }
        try context.save()
        MerchantNames.invalidate()

        XCTAssertEqual(MerchantNames.displayName(for: "GIV*SAINT BRIDGET AND P", in: household), "Saint Bridget's Maternity Home")
        XCTAssertEqual(MerchantNames.displayName(for: "saint bridget and", in: household), "Saint Bridget's Maternity Home",
                       "Matching ignores case and punctuation, like learned categories")
        XCTAssertEqual(MerchantNames.displayName(for: "SQ *CORNER COFFEE", in: household), "Corner Coffee",
                       "Unlinked names are tidied")

        let expense = Expense(context: context)
        expense.id = UUID()
        expense.household = household
        expense.merchant = "Saint Bridget And"
        XCTAssertEqual(expense.title, "Saint Bridget's Maternity Home")
        XCTAssertEqual(expense.merchant, "Saint Bridget And", "The raw name is kept for imports")

        // A name change shows up straight away.
        let rules = try context.fetch(MerchantRule.request())
        rules.forEach { $0.displayName = nil }
        try context.save()
        XCTAssertEqual(expense.title, "Saint Bridget And")
        MerchantNames.invalidate()
    }

    /// The in-memory store (screenshot mode and tests) can't run grouped dictionary
    /// fetches, which crashed the import preview in the screenshot tests.
    @MainActor
    func testMerchantsAreCountedOnTheInMemoryStore() throws {
        let container = NSPersistentContainer(name: "Merchants", managedObjectModel: BudgetModel.shared)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        XCTAssertNil(loadError)
        let context = container.viewContext

        let household = Household(context: context)
        household.id = UUID()
        for raw in ["SQ *CORNER COFFEE", "SQ *CORNER COFFEE", "Corner Coffee", "Hardware Barn", ""] {
            let expense = Expense(context: context)
            expense.id = UUID()
            expense.household = household
            expense.merchant = raw
        }
        MerchantNames.invalidate()

        let merchants = MerchantNames.merchants(in: household)
        XCTAssertEqual(merchants.map(\.name), ["Corner Coffee", "Hardware Barn"], "Blank names are left out")
        XCTAssertEqual(merchants.first?.expenseCount, 3, "Raw names that tidy to the same name are combined")
        XCTAssertEqual(merchants.first?.rawNames, ["SQ *CORNER COFFEE", "Corner Coffee"], "Most used raw name first")
        XCTAssertEqual(merchants.last?.expenseCount, 1)
    }

    func testFirstOneDotFourStoreMigratesToMerchantNames() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("private.sqlite")

        let old = NSPersistentContainer(name: "V5", managedObjectModel: BudgetModel.v5)
        let oldDescription = NSPersistentStoreDescription(url: url)
        oldDescription.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        old.persistentStoreDescriptions = [oldDescription]
        var loadError: Error?
        old.loadPersistentStores { _, error in loadError = error }
        XCTAssertNil(loadError)
        let household = NSEntityDescription.insertNewObject(forEntityName: "Household", into: old.viewContext)
        household.setValue(UUID(), forKey: "id")
        let rule = NSEntityDescription.insertNewObject(forEntityName: "MerchantRule", into: old.viewContext)
        rule.setValue(UUID(), forKey: "id")
        rule.setValue("givsaintbridgetandp", forKey: "merchantKey")
        rule.setValue(household, forKey: "household")
        let debt = NSEntityDescription.insertNewObject(forEntityName: "Debt", into: old.viewContext)
        debt.setValue(UUID(), forKey: "id")
        debt.setValue("Car loan", forKey: "name")
        debt.setValue(household, forKey: "household")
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
        let migratedRule = try XCTUnwrap(new.viewContext.fetch(MerchantRule.request()).first)
        XCTAssertEqual(migratedRule.merchantKey, "givsaintbridgetandp")
        XCTAssertNil(migratedRule.displayName)
        XCTAssertEqual(try new.viewContext.fetch(Debt.request()).first?.name, "Car loan")
    }
}
