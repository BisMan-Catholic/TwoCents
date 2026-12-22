package com.bismanautomations.twocents.android.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Card
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.bismanautomations.twocents.android.UiState
import com.bismanautomations.twocents.core.budget.BudgetMath
import com.bismanautomations.twocents.core.budget.CategorySummary
import com.bismanautomations.twocents.core.budget.Money
import com.bismanautomations.twocents.core.model.Budget
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import kotlin.math.abs

private val monthFormat = DateTimeFormatter.ofPattern("MMMM yyyy")

@Composable
fun MonthSwitcher(month: YearMonth, onMonth: (YearMonth) -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
        TextButton(onClick = { onMonth(month.minusMonths(1)) }) { Text("\u2039 Earlier") }
        Text(month.format(monthFormat), style = MaterialTheme.typography.titleMedium)
        TextButton(onClick = { onMonth(month.plusMonths(1)) }, enabled = month < YearMonth.now()) { Text("Later \u203A") }
    }
}

@Composable
fun BudgetScreen(state: UiState, budget: Budget, math: BudgetMath, onMonth: (YearMonth) -> Unit) {
    val summary = remember(budget, state.month) { math.summary(budget, state.month) }
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 96.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        item { MonthSwitcher(state.month, onMonth) }
        item {
            Card(Modifier.fillMaxWidth()) {
                Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    val remaining = summary.totalRemainingCents
                    Text(if (remaining >= 0) "Left this month" else "Over budget", style = MaterialTheme.typography.labelLarge)
                    Text(
                        Money.format(abs(remaining)),
                        style = MaterialTheme.typography.displaySmall,
                        fontWeight = FontWeight.SemiBold,
                        color = if (remaining < 0) OverColor else MaterialTheme.colorScheme.onSurface,
                    )
                    LinearProgressIndicator(progress = { summary.progress.toFloat() }, modifier = Modifier.fillMaxWidth())
                    Text(
                        "Spent ${Money.format(summary.totalSpentCents)} of ${Money.format(summary.totalLimitCents)}",
                        style = MaterialTheme.typography.bodyMedium,
                    )
                    summary.leftToAssignCents?.let {
                        Text(
                            if (it >= 0) "${Money.format(it)} of income left to assign"
                            else "Planned ${Money.format(-it)} more than income",
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                }
            }
        }
        item { Text("Categories", style = MaterialTheme.typography.titleMedium) }
        items(summary.categories, key = { it.recordName ?: it.name }) { CategoryRow(it) }
        if (summary.spentBySpender.isNotEmpty()) {
            item { Spacer(Modifier.height(4.dp)); Text("Who spent what", style = MaterialTheme.typography.titleMedium) }
            items(summary.spentBySpender.entries.sortedByDescending { it.value }.toList(), key = { "spender-" + it.key }) { (name, cents) ->
                Row(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
                    Text(name, Modifier.weight(1f))
                    Text(Money.format(cents))
                }
            }
        }
    }
}

@Composable
private fun CategoryRow(row: CategorySummary) {
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(row.emoji)
            Spacer(Modifier.width(8.dp))
            Text(row.name, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
            if (row.availableCents > 0 || row.isOver) {
                Text(
                    if (row.isOver) "${Money.format(-row.remainingCents)} over" else "${Money.format(row.remainingCents)} left",
                    color = if (row.isOver) OverColor else MaterialTheme.colorScheme.onSurface,
                    style = MaterialTheme.typography.bodyMedium,
                )
            } else {
                Text(Money.format(row.spentCents), style = MaterialTheme.typography.bodyMedium)
            }
        }
        if (row.availableCents > 0 || row.isOver) {
            LinearProgressIndicator(
                progress = { row.progress.toFloat() },
                modifier = Modifier.fillMaxWidth(),
                color = if (row.isOver) OverColor else MaterialTheme.colorScheme.primary,
            )
            val carry = if (row.carryCents != 0L) " (includes ${Money.format(row.carryCents)} rolled over)" else ""
            Text(
                "${Money.format(row.spentCents)} of ${Money.format(row.availableCents)}$carry",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
