package com.bismanautomations.twocents.core.model

import com.bismanautomations.twocents.core.cloudkit.CKRecord
import com.bismanautomations.twocents.core.cloudkit.CKValue
import com.bismanautomations.twocents.core.cloudkit.Database
import com.bismanautomations.twocents.core.cloudkit.ZoneID
import java.time.Instant
import java.util.Locale
import java.util.UUID

// Two Cents on iPhone and Mac keeps its data in Core Data, which mirrors every object to a
// CloudKit record. Core Data names the record type `CD_<Entity>` and each field
// `CD_<attribute>`; a to-one relationship is a `CD_<relationship>` string holding the
// related record's name. UUIDs are strings, Booleans are 0 or 1, dates are timestamps.
// The model itself is in Shared/Model.swift; keep these names in step with it.

/** Where a budget lives: your private database, or the shared one for a budget shared with you. */
data class ZoneRef(val database: Database, val zoneID: ZoneID) {
    val key: String get() = "${database.path}/${zoneID.ownerRecordName ?: "_me"}/${zoneID.zoneName}"
}

data class Household(
    val recordName: String,
    val zone: ZoneRef,
    val id: String?,
    val name: String?,
    val createdAt: Instant?,
    val enabledFeatures: Set<String>,
    val rolloverStartDate: Instant?,
) {
    val displayName: String get() = name?.takeIf { it.isNotBlank() } ?: "Our Budget"
    val isShared: Boolean get() = zone.database == Database.SHARED
}

data class Category(
    val recordName: String,
    val id: String?,
    val name: String?,
    val emoji: String?,
    val monthlyLimitCents: Long,
    val sortOrder: Int,
    val isArchived: Boolean,
    val rolloverEnabled: Boolean,
    val incomePercent: Double,
    val isGiving: Boolean,
    val rolloverStartDate: Instant?,
    val householdRecordName: String?,
) {
    val displayName: String get() = name ?: "Untitled"
    val displayEmoji: String get() = emoji?.takeIf { it.isNotEmpty() } ?: "\uD83D\uDCB5"
    val usesIncomePercent: Boolean get() = incomePercent > 0
    val isOverallBudgetMarker: Boolean get() = name == OVERALL_BUDGET_MARKER

    fun limit(incomeCents: Long): Long =
        if (usesIncomePercent) Math.round(incomeCents * incomePercent / 100.0) else monthlyLimitCents

    companion object {
        /** The overall monthly budget lives in a hidden, archived category with this name. */
        const val OVERALL_BUDGET_MARKER = "__TwoCents.overallBudget__"
    }
}

data class Expense(
    val recordName: String,
    val recordChangeTag: String?,
    val id: String?,
    val amountCents: Long,
    val merchant: String?,
    val note: String?,
    val date: Instant?,
    val createdAt: Instant?,
    val spenderName: String?,
    val source: String?,
    val tags: String?,
    val paymentCard: String?,
    val excludeFromBudget: Boolean,
    val isReimbursable: Boolean,
    val categoryRecordName: String?,
    val householdRecordName: String?,
) {
    val sourceLabel: String
        get() = when (source) {
            "messages" -> "Messages"
            "siri" -> "Siri"
            "wallet" -> "Wallet"
            "imported" -> "Imported"
            "recurring" -> "Recurring"
            "financeKit" -> "Apple Card"
            else -> "App"
        }
}

data class Income(
    val recordName: String,
    val amountCents: Long,
    val source: String?,
    val date: Instant?,
    val householdRecordName: String?,
)

data class Goal(
    val recordName: String,
    val name: String?,
    val monthlyCents: Long,
    val isArchived: Boolean,
    val householdRecordName: String?,
)

data class MerchantRule(
    val recordName: String,
    val merchantKey: String?,
    val displayName: String?,
    val updatedAt: Instant?,
    val categoryRecordName: String?,
    val householdRecordName: String?,
)

/** Everything in one budget, ready for the screens. */
data class Budget(
    val household: Household,
    val categories: List<Category>,
    val expenses: List<Expense>,
    val incomes: List<Income>,
    val goals: List<Goal>,
    val merchantRules: List<MerchantRule>,
) {
    val activeCategories: List<Category>
        get() = categories
            .filter { !it.isArchived && !it.isOverallBudgetMarker }
            .sortedWith(compareBy<Category> { it.sortOrder }.thenBy { it.displayName })

    val activeGoals: List<Goal> get() = goals.filter { !it.isArchived }

    val overallBudgetCents: Long?
        get() = categories.firstOrNull { it.isOverallBudgetMarker }?.monthlyLimitCents?.takeIf { it > 0 }

    fun category(recordName: String?): Category? = recordName?.let { name -> categories.firstOrNull { it.recordName == name } }

    /** The category this merchant was filed under last time, like the iPhone app suggests. */
    fun suggestedCategory(merchant: String): Category? {
        val key = merchantKey(merchant)
        if (key.isEmpty()) return null
        val rule = merchantRules.filter { it.merchantKey == key }.maxByOrNull { it.updatedAt ?: Instant.EPOCH }
            ?: return null
        category(rule.categoryRecordName)?.let { return it }
        val name = rule.displayName?.takeIf { it.isNotBlank() } ?: return null
        return merchantRules
            .filter { it.displayName == name && it.categoryRecordName != null }
            .maxByOrNull { it.updatedAt ?: Instant.EPOCH }
            ?.let { category(it.categoryRecordName) }
    }

    fun rule(merchant: String): MerchantRule? {
        val key = merchantKey(merchant)
        return merchantRules.filter { it.merchantKey == key }.maxByOrNull { it.updatedAt ?: Instant.EPOCH }
    }

    companion object {
        /** Same as BudgetStore.merchantKey on iPhone: lowercased letters and digits only. */
        fun merchantKey(merchant: String): String =
            java.text.Normalizer.normalize(merchant.lowercase(Locale.getDefault()), java.text.Normalizer.Form.NFD)
                .replace(Regex("\\p{M}+"), "")
                .filter { it.isLetterOrDigit() }
    }
}

/** Reads and writes Core Data's CloudKit records. */
object CoreDataRecords {
    const val HOUSEHOLD = "Household"
    const val CATEGORY = "BudgetCategory"
    const val EXPENSE = "Expense"
    const val INCOME = "Income"
    const val GOAL = "Goal"
    const val MERCHANT_RULE = "MerchantRule"

    fun recordType(entity: String) = "CD_$entity"

    /** The entity a record belongs to, from `CD_entityName` or its record type. */
    fun entity(record: CKRecord): String? =
        record.string("CD_entityName") ?: record.recordType?.removePrefix("CD_")

    private fun CKRecord.text(name: String) = string("CD_$name")
    private fun CKRecord.number(name: String) = long("CD_$name")
    private fun CKRecord.real(name: String) = double("CD_$name")
    private fun CKRecord.flag(name: String) = bool("CD_$name") ?: false
    private fun CKRecord.instant(name: String) = timestamp("CD_$name")?.let(Instant::ofEpochMilli)

    fun household(record: CKRecord, zone: ZoneRef) = Household(
        recordName = record.recordName,
        zone = zone,
        id = record.text("id"),
        name = record.text("name"),
        createdAt = record.instant("createdAt"),
        enabledFeatures = record.text("enabledFeatures").orEmpty().split(',').map { it.trim() }.filter { it.isNotEmpty() }.toSet(),
        rolloverStartDate = record.instant("rolloverStartDate"),
    )

    fun category(record: CKRecord) = Category(
        recordName = record.recordName,
        id = record.text("id"),
        name = record.text("name"),
        emoji = record.text("emoji"),
        monthlyLimitCents = record.number("monthlyLimitCents") ?: 0,
        sortOrder = (record.number("sortOrder") ?: 0).toInt(),
        isArchived = record.flag("isArchived"),
        rolloverEnabled = record.flag("rolloverEnabled"),
        incomePercent = record.real("incomePercent") ?: 0.0,
        isGiving = record.flag("isGiving"),
        rolloverStartDate = record.instant("rolloverStartDate"),
        householdRecordName = record.text("household"),
    )

    fun expense(record: CKRecord) = Expense(
        recordName = record.recordName,
        recordChangeTag = record.recordChangeTag,
        id = record.text("id"),
        amountCents = record.number("amountCents") ?: 0,
        merchant = record.text("merchant"),
        note = record.text("note"),
        date = record.instant("date"),
        createdAt = record.instant("createdAt"),
        spenderName = record.text("spenderName"),
        source = record.text("source"),
        tags = record.text("tags"),
        paymentCard = record.text("paymentCard"),
        excludeFromBudget = record.flag("excludeFromBudget"),
        isReimbursable = record.flag("isReimbursable"),
        categoryRecordName = record.text("category"),
        householdRecordName = record.text("household"),
    )

    fun income(record: CKRecord) = Income(
        recordName = record.recordName,
        amountCents = record.number("amountCents") ?: 0,
        source = record.text("source"),
        date = record.instant("date"),
        householdRecordName = record.text("household"),
    )

    fun goal(record: CKRecord) = Goal(
        recordName = record.recordName,
        name = record.text("name"),
        monthlyCents = record.number("monthlyCents") ?: 0,
        isArchived = record.flag("isArchived"),
        householdRecordName = record.text("household"),
    )

    fun merchantRule(record: CKRecord) = MerchantRule(
        recordName = record.recordName,
        merchantKey = record.text("merchantKey"),
        displayName = record.text("displayName"),
        updatedAt = record.instant("updatedAt"),
        categoryRecordName = record.text("category"),
        householdRecordName = record.text("household"),
    )

    /** Groups a zone's records into budgets, one per household. */
    fun budgets(records: Collection<CKRecord>, zone: ZoneRef): List<Budget> {
        val byEntity = records.filter { !it.deleted }.groupBy { entity(it) }
        val households = byEntity[HOUSEHOLD].orEmpty().map { household(it, zone) }
        // Everything in the zone that names no household (or the only one) belongs to it.
        fun <T> owned(items: List<T>, household: Household, owner: (T) -> String?): List<T> =
            items.filter { owner(it) == household.recordName || (owner(it) == null && households.size == 1) }

        val categories = byEntity[CATEGORY].orEmpty().map(::category)
        val expenses = byEntity[EXPENSE].orEmpty().map(::expense)
        val incomes = byEntity[INCOME].orEmpty().map(::income)
        val goals = byEntity[GOAL].orEmpty().map(::goal)
        val rules = byEntity[MERCHANT_RULE].orEmpty().map(::merchantRule)
        return households.map { h ->
            Budget(
                household = h,
                categories = owned(categories, h) { it.householdRecordName },
                expenses = owned(expenses, h) { it.householdRecordName },
                incomes = owned(incomes, h) { it.householdRecordName },
                goals = owned(goals, h) { it.householdRecordName },
                merchantRules = owned(rules, h) { it.householdRecordName },
            )
        }
    }

    /**
     * A record name for a new object. Core Data names its records itself; copy the style
     * already in the zone so new records look like the iPhone's.
     */
    fun newRecordName(entity: String, existing: Collection<String>): String {
        val uuid = UUID.randomUUID().toString().uppercase(Locale.ROOT)
        val prefixed = existing.count { it.startsWith("CD_") }
        return if (prefixed > existing.size / 2 && prefixed > 0) "CD_${entity}_$uuid" else uuid
    }

    /** The fields to save for an expense the person entered on Android. */
    fun expenseFields(
        draft: ExpenseDraft,
        householdRecordName: String,
        isNew: Boolean,
        now: Instant = Instant.now(),
    ): Map<String, CKValue> = buildMap {
        put("CD_entityName", CKValue.Text(EXPENSE))
        put("CD_amountCents", CKValue.Int64(draft.amountCents))
        put("CD_merchant", CKValue.Text(draft.merchant.trim()))
        put("CD_note", CKValue.Text(draft.note.trim()))
        put("CD_date", CKValue.Timestamp(draft.date.toEpochMilli()))
        // The editor always picks a category, like the iPhone app falls back to Other.
        put("CD_category", CKValue.Text(draft.categoryRecordName.orEmpty()))
        put("CD_household", CKValue.Text(householdRecordName))
        if (isNew) {
            put("CD_id", CKValue.Text(UUID.randomUUID().toString().uppercase(Locale.ROOT)))
            put("CD_createdAt", CKValue.Timestamp(now.toEpochMilli()))
            put("CD_spenderName", CKValue.Text(draft.spenderName.trim().ifEmpty { "Someone" }))
            // The iPhone app shows unknown sources as "App", so Android entries read as App.
            put("CD_source", CKValue.Text("app"))
            put("CD_excludeFromBudget", CKValue.Int64(0))
            put("CD_isReimbursable", CKValue.Int64(0))
        }
    }.filterNot { (key, value) ->
        // New records leave blank text out, so it stays nil on iPhone. An edit sends the
        // empty merchant or note, which clears it.
        value is CKValue.Text && value.value.isEmpty() && (isNew || key == "CD_category")
    }

    /** Fields for remembering which category a merchant goes in (BudgetStore.learn). */
    fun merchantRuleFields(key: String, categoryRecordName: String, householdRecordName: String?, isNew: Boolean, now: Instant = Instant.now()) =
        buildMap<String, CKValue> {
            put("CD_entityName", CKValue.Text(MERCHANT_RULE))
            put("CD_category", CKValue.Text(categoryRecordName))
            put("CD_updatedAt", CKValue.Timestamp(now.toEpochMilli()))
            if (isNew) {
                put("CD_id", CKValue.Text(UUID.randomUUID().toString().uppercase(Locale.ROOT)))
                put("CD_merchantKey", CKValue.Text(key))
                householdRecordName?.let { put("CD_household", CKValue.Text(it)) }
            }
        }
}

/** What the expense editor collects. */
data class ExpenseDraft(
    val amountCents: Long,
    val merchant: String,
    val note: String,
    val date: Instant,
    val categoryRecordName: String?,
    val spenderName: String,
)
