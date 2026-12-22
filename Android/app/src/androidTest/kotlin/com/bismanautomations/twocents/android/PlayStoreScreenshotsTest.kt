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
    @Test
    fun captureListingScreens() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val device = UiDevice.getInstance(instrumentation)
        val intent = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            .putExtra(MainActivity.EXTRA_STORE_SCREENSHOTS, true)
        context.startActivity(intent)

        // The emulator has only just booted, so the first launch can be slow.
        waitFor(device, "Left this month", 30_000)
        capture(device, context, "01-budget.png")

        tap(device, "Activity")
        waitFor(device, "Grocery Mart")
        capture(device, context, "02-activity.png")

        tap(device, "Grocery Mart")
        waitFor(device, "Edit Expense")
        device.waitForIdle()
        capture(device, context, "03-expense.png")

        tap(device, "Cancel")
        waitFor(device, "Activity")
        tap(device, "Settings")
        waitFor(device, "Your name")
        capture(device, context, "04-settings.png")
    }

    private fun waitFor(device: UiDevice, text: String, timeout: Long = 10_000) {
        assertTrue("\"$text\" did not appear.", device.wait(Until.hasObject(By.text(text)), timeout))
    }

    private fun tap(device: UiDevice, text: String) {
        val target = device.findObject(By.text(text))
        assertNotNull("Couldn't find \"$text\" to tap.", target)
        target.click()
        device.waitForIdle()
    }

    private fun capture(device: UiDevice, context: Context, filename: String) {
        val directory = File(requireNotNull(context.getExternalFilesDir(null)), "play-store-screenshots")
        assertTrue("Could not create screenshot directory.", directory.mkdirs() || directory.isDirectory)
        val screenshot = File(directory, filename)
        assertTrue("Could not capture $filename.", device.takeScreenshot(screenshot))
        assertTrue("$filename was empty.", screenshot.length() > 0)
    }
}
