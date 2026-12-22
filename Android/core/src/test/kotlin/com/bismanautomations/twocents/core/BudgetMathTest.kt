package com.bismanautomations.twocents.core

import com.bismanautomations.twocents.core.budget.BudgetMath
import com.bismanautomations.twocents.core.budget.Money
import com.bismanautomations.twocents.core.cloudkit.CKRecord
import com.bismanautomations.twocents.core.cloudkit.Database
import com.bismanautomations.twocents.core.cloudkit.ZoneID
import com.bismanautomations.twocents.core.model.Budget
import com.bismanautomations.twocents.core.model.CoreDataRecords
import com.bismanautomations.twocents.core.model.ZoneRef
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.YearMonth
import java.util.Locale

class BudgetMathTest {
    private val math = BudgetMath(Fixtures.zone)
    private val zone = ZoneRef(Database.PRIVATE, ZoneID("com.apple.coredata.cloudkit.zone"))

    private fun budget(vararg json: String): Budget {
        val records = json.map { CKRecord.fromJson(Json.parseToJsonElement(it) as JsonObject) }
        return CoreDataRecords.budgets(records, zone).single()
    }

    private val base = arrayOf(Fixtures.household, Fixtures.groceries, Fixtures.gas, Fixtures.tithe, Fixtures.overall)

    @Test
    fun monthTotalsMatchTheIPhoneApp() {
        val b = budget(
            *base,
            Fixtures.expense("E1", 5000, "C1", "2026-12-03", "Alex"),
            Fixtures.expense("E2", 2500, "C1", "2026-12-10", "Sam"),
            Fixtures.expense("E3", 1200, null, "2026-12-11", "Sam"),
            Fixtures.expense("E4", 9999, "C1", "2026-11-30", "Alex"), // last month
            Fixtures.income("I1", 400000, "2026-12-01"),
        )
        val s = math.summary(b, YearMonth.of(2026, 12))
        assertEquals(listOf("Groceries", "Gas", "Tithe", "Uncategorized"), s.categories.map { it.name })
        assertEquals(7500, s.categories[0].spentCents)
        assertEquals(40000, s.categories[2].limitCents) // 10% of income
        assertEquals(1200, s.categories[3].spentCents)
        assertEquals(150000L, s.overallLimitCents)
        assertEquals(150000 - 8700L, s.totalRemainingCents)
        assertEquals(mapOf("Alex" to 5000L, "Sam" to 3700L), s.spentBySpender)
        assertEquals(400000 - (80000 + 30000 + 40000L), s.leftToAssignCents)
    }

    @Test
    fun rolloverCarriesLeftoverMoney() {
        val b = budget(
            *base,
            Fixtures.expense("E1", 10000, "C2", "2026-10-05"), // 200.00 left in October
            Fixtures.expense("E2", 35000, "C2", "2026-11-05"), // 50.00 over in November
        )
        assertEquals(20000 - 5000L, math.carry(b, b.category("C2")!!, YearMonth.of(2026, 12)))
        assertEquals(30000 + 15000L, math.remaining(b, b.category("C2")!!, YearMonth.of(2026, 12)))
        assertEquals(0L, math.carry(b, b.category("C1")!!, YearMonth.of(2026, 12)))
    }

    @Test
    fun suggestsTheMerchantsCategory() {
        val b = budget(*base, Fixtures.rule)
        assertEquals("C1", b.suggestedCategory("Hy-Vee")?.recordName)
        assertNull(b.suggestedCategory("Nowhere"))
    }

    @Test
    fun parsesAndFormatsMoney() {
        assertEquals(1250L, Money.parse("12.5"))
        assertEquals(123456L, Money.parse("$1,234.56"))
        assertEquals(123400L, Money.parse("1,234"))
        assertEquals(1999L, Money.parse("19,99"))
        assertNull(Money.parse("0"))
        assertNull(Money.parse("abc"))
        assertEquals("$12.50", Money.format(1250, Locale.US))
        assertEquals("12.50", Money.plain(1250))
    }
}
