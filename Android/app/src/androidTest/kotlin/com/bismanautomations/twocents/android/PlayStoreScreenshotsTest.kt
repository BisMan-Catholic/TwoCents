package com.bismanautomations.twocents.android

import android.content.Context
import android.content.Intent
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import java.io.File
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Takes the Google Play listing screenshots from the made-up budget in StoreScreenshotData.
 * Run by the Google Play assets workflow (Android/scripts/capture_play_store_screenshots.sh),
 * which pulls the files from the app's external files folder.
 */
@RunWith(AndroidJUnit4::class)
class PlayStoreScreenshotsTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context: Context = instrumentation.targetContext
    private val device: UiDevice = UiDevice.getInstance(instrumentation)

    @Test
    fun captureListingScreens() {
        launch(clearTask = true)
        // The emulator has only just booted, so the first launch can be slow.
        waitFor("Left this month", 30_000)
        capture("01-budget.png")

        tap("Activity", waitForText = "Grocery Mart")
        capture("02-activity.png")

        tap("Grocery Mart", waitForText = "Edit Expense", tab = "Activity")
        capture("03-expense.png")

        if (device.hasObject(By.text("Edit Expense"))) tap("Cancel")
        tap("Settings", waitForText = "Your name")
        capture("04-settings.png")
    }

    /**
     * Opens the app on the made-up budget. With [clearTask] false it brings the app back to
     * the front as it was, or starts it again if the system closed it.
     */
    private fun launch(clearTask: Boolean) {
        var flags = Intent.FLAG_ACTIVITY_NEW_TASK
        if (clearTask) flags = flags or Intent.FLAG_ACTIVITY_CLEAR_TASK
        val intent = Intent(context, MainActivity::class.java)
            .addFlags(flags)
            .putExtra(MainActivity.EXTRA_STORE_SCREENSHOTS, true)
        context.startActivity(intent)
        device.wait(Until.hasObject(By.pkg(context.packageName).depth(0)), 15_000)
        device.waitForIdle()
    }

    private fun waitFor(text: String, timeout: Long = 10_000) {
        assertTrue("\"$text\" did not appear.", device.wait(Until.hasObject(By.text(text)), timeout))
    }

    /**
     * Taps [text] (on [tab], when given, which is tapped first) and, if given, waits for
     * [waitForText]. A freshly booted emulator can put its launcher in front of the app, so if
     * either is missing it brings the app back and tries once more from the tab bar.
     */
    private fun tap(text: String, waitForText: String? = null, tab: String? = null) {
        repeat(2) { attempt ->
            if (tab != null) {
                device.wait(Until.findObject(By.text(tab)), 10_000)?.click()
                device.waitForIdle()
            }
            val target = device.wait(Until.findObject(By.text(text)), 10_000)
            if (target != null) {
                target.click()
                device.waitForIdle()
                if (waitForText == null || device.wait(Until.hasObject(By.text(waitForText)), 10_000)) return
            }
            if (attempt == 0) launch(clearTask = false)
        }
        assertNotNull("Couldn't find \"$text\" to tap.", device.findObject(By.text(text)))
        waitForText?.let { waitFor(it) }
    }

    private fun capture(filename: String) {
        device.waitForIdle()
        assertTrue("Two Cents wasn't in front for $filename.", device.currentPackageName == context.packageName)
        val directory = File(requireNotNull(context.getExternalFilesDir(null)), "play-store-screenshots")
        assertTrue("Could not create screenshot directory.", directory.mkdirs() || directory.isDirectory)
        val screenshot = File(directory, filename)
        assertTrue("Could not capture $filename.", device.takeScreenshot(screenshot))
        assertTrue("$filename was empty.", screenshot.length() > 0)
    }
}
