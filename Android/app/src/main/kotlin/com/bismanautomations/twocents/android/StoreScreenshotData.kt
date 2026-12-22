package com.bismanautomations.twocents.android

import com.bismanautomations.twocents.core.cloudkit.Database
import com.bismanautomations.twocents.core.cloudkit.ZoneID
import com.bismanautomations.twocents.core.model.Budget
import com.bismanautomations.twocents.core.model.Category
import com.bismanautomations.twocents.core.model.Expense
import com.bismanautomations.twocents.core.model.Household
import com.bismanautomations.twocents.core.model.Income
import com.bismanautomations.twocents.core.model.ZoneRef
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId

/**
 * A made-up budget for the Google Play listing screenshots (debug builds only, opened by
 * PlayStoreScreenshotsTest). Nothing here comes from a real budget, and nothing is sent to iCloud.
 */
object StoreScreenshotData {
    const val SPENDER = "Alex"
    private const val PARTNER = "Sam"
    private const val HOUSEHOLD = "demo-household"

    fun budget(today: LocalDate = LocalDate.now(), zone: ZoneId = ZoneId.systemDefault()): Budget {
        check(BuildConfig.DEBUG) { "Screenshot demo data is only available in debug builds." }
        val monthStart = today.withDayOfMonth(1)
        fun at(day: LocalDate, hour: Int): Instant = day.atTime(LocalTime.of(hour, 0)).atZone(zone).toInstant()

        val household = Household(
            recordName = HOUSEHOLD,
            zone = ZoneRef(Database.PRIVATE, ZoneID("com.apple.coredata.cloudkit.zone")),
            id = "00000000-0000-0000-0000-000000000001",
            name = "Our Budget",
            createdAt = at(monthStart.minusMonths(6), 9),
            enabledFeatures = emptySet(),
            rolloverStartDate = null,
        )

        val categories = listOf(
            category("groceries", "Groceries", "\uD83D\uDED2", 80_000, 0),
            category("dining", "Dining Out", "\uD83C\uDF7D\uFE0F", 25_000, 1),
            category("gas", "Gas", "\u26FD\uFE0F", 30_000, 2),
            category("kids", "Kids", "\uD83E\uDDF8", 20_000, 3),
            category("home", "Household", "\uD83C\uDFE0", 15_000, 4),
            category("giving", "Tithe", "\uD83D\uDE4F", 0, 5, incomePercent = 10.0, isGiving = true),
        )

        // Spread over the days of this month so far, newest first, so Activity always has today.
        val elapsed = today.dayOfMonth - 1
        val plan = listOf(
            Triple("Grocery Mart", "groceries", 12_847L),
            Triple("Corner Café", "dining", 3_215L),
            Triple("Fuel Stop", "gas", 4_890L),
            Triple("Toy Barn", "kids", 2_699L),
            Triple("Grocery Mart", "groceries", 9_412L),
            Triple("Parish Giving", "giving", 30_000L),
            Triple("Home Goods", "home", 4_375L),
            Triple("Pizza Place", "dining", 4_150L),
            Triple("Fuel Stop", "gas", 5_120L),
            Triple("Farmers Market", "groceries", 3_600L),
            Triple("Grocery Mart", "groceries", 15_233L),
            Triple("Shoe Shop", "kids", 5_499L),
        )
        val expenses = plan.mapIndexed { index, (merchant, category, cents) ->
            val daysAgo = (index * elapsed) / (plan.size - 1)
            Expense(
                recordName = "demo-expense-$index",
                recordChangeTag = null,
                id = null,
                amountCents = cents,
                merchant = merchant,
                note = if (merchant == "Toy Barn") "Birthday present" else null,
                date = at(today.minusDays(daysAgo.toLong()), 18 - (index % 6)),
                createdAt = null,
                spenderName = if (index % 3 == 1) PARTNER else SPENDER,
                source = "app",
                tags = null,
                paymentCard = null,
                excludeFromBudget = false,
                isReimbursable = false,
                categoryRecordName = category,
                householdRecordName = HOUSEHOLD,
            )
        }

        val secondPayday = monthStart.plusDays(14).let { if (it.isAfter(today)) today else it }
        val income = listOf(
            Income("demo-income-1", 300_000, "Paycheck", at(monthStart, 8), HOUSEHOLD),
            Income("demo-income-2", 300_000, "Paycheck", at(secondPayday, 8), HOUSEHOLD),
        )

        return Budget(
            household = household,
            categories = categories,
            expenses = expenses,
            incomes = income,
            goals = emptyList(),
            merchantRules = emptyList(),
        )
    }

    private fun category(
        recordName: String,
        name: String,
        emoji: String,
        limitCents: Long,
        sortOrder: Int,
        incomePercent: Double = 0.0,
        isGiving: Boolean = false,
    ) = Category(
        recordName = recordName,
        id = null,
        name = name,
        emoji = emoji,
        monthlyLimitCents = limitCents,
        sortOrder = sortOrder,
        isArchived = false,
        rolloverEnabled = false,
        incomePercent = incomePercent,
        isGiving = isGiving,
        rolloverStartDate = null,
        householdRecordName = HOUSEHOLD,
    )
}
