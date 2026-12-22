package com.bismanautomations.twocents.core

import java.time.LocalDate
import java.time.ZoneId

/** Records shaped like the ones Core Data mirrors to CloudKit. Synthetic data only. */
object Fixtures {
    val zone: ZoneId = ZoneId.of("America/Chicago")

    fun millis(date: String): Long = LocalDate.parse(date).atTime(12, 0).atZone(zone).toInstant().toEpochMilli()

    fun text(v: String) = """{"value":"$v","type":"STRING"}"""
    fun int(v: Long) = """{"value":$v,"type":"INT64"}"""
    fun dbl(v: Double) = """{"value":$v,"type":"DOUBLE"}"""
    fun time(date: String) = """{"value":${millis(date)},"type":"TIMESTAMP"}"""

    fun record(name: String, entity: String, vararg fields: Pair<String, String>): String {
        val all = listOf("CD_entityName" to text(entity)) + fields
        val body = all.joinToString(",") { (k, v) -> "\"$k\":$v" }
        return """{"recordName":"$name","recordType":"CD_$entity","recordChangeTag":"t1","fields":{$body}}"""
    }

    val household = record("H1", "Household", "CD_name" to text("Our Budget"), "CD_id" to text("11111111-1111-1111-1111-111111111111"))
    val groceries = record(
        "C1", "BudgetCategory", "CD_name" to text("Groceries"), "CD_emoji" to text("🛒"),
        "CD_monthlyLimitCents" to int(80000), "CD_sortOrder" to int(0), "CD_household" to text("H1"),
    )
    val gas = record(
        "C2", "BudgetCategory", "CD_name" to text("Gas"), "CD_emoji" to text("⛽️"),
        "CD_monthlyLimitCents" to int(30000), "CD_sortOrder" to int(1), "CD_rolloverEnabled" to int(1),
        "CD_household" to text("H1"),
    )
    val tithe = record(
        "C3", "BudgetCategory", "CD_name" to text("Tithe"), "CD_incomePercent" to dbl(10.0),
        "CD_isGiving" to int(1), "CD_sortOrder" to int(2), "CD_household" to text("H1"),
    )
    val overall = record(
        "C4", "BudgetCategory", "CD_name" to text("__TwoCents.overallBudget__"), "CD_isArchived" to int(1),
        "CD_monthlyLimitCents" to int(150000), "CD_household" to text("H1"),
    )

    fun expense(name: String, cents: Long, category: String?, date: String, spender: String = "Alex", merchant: String? = null): String {
        val fields = mutableListOf(
            "CD_amountCents" to int(cents), "CD_date" to time(date), "CD_spenderName" to text(spender),
            "CD_household" to text("H1"), "CD_source" to text("app"),
        )
        category?.let { fields += "CD_category" to text(it) }
        merchant?.let { fields += "CD_merchant" to text(it) }
        return record(name, "Expense", *fields.toTypedArray())
    }

    fun income(name: String, cents: Long, date: String) =
        record(name, "Income", "CD_amountCents" to int(cents), "CD_date" to time(date), "CD_household" to text("H1"))

    val rule = record(
        "R1", "MerchantRule", "CD_merchantKey" to text("hyvee"), "CD_category" to text("C1"),
        "CD_household" to text("H1"), "CD_updatedAt" to time("2026-11-01"),
    )
}
