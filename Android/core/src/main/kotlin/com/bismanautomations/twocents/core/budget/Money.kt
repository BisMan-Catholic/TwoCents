package com.bismanautomations.twocents.core.budget

import java.math.BigDecimal
import java.math.RoundingMode
import java.text.NumberFormat
import java.util.Locale

/** Amounts are whole cents, as on iPhone. */
object Money {
    fun format(cents: Long, locale: Locale = Locale.getDefault()): String =
        NumberFormat.getCurrencyInstance(locale).format(BigDecimal.valueOf(cents, 2))

    /** "12.5", "$12.50" or "1,234" → cents. Null if it isn't an amount above zero. */
    fun parse(text: String): Long? {
        val cleaned = text.filter { it.isDigit() || it == '.' || it == ',' }
        if (cleaned.isEmpty()) return null
        // Treat the last . or , followed by one or two digits as the decimal point.
        val lastSep = cleaned.indexOfLast { it == '.' || it == ',' }
        val normalized = if (lastSep >= 0 && cleaned.length - lastSep - 1 in 1..2) {
            cleaned.substring(0, lastSep).filter(Char::isDigit) + "." + cleaned.substring(lastSep + 1)
        } else cleaned.filter(Char::isDigit)
        val value = normalized.toBigDecimalOrNull() ?: return null
        val cents = value.setScale(2, RoundingMode.HALF_UP).movePointRight(2).toLong()
        return cents.takeIf { it > 0 }
    }

    /** Cents as a plain number for an editable field ("12.50"). */
    fun plain(cents: Long): String = BigDecimal.valueOf(cents, 2).toPlainString()
}
