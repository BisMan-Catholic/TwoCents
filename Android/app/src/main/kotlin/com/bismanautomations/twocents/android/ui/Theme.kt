package com.bismanautomations.twocents.android.ui

import android.os.Build
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext

private val Green = Color(0xFF2E7D4F)
private val Gold = Color(0xFFF2C14E)

@Composable
fun TwoCentsTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val context = LocalContext.current
    val colors = when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ->
            if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
        dark -> darkColorScheme(primary = Color(0xFF7FD6A0), secondary = Gold)
        else -> lightColorScheme(primary = Green, secondary = Gold)
    }
    MaterialTheme(colorScheme = colors, content = content)
}

/** Red for overspending, readable in light and dark. */
val OverColor: Color @Composable get() = MaterialTheme.colorScheme.error
