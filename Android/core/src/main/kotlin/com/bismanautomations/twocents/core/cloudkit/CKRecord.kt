package com.bismanautomations.twocents.core.cloudkit

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put

/** Which CloudKit database a zone lives in. */
enum class Database(val path: String) {
    /** Your own records, including budgets you created and shared. */
    PRIVATE("private"),

    /** Records other people shared with you, like a budget your spouse created. */
    SHARED("shared"),

    PUBLIC("public"),
}

/** A record zone. Shared zones also carry the owner's user record name. */
@Serializable
data class ZoneID(
    val zoneName: String,
    val ownerRecordName: String? = null,
) {
    fun toJson(): JsonObject = buildJsonObject {
        put("zoneName", zoneName)
        ownerRecordName?.let { put("ownerRecordName", it) }
    }

    companion object {
        fun fromJson(json: JsonObject): ZoneID = ZoneID(
            zoneName = json["zoneName"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            ownerRecordName = json["ownerRecordName"]?.jsonPrimitive?.contentOrNull,
        )
    }
}

/** A field value in CloudKit Web Services' `{ "value": …, "type": … }` form. */
sealed interface CKValue {
    data class Text(val value: String) : CKValue
    data class Int64(val value: Long) : CKValue
    data class Real(val value: Double) : CKValue

    /** Milliseconds since 1970. */
    data class Timestamp(val millis: Long) : CKValue

    /** Base64 bytes, kept encoded. */
    data class Bytes(val base64: String) : CKValue

    /** An asset: CloudKit gives a download URL that works for a short while. */
    data class Asset(val downloadURL: String?, val size: Long?) : CKValue

    /** Any type the app doesn't use (locations, references, lists). Kept as raw JSON. */
    data class Other(val type: String?, val raw: JsonElement) : CKValue

    fun toJson(): JsonObject = when (this) {
        is Text -> buildJsonObject { put("value", value); put("type", "STRING") }
        is Int64 -> buildJsonObject { put("value", value); put("type", "INT64") }
        is Real -> buildJsonObject { put("value", value); put("type", "DOUBLE") }
        is Timestamp -> buildJsonObject { put("value", millis); put("type", "TIMESTAMP") }
        is Bytes -> buildJsonObject { put("value", base64); put("type", "BYTES") }
        is Asset -> buildJsonObject {
            put("value", buildJsonObject {
                downloadURL?.let { put("downloadURL", it) }
                size?.let { put("size", it) }
            })
            put("type", "ASSETID")
        }
        is Other -> buildJsonObject { put("value", raw); type?.let { put("type", it) } }
    }

    companion object {
        fun fromJson(json: JsonElement): CKValue {
            val obj = json as? JsonObject ?: return Other(null, json)
            val type = obj["type"]?.jsonPrimitive?.contentOrNull
            val value = obj["value"] ?: JsonNull
            val primitive = value as? JsonPrimitive
            return when (type) {
                "STRING" -> primitive?.contentOrNull?.let { Text(it) } ?: Other(type, value)
                "INT64" -> primitive?.longOrNull?.let { Int64(it) }
                    ?: primitive?.booleanOrNull?.let { Int64(if (it) 1 else 0) }
                    ?: primitive?.contentOrNull?.toLongOrNull()?.let { Int64(it) }
                    ?: Other(type, value)
                "DOUBLE" -> primitive?.doubleOrNull?.let { Real(it) } ?: Other(type, value)
                "TIMESTAMP" -> primitive?.longOrNull?.let { Timestamp(it) }
                    ?: primitive?.doubleOrNull?.let { Timestamp(it.toLong()) }
                    ?: Other(type, value)
                "BYTES" -> primitive?.contentOrNull?.let { Bytes(it) } ?: Other(type, value)
                "ASSETID" -> (value as? JsonObject)?.let {
                    Asset(
                        downloadURL = it["downloadURL"]?.jsonPrimitive?.contentOrNull,
                        size = it["size"]?.jsonPrimitive?.longOrNull,
                    )
                } ?: Other(type, value)
                // Some responses leave the type out: guess from the JSON value.
                null -> when {
                    primitive == null -> Other(null, value)
                    primitive.isString -> Text(primitive.content)
                    primitive.longOrNull != null -> Int64(primitive.longOrNull!!)
                    primitive.doubleOrNull != null -> Real(primitive.doubleOrNull!!)
                    else -> Other(null, value)
                }
                else -> Other(type, value)
            }
        }
    }
}

/**
 * A CloudKit record as Web Services sends it. Core Data's records keep their fields under
 * `CD_` names; see [com.bismanautomations.twocents.core.model.CoreDataRecords].
 */
data class CKRecord(
    val recordName: String,
    val recordType: String?,
    val recordChangeTag: String? = null,
    val fields: Map<String, CKValue> = emptyMap(),
    val deleted: Boolean = false,
    val modifiedMillis: Long? = null,
) {
    fun string(field: String): String? = (fields[field] as? CKValue.Text)?.value

    fun long(field: String): Long? = when (val v = fields[field]) {
        is CKValue.Int64 -> v.value
        is CKValue.Real -> v.value.toLong()
        is CKValue.Timestamp -> v.millis
        else -> null
    }

    fun double(field: String): Double? = when (val v = fields[field]) {
        is CKValue.Real -> v.value
        is CKValue.Int64 -> v.value.toDouble()
        else -> null
    }

    fun bool(field: String): Boolean? = long(field)?.let { it != 0L }

    fun timestamp(field: String): Long? = when (val v = fields[field]) {
        is CKValue.Timestamp -> v.millis
        is CKValue.Int64 -> v.value
        is CKValue.Real -> v.value.toLong()
        else -> null
    }

    fun toJson(): JsonObject = buildJsonObject {
        put("recordName", recordName)
        recordType?.let { put("recordType", it) }
        recordChangeTag?.let { put("recordChangeTag", it) }
        if (deleted) put("deleted", true)
        modifiedMillis?.let { put("modified", buildJsonObject { put("timestamp", it) }) }
        put("fields", JsonObject(fields.mapValues { it.value.toJson() }))
    }

    companion object {
        fun fromJson(json: JsonObject): CKRecord = CKRecord(
            recordName = json["recordName"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            recordType = json["recordType"]?.jsonPrimitive?.contentOrNull,
            recordChangeTag = json["recordChangeTag"]?.jsonPrimitive?.contentOrNull,
            fields = (json["fields"] as? JsonObject)?.mapValues { CKValue.fromJson(it.value) } ?: emptyMap(),
            deleted = json["deleted"]?.jsonPrimitive?.booleanOrNull == true,
            modifiedMillis = (json["modified"] as? JsonObject)?.get("timestamp")?.jsonPrimitive?.longOrNull,
        )
    }
}

/** One change to send in `records/modify`. */
data class RecordOperation(val type: String, val record: CKRecord) {
    fun toJson(): JsonObject = buildJsonObject {
        put("operationType", type)
        put("record", buildJsonObject {
            put("recordName", record.recordName)
            record.recordType?.let { put("recordType", it) }
            record.recordChangeTag?.let { put("recordChangeTag", it) }
            if (record.fields.isNotEmpty()) {
                put("fields", JsonObject(record.fields.mapValues { it.value.toJson() }))
            }
        })
    }

    companion object {
        fun create(record: CKRecord) = RecordOperation("create", record)

        /** Changes only the fields given and leaves the others as they are. */
        fun forceUpdate(record: CKRecord) = RecordOperation("forceUpdate", record)
        fun forceDelete(recordName: String) = RecordOperation("forceDelete", CKRecord(recordName, null))
    }
}

internal val JsonElement.objectOrNull: JsonObject? get() = this as? JsonObject
internal fun JsonObject.obj(key: String): JsonObject? = this[key]?.let { it as? JsonObject }
internal fun JsonElement.asObject(): JsonObject = jsonObject
