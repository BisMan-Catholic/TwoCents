package com.bismanautomations.twocents.android.data

import com.bismanautomations.twocents.core.sync.CacheStorage
import java.io.File

/** The downloaded budget, kept in the app's private files so it opens offline. */
class FileCache(private val file: File) : CacheStorage {
    override fun read(): String? = file.takeIf { it.exists() }?.readText()

    override fun write(text: String) {
        val temp = File(file.parentFile, file.name + ".tmp")
        temp.writeText(text)
        if (!temp.renameTo(file)) {
            file.delete()
            temp.renameTo(file)
        }
    }

    override fun clear() {
        file.delete()
    }
}
