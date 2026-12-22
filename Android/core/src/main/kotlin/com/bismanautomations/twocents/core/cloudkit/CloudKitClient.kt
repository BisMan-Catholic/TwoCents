package com.bismanautomations.twocents.core.cloudkit

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.net.URI
import java.net.URLDecoder
import java.net.URLEncoder

/**
 * The iCloud container and API token the app talks to.
 *
 * The API token is made in the CloudKit Console (Tokens & Keys). Its Sign In Callback must
 * be a URL Redirect to [callbackScheme]`://…`, which the Android app catches.
 */
data class CloudKitConfig(
    val containerID: String,
    val environment: String,
    val apiToken: String,
    val baseURL: String = "https://api.apple-cloudkit.com",
) {
    /** CloudKit only accepts https:// or this scheme for a sign-in callback. */
    val callbackScheme: String get() = "cloudkit-" + containerID.lowercase()

    val isConfigured: Boolean get() = apiToken.isNotBlank()
}

/** Keeps the Apple ID web auth token, which changes after every request. */
interface TokenStore {
    var webAuthToken: String?
}

class InMemoryTokenStore(override var webAuthToken: String? = null) : TokenStore

/** The person needs to sign in with their Apple ID (again). [redirectURL] opens Apple's page. */
class SignInRequiredException(val redirectURL: String?) : IOException("Sign in with your Apple ID")

/** CloudKit refused the request; [code] is its `serverErrorCode`. */
class CloudKitException(val code: String?, val reason: String?, val httpStatus: Int) :
    IOException(listOfNotNull(code, reason).joinToString(": ").ifEmpty { "CloudKit error $httpStatus" })

data class ZoneInfo(val zoneID: ZoneID, val syncToken: String?)

data class ZoneChanges(
    val zoneID: ZoneID,
    val records: List<CKRecord>,
    val syncToken: String?,
    val moreComing: Boolean,
)

/**
 * A small client for CloudKit Web Services: sign in, list zones, fetch zone changes and
 * modify records. Only what Two Cents needs.
 */
class CloudKitClient(
    private val config: CloudKitConfig,
    private val tokens: TokenStore,
    private val http: OkHttpClient = OkHttpClient(),
) {
    private val json = Json { ignoreUnknownKeys = true }

    // The web auth token is single-use: every response brings the next one. Send one
    // request at a time so two requests never spend the same token.
    private val mutex = Mutex()

    val isSignedIn: Boolean get() = !tokens.webAuthToken.isNullOrBlank()

    /** Starts sign-in: returns the Apple page to open in a browser tab. */
    suspend fun signInURL(): String {
        tokens.webAuthToken = null
        return try {
            request(Database.PUBLIC, "users/caller", null)
            throw CloudKitException("NO_REDIRECT", "CloudKit didn't ask for a sign-in", 200)
        } catch (e: SignInRequiredException) {
            e.redirectURL ?: throw CloudKitException("NO_REDIRECT", "CloudKit gave no sign-in page", 421)
        }
    }

    /**
     * Finishes sign-in from the callback URL Apple redirected to (it carries
     * `ckWebAuthToken`). Returns false if the URL has no token (the person cancelled).
     */
    fun completeSignIn(callbackURL: String): Boolean {
        val token = tokenFromCallback(callbackURL) ?: return false
        tokens.webAuthToken = token
        return true
    }

    /** The signed-in user's record name, which also proves the token works. */
    suspend fun callerRecordName(): String? =
        request(Database.PUBLIC, "users/caller", null)["userRecordName"]?.jsonPrimitive?.contentOrNull

    fun signOut() {
        tokens.webAuthToken = null
    }

    suspend fun listZones(database: Database): List<ZoneInfo> {
        val response = request(database, "zones/list", null)
        val zones = response["zones"] as? JsonArray ?: return emptyList()
        return zones.mapNotNull { element ->
            val obj = element as? JsonObject ?: return@mapNotNull null
            if (obj["serverErrorCode"] != null) return@mapNotNull null
            val id = obj.obj("zoneID") ?: return@mapNotNull null
            ZoneInfo(ZoneID.fromJson(id), obj["syncToken"]?.jsonPrimitive?.contentOrNull)
        }
    }

    /** One page of changes in a zone since [syncToken] (null = everything). */
    suspend fun zoneChanges(
        database: Database,
        zone: ZoneID,
        syncToken: String?,
        resultsLimit: Int = 200,
    ): ZoneChanges {
        val body = buildJsonObject {
            put("zones", buildJsonArray {
                add(buildJsonObject {
                    put("zoneID", zone.toJson())
                    syncToken?.let { put("syncToken", it) }
                    put("resultsLimit", resultsLimit)
                })
            })
            put("resultsLimit", resultsLimit)
        }
        val response = request(database, "changes/zone", body)
        val entry = (response["zones"] as? JsonArray)?.firstOrNull() as? JsonObject
            ?: throw CloudKitException("BAD_RESPONSE", "No zone in the response", 200)
        entry["serverErrorCode"]?.jsonPrimitive?.contentOrNull?.let {
            throw CloudKitException(it, entry["reason"]?.jsonPrimitive?.contentOrNull, 200)
        }
        val records = (entry["records"] as? JsonArray).orEmpty().mapNotNull { element ->
            val obj = element as? JsonObject ?: return@mapNotNull null
            if (obj["serverErrorCode"] != null) null else CKRecord.fromJson(obj)
        }
        return ZoneChanges(
            zoneID = entry.obj("zoneID")?.let(ZoneID::fromJson) ?: zone,
            records = records,
            syncToken = entry["syncToken"]?.jsonPrimitive?.contentOrNull,
            moreComing = entry["moreComing"]?.jsonPrimitive?.booleanOrNull == true,
        )
    }

    /** Saves changes in one zone, all or nothing. Returns the saved records. */
    suspend fun modify(database: Database, zone: ZoneID, operations: List<RecordOperation>): List<CKRecord> {
        val body = buildJsonObject {
            put("operations", JsonArray(operations.map { it.toJson() }))
            put("zoneID", zone.toJson())
            put("atomic", true)
        }
        val response = request(database, "records/modify", body)
        val records = (response["records"] as? JsonArray).orEmpty().map { it as JsonObject }
        records.firstOrNull { it["serverErrorCode"] != null }?.let {
            throw CloudKitException(
                it["serverErrorCode"]?.jsonPrimitive?.contentOrNull,
                it["reason"]?.jsonPrimitive?.contentOrNull,
                200,
            )
        }
        return records.map(CKRecord::fromJson)
    }

    // MARK: - Requests

    private fun url(database: Database, subpath: String): HttpUrl {
        val builder = config.baseURL.toHttpUrl().newBuilder()
            .addPathSegments("database/1")
            .addPathSegment(config.containerID)
            .addPathSegment(config.environment)
            .addPathSegment(database.path)
            .addPathSegments(subpath)
            .addEncodedQueryParameter("ckAPIToken", encode(config.apiToken))
        tokens.webAuthToken?.takeIf { it.isNotBlank() }?.let {
            builder.addEncodedQueryParameter("ckWebAuthToken", encode(it))
        }
        return builder.build()
    }

    private suspend fun request(database: Database, subpath: String, body: JsonObject?): JsonObject =
        mutex.withLock {
            withContext(Dispatchers.IO) {
                val builder = Request.Builder().url(url(database, subpath))
                if (body != null) {
                    builder.post(body.toString().toRequestBody("application/json; charset=utf-8".toMediaType()))
                }
                http.newCall(builder.build()).execute().use { response ->
                    // Every response may carry the next web auth token; the old one is spent.
                    response.header(WEB_AUTH_TOKEN_HEADER)?.takeIf { it.isNotBlank() }?.let {
                        tokens.webAuthToken = it
                    }
                    val text = response.body.string()
                    val parsed = runCatching { json.parseToJsonElement(text) as? JsonObject }.getOrNull()
                        ?: JsonObject(emptyMap())
                    val code = parsed["serverErrorCode"]?.jsonPrimitive?.contentOrNull
                    if (response.code == 421 || code == "AUTHENTICATION_REQUIRED") {
                        tokens.webAuthToken = null
                        throw SignInRequiredException(parsed["redirectURL"]?.jsonPrimitive?.contentOrNull)
                    }
                    if (!response.isSuccessful || code != null) {
                        throw CloudKitException(code, parsed["reason"]?.jsonPrimitive?.contentOrNull, response.code)
                    }
                    parsed
                }
            }
        }

    companion object {
        const val WEB_AUTH_TOKEN_HEADER = "X-Apple-CloudKit-Web-Auth-Token"

        /** CloudKit wants `+`, `/` and `=` percent-encoded in tokens. */
        fun encode(value: String): String = URLEncoder.encode(value, Charsets.UTF_8)

        fun tokenFromCallback(callbackURL: String): String? {
            val query = runCatching { URI(callbackURL).rawQuery }.getOrNull()
                ?: callbackURL.substringAfter('?', "").substringBefore('#')
            return query.split('&')
                .map { it.split('=', limit = 2) }
                // Apple has also been seen sending the token as ckSession.
                .let { pairs -> pairs.firstOrNull { it.size == 2 && it[0] == "ckWebAuthToken" } ?: pairs.firstOrNull { it.size == 2 && it[0] == "ckSession" } }
                // A bare + in the token is a plus sign, not a space.
                ?.let { URLDecoder.decode(it[1].replace("+", "%2B"), Charsets.UTF_8) }
                ?.takeIf { it.isNotBlank() }
        }
    }
}
