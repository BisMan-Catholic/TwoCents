package com.bismanautomations.twocents.core.sync

import com.bismanautomations.twocents.core.cloudkit.CKRecord
import com.bismanautomations.twocents.core.cloudkit.CloudKitClient
import com.bismanautomations.twocents.core.cloudkit.CloudKitException
import com.bismanautomations.twocents.core.cloudkit.Database
import com.bismanautomations.twocents.core.cloudkit.RecordOperation
import com.bismanautomations.twocents.core.cloudkit.ZoneID
import com.bismanautomations.twocents.core.model.Budget
import com.bismanautomations.twocents.core.model.CoreDataRecords
import com.bismanautomations.twocents.core.model.ExpenseDraft
import com.bismanautomations.twocents.core.model.Expense
import com.bismanautomations.twocents.core.model.ZoneRef
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/** Where the downloaded records are kept between launches (a file on Android). */
interface CacheStorage {
    fun read(): String?
    fun write(text: String)
    fun clear()
}

class InMemoryCache(private var text: String? = null) : CacheStorage {
    override fun read() = text
    override fun write(text: String) { this.text = text }
    override fun clear() { text = null }
}

/**
 * Keeps a local copy of the Core Data zones in iCloud and turns them into budgets.
 *
 * Budgets you created live in your private database (in Core Data's zone, or in its own
 * `com.apple.coredata.cloudkit.share.…` zone once shared). A budget your spouse shared with
 * you is a zone in your shared database. Core Data shares the whole zone, so a record
 * Android adds to that zone is shared too.
 */
class BudgetSync(
    private val client: CloudKitClient,
    private val cache: CacheStorage,
) {
    private class ZoneState(val ref: ZoneRef, var syncToken: String?, val records: MutableMap<String, CKRecord>)

    private val zones = linkedMapOf<String, ZoneState>()
    private val mutex = Mutex()
    private val json = Json { ignoreUnknownKeys = true }

    private val _budgets = MutableStateFlow<List<Budget>>(emptyList())
    val budgets: StateFlow<List<Budget>> = _budgets.asStateFlow()

    init {
        load()
    }

    /** Downloads what changed since last time in every Two Cents zone. */
    suspend fun refresh() = mutex.withLock {
        val seen = mutableSetOf<String>()
        for (database in listOf(Database.PRIVATE, Database.SHARED)) {
            for (info in client.listZones(database)) {
                if (!isCoreDataZone(info.zoneID)) continue
                val ref = ZoneRef(database, info.zoneID)
                seen += ref.key
                val state = zones.getOrPut(ref.key) { ZoneState(ref, null, linkedMapOf()) }
                // Nothing new in the zone since last time.
                if (state.syncToken != null && state.syncToken == info.syncToken) continue
                fetchChanges(state)
            }
        }
        // A zone that's gone was deleted, or the budget was un-shared with you.
        zones.keys.retainAll(seen)
        publish()
        save()
    }

    private suspend fun fetchChanges(state: ZoneState) {
        var token = state.syncToken
        while (true) {
            val page = try {
                client.zoneChanges(state.ref.database, state.ref.zoneID, token)
            } catch (e: CloudKitException) {
                // An expired change token: start that zone over.
                if (token != null && e.code in RESET_CODES) {
                    state.records.clear()
                    token = null
                    continue
                }
                throw e
            }
            for (record in page.records) {
                if (record.deleted) state.records.remove(record.recordName)
                else state.records[record.recordName] = record
            }
            token = page.syncToken ?: token
            if (!page.moreComing) break
        }
        state.syncToken = token
    }

    /** Adds an expense, or saves changes to [existing]. */
    suspend fun saveExpense(budget: Budget, draft: ExpenseDraft, existing: Expense? = null) = mutex.withLock {
        val state = zones[budget.household.zone.key] ?: throw IllegalStateException("That budget isn't downloaded yet")
        val isNew = existing == null
        val recordName = existing?.recordName
            ?: CoreDataRecords.newRecordName(CoreDataRecords.EXPENSE, state.records.keys)
        val fields = CoreDataRecords.expenseFields(draft, budget.household.recordName, isNew)
        val record = CKRecord(recordName, CoreDataRecords.recordType(CoreDataRecords.EXPENSE), fields = fields)
        val operations = mutableListOf(if (isNew) RecordOperation.create(record) else RecordOperation.forceUpdate(record))
        learnOperation(budget, draft, state)?.let { operations += it }

        val saved = client.modify(state.ref.database, state.ref.zoneID, operations)
        for (savedRecord in saved) {
            val previous = state.records[savedRecord.recordName]
            // forceUpdate answers with the whole record; keep any fields it leaves out.
            state.records[savedRecord.recordName] = if (previous != null) {
                savedRecord.copy(fields = previous.fields + savedRecord.fields)
            } else savedRecord
        }
        publish()
        save()
    }

    /** Remembers the merchant's category, like the iPhone app does when you log one. */
    private fun learnOperation(budget: Budget, draft: ExpenseDraft, state: ZoneState): RecordOperation? {
        val category = draft.categoryRecordName ?: return null
        val key = Budget.merchantKey(draft.merchant)
        if (key.isEmpty()) return null
        val rule = budget.rule(draft.merchant)
        if (rule?.categoryRecordName == category) return null
        val recordName = rule?.recordName ?: CoreDataRecords.newRecordName(CoreDataRecords.MERCHANT_RULE, state.records.keys)
        val fields = CoreDataRecords.merchantRuleFields(key, category, budget.household.recordName, isNew = rule == null)
        val record = CKRecord(recordName, CoreDataRecords.recordType(CoreDataRecords.MERCHANT_RULE), fields = fields)
        return if (rule == null) RecordOperation.create(record) else RecordOperation.forceUpdate(record)
    }

    suspend fun deleteExpense(budget: Budget, expense: Expense) = mutex.withLock {
        val state = zones[budget.household.zone.key] ?: return@withLock
        client.modify(state.ref.database, state.ref.zoneID, listOf(RecordOperation.forceDelete(expense.recordName)))
        state.records.remove(expense.recordName)
        publish()
        save()
    }

    /** Forgets everything downloaded (for sign-out). */
    fun clear() {
        zones.clear()
        cache.clear()
        _budgets.value = emptyList()
    }

    private fun publish() {
        _budgets.value = zones.values.flatMap { CoreDataRecords.budgets(it.records.values, it.ref) }
            .sortedWith(compareBy({ !it.household.isShared }, { it.household.createdAt }))
    }

    // MARK: - Cache

    private fun save() {
        val text = buildJsonObject {
            put("version", CACHE_VERSION)
            put("zones", buildJsonArray {
                for (zone in zones.values) {
                    add(buildJsonObject {
                        put("database", zone.ref.database.path)
                        put("zoneID", zone.ref.zoneID.toJson())
                        zone.syncToken?.let { put("syncToken", it) }
                        put("records", JsonArray(zone.records.values.map { it.toJson() }))
                    })
                }
            })
        }.toString()
        cache.write(text)
    }

    private fun load() {
        val text = cache.read() ?: return
        runCatching {
            val root = json.parseToJsonElement(text) as JsonObject
            if (root["version"]?.jsonPrimitive?.contentOrNull != CACHE_VERSION.toString()) return
            for (element in root["zones"] as JsonArray) {
                val obj = element as JsonObject
                val database = Database.entries.first { it.path == obj["database"]!!.jsonPrimitive.content }
                val ref = ZoneRef(database, ZoneID.fromJson(obj["zoneID"] as JsonObject))
                val records = (obj["records"] as JsonArray).map { CKRecord.fromJson(it as JsonObject) }
                zones[ref.key] = ZoneState(
                    ref,
                    obj["syncToken"]?.jsonPrimitive?.contentOrNull,
                    records.associateByTo(linkedMapOf()) { it.recordName },
                )
            }
            publish()
        }.onFailure {
            zones.clear()
            cache.clear()
        }
    }

    companion object {
        private const val CACHE_VERSION = 1
        private val RESET_CODES = setOf("CHANGE_TOKEN_EXPIRED", "ZONE_NOT_FOUND", "BAD_REQUEST")

        /** Core Data's own zone, and the zones it makes for shared budgets. */
        fun isCoreDataZone(zone: ZoneID) = zone.zoneName.startsWith("com.apple.coredata.cloudkit")
    }
}
