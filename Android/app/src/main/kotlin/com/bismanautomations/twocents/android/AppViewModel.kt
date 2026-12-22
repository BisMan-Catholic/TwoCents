package com.bismanautomations.twocents.android

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.bismanautomations.twocents.android.data.AppGraph
import com.bismanautomations.twocents.core.budget.BudgetMath
import com.bismanautomations.twocents.core.cloudkit.CloudKitException
import com.bismanautomations.twocents.core.cloudkit.SignInRequiredException
import com.bismanautomations.twocents.core.model.Budget
import com.bismanautomations.twocents.core.model.Expense
import com.bismanautomations.twocents.core.model.ExpenseDraft
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.io.IOException
import java.time.YearMonth

data class UiState(
    val configured: Boolean,
    val signedIn: Boolean,
    val syncing: Boolean = false,
    val signingIn: Boolean = false,
    val message: String? = null,
    val budgets: List<Budget> = emptyList(),
    val selectedKey: String? = null,
    val month: YearMonth = YearMonth.now(),
    val spenderName: String = "",
    val environment: String = "production",
) {
    val budget: Budget?
        get() = budgets.firstOrNull { key(it) == selectedKey } ?: budgets.firstOrNull()

    companion object {
        fun key(budget: Budget) = budget.household.zone.key + "#" + budget.household.recordName
    }
}

/**
 * [storeScreenshots] shows [StoreScreenshotData]'s made-up budget instead of iCloud (debug builds
 * only, for the Google Play listing screenshots): nothing is read from or written to iCloud.
 */
class AppViewModel(private val graph: AppGraph, private val storeScreenshots: Boolean = false) : ViewModel() {
    private val _state = MutableStateFlow(
        if (storeScreenshots) {
            UiState(
                configured = true,
                signedIn = true,
                spenderName = StoreScreenshotData.SPENDER,
                budgets = listOf(StoreScreenshotData.budget()),
            )
        } else {
            UiState(
                configured = graph.config.isConfigured,
                signedIn = graph.client.isSignedIn,
                spenderName = graph.settings.spenderName,
                selectedKey = graph.settings.selectedBudget,
                environment = graph.config.environment,
                budgets = graph.sync.budgets.value,
            )
        },
    )
    val state: StateFlow<UiState> = _state.asStateFlow()

    /** Pages to open in a browser tab (Apple's sign-in page). */
    private val _openUrl = Channel<String>(Channel.BUFFERED)
    val openUrl = _openUrl.receiveAsFlow()

    val math = BudgetMath()

    init {
        if (!storeScreenshots) {
            viewModelScope.launch {
                graph.sync.budgets.collect { budgets -> _state.update { it.copy(budgets = budgets) } }
            }
            if (graph.client.isSignedIn) refresh()
        }
    }

    fun startSignIn() {
        if (storeScreenshots || !graph.config.isConfigured) return
        viewModelScope.launch {
            _state.update { it.copy(signingIn = true, message = null) }
            try {
                val url = graph.client.signInURL()
                graph.settings.signInStartedAt = System.currentTimeMillis()
                _openUrl.send(url)
            } catch (e: IOException) {
                _state.update { it.copy(message = describe(e)) }
            } finally {
                _state.update { it.copy(signingIn = false) }
            }
        }
    }

    /** Apple's page sent the person back with (or without) a token. */
    fun completeSignIn(callbackURL: String) {
        if (storeScreenshots) return
        val started = graph.settings.signInStartedAt
        graph.settings.signInStartedAt = 0
        if (started == 0L || System.currentTimeMillis() - started > SIGN_IN_WINDOW_MS) {
            // A callback nobody asked for: ignore it.
            return
        }
        if (!graph.client.completeSignIn(callbackURL)) {
            _state.update { it.copy(message = "Apple didn't finish the sign-in. Try again.") }
            return
        }
        _state.update { it.copy(signedIn = true, message = null) }
        refresh()
    }

    fun refresh() {
        if (storeScreenshots || _state.value.syncing) return
        viewModelScope.launch {
            _state.update { it.copy(syncing = true) }
            try {
                graph.sync.refresh()
                _state.update { it.copy(message = null) }
            } catch (e: IOException) {
                handle(e)
            } finally {
                _state.update { it.copy(syncing = false) }
            }
        }
    }

    fun signOut() {
        if (storeScreenshots) return
        graph.client.signOut()
        graph.sync.clear()
        _state.update { it.copy(signedIn = false, budgets = emptyList(), message = null) }
    }

    fun selectBudget(budget: Budget) {
        val key = UiState.key(budget)
        if (!storeScreenshots) graph.settings.selectedBudget = key
        _state.update { it.copy(selectedKey = key) }
    }

    fun setSpenderName(name: String) {
        if (!storeScreenshots) graph.settings.spenderName = name
        _state.update { it.copy(spenderName = name) }
    }

    fun showMonth(month: YearMonth) = _state.update { it.copy(month = month) }

    fun dismissMessage() = _state.update { it.copy(message = null) }

    /** Saves an expense; calls [done] once iCloud has it. */
    fun saveExpense(draft: ExpenseDraft, existing: Expense?, done: () -> Unit) {
        if (storeScreenshots) return done()
        val budget = _state.value.budget ?: return
        viewModelScope.launch {
            _state.update { it.copy(syncing = true) }
            try {
                graph.sync.saveExpense(budget, draft, existing)
                done()
            } catch (e: IOException) {
                handle(e)
            } finally {
                _state.update { it.copy(syncing = false) }
            }
        }
    }

    fun deleteExpense(expense: Expense, done: () -> Unit) {
        if (storeScreenshots) return done()
        val budget = _state.value.budget ?: return
        viewModelScope.launch {
            _state.update { it.copy(syncing = true) }
            try {
                graph.sync.deleteExpense(budget, expense)
                done()
            } catch (e: IOException) {
                handle(e)
            } finally {
                _state.update { it.copy(syncing = false) }
            }
        }
    }

    private companion object {
        const val SIGN_IN_WINDOW_MS = 15 * 60 * 1000L
    }

    private fun handle(e: IOException) {
        if (e is SignInRequiredException) {
            _state.update { it.copy(signedIn = false, message = "Your Apple ID sign-in ended. Sign in again to keep syncing.") }
        } else {
            _state.update { it.copy(message = describe(e)) }
        }
    }

    private fun describe(e: IOException): String = when {
        e is CloudKitException && e.code == "ACCESS_DENIED" ->
            "iCloud says you can only view this budget. Ask the owner to give you permission to make changes."
        e is CloudKitException && e.code == "QUOTA_EXCEEDED" -> "The budget owner's iCloud storage is full."
        e is CloudKitException && e.code == "THROTTLED" -> "iCloud is busy. Try again in a minute."
        e is CloudKitException -> "iCloud couldn't do that (${e.message})."
        else -> "Couldn't reach iCloud. Check your connection and try again."
    }
}
