package com.bismanautomations.twocents.core.budget

import com.bismanautomations.twocents.core.model.Budget
import com.bismanautomations.twocents.core.model.Category
import java.time.Instant
import java.time.YearMonth
import java.time.ZoneId

/** One category's numbers for a month (CategorySummary on iPhone). */
data class CategorySummary(
    val recordName: String?,
    val name: String,
    val emoji: String,
    val limitCents: Long,
    val spentCents: Long,
    /** Rolled over from earlier months: positive if money was left, negative if overspent. */
    val carryCents: Long = 0,
) {
    val availableCents: Long get() = limitCents + carryCents
    val remainingCents: Long get() = availableCents - spentCents
    val isOver: Boolean get() = (limitCents > 0 || carryCents != 0L) && spentCents > availableCents
    val progress: Double
        get() = if (availableCents <= 0) (if (spentCents > 0) 1.0 else 0.0)
        else minOf(spentCents.toDouble() / availableCents, 1.0)
}

/** A month of budget numbers (MonthSummary on iPhone). */
data class MonthSummary(
    val month: YearMonth,
    val householdName: String,
    val categories: List<CategorySummary>,
    val spentBySpender: Map<String, Long>,
    val overallLimitCents: Long?,
    val incomeCents: Long,
    val goalMonthlyCents: Long,
) {
    val categoryLimitCents: Long get() = categories.sumOf { it.limitCents }
    val totalCarryCents: Long get() = categories.sumOf { it.carryCents }
    val totalLimitCents: Long get() = (overallLimitCents ?: categoryLimitCents) + totalCarryCents
    val totalSpentCents: Long get() = categories.sumOf { it.spentCents }
    val totalRemainingCents: Long get() = totalLimitCents - totalSpentCents
    val leftToAssignCents: Long? get() = if (incomeCents > 0) incomeCents - categoryLimitCents - goalMonthlyCents else null
    val progress: Double
        get() = if (totalLimitCents <= 0) 0.0 else minOf(totalSpentCents.toDouble() / totalLimitCents, 1.0)
}

/** The same calculations as BudgetStore.summary and BudgetStore.carry on iPhone. */
class BudgetMath(private val zone: ZoneId = ZoneId.systemDefault()) {

    fun monthOf(instant: Instant): YearMonth = YearMonth.from(instant.atZone(zone))

    fun incomeTotal(budget: Budget, month: YearMonth): Long =
        budget.incomes.filter { it.date?.let(::monthOf) == month }.sumOf { it.amountCents }

    fun summary(budget: Budget, month: YearMonth): MonthSummary {
        val income = incomeTotal(budget, month)
        val monthExpenses = budget.expenses.filter { it.date?.let(::monthOf) == month }
        val spentByCategory = mutableMapOf<String, Long>()
        var uncategorized = 0L
        val bySpender = linkedMapOf<String, Long>()
        for (expense in monthExpenses) {
            if (expense.excludeFromBudget) continue
            val category = budget.category(expense.categoryRecordName)
            if (category != null && !category.isArchived) {
                spentByCategory.merge(category.recordName, expense.amountCents, Long::plus)
            } else {
                uncategorized += expense.amountCents
            }
            bySpender.merge(expense.spenderName ?: "Someone", expense.amountCents, Long::plus)
        }
        val rows = budget.activeCategories.map {
            CategorySummary(
                recordName = it.recordName,
                name = it.displayName,
                emoji = it.displayEmoji,
                limitCents = it.limit(income),
                spentCents = spentByCategory[it.recordName] ?: 0,
                carryCents = if (it.rolloverEnabled) carry(budget, it, month) else 0,
            )
        }.toMutableList()
        if (uncategorized > 0) {
            rows += CategorySummary(null, "Uncategorized", "\u2754", 0, uncategorized)
        }
        return MonthSummary(
            month = month,
            householdName = budget.household.displayName,
            categories = rows,
            spentBySpender = bySpender,
            overallLimitCents = budget.overallBudgetCents,
            incomeCents = income,
            goalMonthlyCents = budget.activeGoals.sumOf { it.monthlyCents },
        )
    }

    /**
     * How much a rollover category carries into [month]: for each earlier month (up to a
     * year back, starting with its first expense), the limit minus what was spent.
     */
    fun carry(budget: Budget, category: Category, month: YearMonth): Long {
        if (!category.rolloverEnabled) return 0
        var earliest = month.minusMonths(12)
        val restart = listOfNotNull(category.rolloverStartDate, budget.household.rolloverStartDate).maxOrNull()
        if (restart != null) {
            earliest = maxOf(earliest, monthOf(restart))
            if (earliest >= month) return 0
        }
        val expenses = budget.expenses.filter {
            it.categoryRecordName == category.recordName && !it.excludeFromBudget &&
                it.date?.let(::monthOf)?.let { m -> m >= earliest && m < month } == true
        }
        val first = expenses.mapNotNull { it.date?.let(::monthOf) }.minOrNull() ?: return 0
        val spentByMonth = expenses.groupBy { monthOf(it.date!!) }.mapValues { (_, list) -> list.sumOf { it.amountCents } }
        val incomeByMonth = if (category.usesIncomePercent) {
            budget.incomes.filter { it.date != null }.groupBy { monthOf(it.date!!) }
                .mapValues { (_, list) -> list.sumOf { it.amountCents } }
        } else emptyMap()
        var carry = 0L
        var cursor = first
        while (cursor < month) {
            carry += category.limit(incomeByMonth[cursor] ?: 0) - (spentByMonth[cursor] ?: 0)
            cursor = cursor.plusMonths(1)
        }
        return carry
    }

    /** What's left in one category this month, including rollover. */
    fun remaining(budget: Budget, category: Category, month: YearMonth): Long {
        val spent = budget.expenses
            .filter { it.categoryRecordName == category.recordName && !it.excludeFromBudget && it.date?.let(::monthOf) == month }
            .sumOf { it.amountCents }
        return category.limit(incomeTotal(budget, month)) + carry(budget, category, month) - spent
    }
}
