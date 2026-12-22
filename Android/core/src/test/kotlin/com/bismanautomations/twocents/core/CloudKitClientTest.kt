package com.bismanautomations.twocents.core

import com.bismanautomations.twocents.core.cloudkit.CloudKitClient
import com.bismanautomations.twocents.core.cloudkit.CloudKitConfig
import com.bismanautomations.twocents.core.cloudkit.CloudKitException
import com.bismanautomations.twocents.core.cloudkit.Database
import com.bismanautomations.twocents.core.cloudkit.InMemoryTokenStore
import com.bismanautomations.twocents.core.cloudkit.SignInRequiredException
import com.bismanautomations.twocents.core.cloudkit.ZoneID
import com.bismanautomations.twocents.core.model.CoreDataRecords
import com.bismanautomations.twocents.core.model.ExpenseDraft
import com.bismanautomations.twocents.core.sync.BudgetSync
import com.bismanautomations.twocents.core.sync.InMemoryCache
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mockwebserver3.Dispatcher
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import mockwebserver3.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.time.Instant

class CloudKitClientTest {
    private val server = MockWebServer()
    private val requests = mutableListOf<RecordedRequest>()
    private var routes: (RecordedRequest) -> MockResponse = { MockResponse.Builder().code(404).build() }
    private val tokens = InMemoryTokenStore()
    private lateinit var client: CloudKitClient

    private fun json(body: String, code: Int = 200, nextToken: String? = "next-token") =
        MockResponse.Builder().code(code).body(body).apply {
            nextToken?.let { addHeader(CloudKitClient.WEB_AUTH_TOKEN_HEADER, it) }
        }.build()

    @Before
    fun setUp() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                requests += request
                return routes(request)
            }
        }
        server.start()
        val config = CloudKitConfig("iCloud.com.example.app", "development", "api+token/=", server.url("/").toString().trimEnd('/'))
        client = CloudKitClient(config, tokens)
    }

    @After
    fun tearDown() = server.close()

    private fun RecordedRequest.path() = url.encodedPath
    private fun RecordedRequest.bodyJson() = Json.parseToJsonElement(body!!.utf8()).jsonObject

    @Test
    fun callbackSchemeIsTheLowercasedContainer() {
        assertEquals("cloudkit-icloud.com.example.app", CloudKitConfig("iCloud.com.Example.app", "production", "x").callbackScheme)
    }

    @Test
    fun signInReturnsApplesPageAndReadsTheCallback() = runTest {
        routes = { json("""{"serverErrorCode":"AUTHENTICATION_REQUIRED","redirectURL":"https://idmsa.example/signin"}""", 421, null) }
        assertEquals("https://idmsa.example/signin", client.signInURL())
        assertTrue(requests.single().url.encodedQuery!!.contains("ckAPIToken=api%2Btoken%2F%3D"))

        assertFalse(client.completeSignIn("cloudkit-icloud.com.example.app://?error=cancelled"))
        assertTrue(client.completeSignIn("cloudkit-icloud.com.example.app://cb?ckWebAuthToken=ab+c%2Fd%3D"))
        assertEquals("ab+c/d=", tokens.webAuthToken)
        assertEquals("s1", CloudKitClient.tokenFromCallback("cloudkit-icloud.com.example.app://signin?ckSession=s1"))
    }

    @Test
    fun everyResponseBringsTheNextToken() = runTest {
        tokens.webAuthToken = "first"
        routes = { json("""{"userRecordName":"_user1"}""") }
        assertEquals("_user1", client.callerRecordName())
        assertTrue(requests.last().url.encodedQuery!!.contains("ckWebAuthToken=first"))
        assertEquals("next-token", tokens.webAuthToken)
    }

    @Test
    fun anExpiredTokenAsksToSignInAgain() = runTest {
        tokens.webAuthToken = "old"
        routes = { json("""{"serverErrorCode":"AUTHENTICATION_REQUIRED","redirectURL":"https://x"}""", 421, null) }
        try {
            client.listZones(Database.PRIVATE)
            error("expected sign-in")
        } catch (e: SignInRequiredException) {
            assertEquals("https://x", e.redirectURL)
        }
        assertNull(tokens.webAuthToken)
    }

    @Test
    fun modifyReportsARecordError() = runTest {
        tokens.webAuthToken = "t"
        routes = { json("""{"records":[{"recordName":"E1","serverErrorCode":"ACCESS_DENIED","reason":"read only"}]}""") }
        try {
            client.modify(Database.SHARED, ZoneID("z", "_owner"), emptyList())
            error("expected failure")
        } catch (e: CloudKitException) {
            assertEquals("ACCESS_DENIED", e.code)
        }
    }

    @Test
    fun syncFindsOwnAndSharedBudgetsAndSavesAnExpense() = runTest {
        tokens.webAuthToken = "t"
        val sharedZone = "com.apple.coredata.cloudkit.share.ABC"
        routes = { r ->
            when {
                r.path().endsWith("/private/zones/list") -> json(
                    """{"zones":[{"zoneID":{"zoneName":"_defaultZone"}},{"zoneID":{"zoneName":"com.apple.coredata.cloudkit.zone","ownerRecordName":"_me"},"syncToken":"p1"}]}""",
                )
                r.path().endsWith("/shared/zones/list") -> json(
                    """{"zones":[{"zoneID":{"zoneName":"$sharedZone","ownerRecordName":"_spouse"},"syncToken":"s1"}]}""",
                )
                r.path().endsWith("/private/changes/zone") -> json("""{"zones":[{"zoneID":{"zoneName":"com.apple.coredata.cloudkit.zone"},"syncToken":"p1","moreComing":false,"records":[]}]}""")
                r.path().endsWith("/shared/changes/zone") -> {
                    val token = r.bodyJson()["zones"]!!.let { it as JsonArray }[0].jsonObject["syncToken"]?.jsonPrimitive?.content
                    if (token == null) json(
                        """{"zones":[{"zoneID":{"zoneName":"$sharedZone","ownerRecordName":"_spouse"},"syncToken":"s0","moreComing":true,"records":[${Fixtures.household},${Fixtures.groceries}]}]}""",
                    ) else json(
                        """{"zones":[{"zoneID":{"zoneName":"$sharedZone","ownerRecordName":"_spouse"},"syncToken":"s1","moreComing":false,"records":[${Fixtures.expense("E1", 500, "C1", "2026-12-01")},{"recordName":"C1","deleted":true}]}]}""",
                    )
                }
                r.path().endsWith("/shared/records/modify") -> {
                    val record = (r.bodyJson()["operations"] as JsonArray)[0].jsonObject["record"]!!.jsonObject
                    json("""{"records":[${record.toString().dropLast(1)},"recordChangeTag":"new"}]}""")
                }
                else -> json("{}", 404)
            }
        }
        val cache = InMemoryCache()
        val sync = BudgetSync(client, cache)
        sync.refresh()

        val budget = sync.budgets.value.single()
        assertTrue(budget.household.isShared)
        assertEquals("_spouse", budget.household.zone.zoneID.ownerRecordName)
        assertEquals(listOf("E1"), budget.expenses.map { it.recordName })
        assertTrue(budget.categories.isEmpty()) // C1 was deleted on the second page

        val draft = ExpenseDraft(1234, "Hy-Vee", "", Instant.parse("2026-12-20T18:00:00Z"), "C9", "Sam")
        sync.saveExpense(budget, draft)
        val modify = requests.last { it.path().endsWith("/records/modify") }.bodyJson()
        assertEquals("_spouse", modify["zoneID"]!!.jsonObject["ownerRecordName"]!!.jsonPrimitive.content)
        val ops = modify["operations"] as JsonArray
        assertEquals(2, ops.size) // the expense and a new merchant rule
        val fields = ops[0].jsonObject["record"]!!.jsonObject["fields"]!!.jsonObject
        assertEquals("CD_Expense", ops[0].jsonObject["record"]!!.jsonObject["recordType"]!!.jsonPrimitive.content)
        assertEquals("1234", fields["CD_amountCents"]!!.jsonObject["value"]!!.jsonPrimitive.content)
        assertEquals("H1", fields["CD_household"]!!.jsonObject["value"]!!.jsonPrimitive.content)
        assertEquals("C9", fields["CD_category"]!!.jsonObject["value"]!!.jsonPrimitive.content)
        assertEquals("TIMESTAMP", fields["CD_date"]!!.jsonObject["type"]!!.jsonPrimitive.content)
        assertFalse(fields.containsKey("CD_note")) // blank text stays nil
        assertEquals(2, sync.budgets.value.single().expenses.size)

        // A fresh start reads the cache and skips zones whose token hasn't changed.
        val before = requests.size
        val reloaded = BudgetSync(client, cache)
        assertEquals(2, reloaded.budgets.value.single().expenses.size)
        reloaded.refresh()
        assertEquals(2, requests.size - before) // just the two zone lists
    }

    @Test
    fun newRecordNamesFollowTheZonesStyle() {
        assertTrue(CoreDataRecords.newRecordName("Expense", listOf("CD_Expense_A", "CD_Household_B")).startsWith("CD_Expense_"))
        assertFalse(CoreDataRecords.newRecordName("Expense", listOf("A1B2", "C3D4")).startsWith("CD_"))
    }
}
