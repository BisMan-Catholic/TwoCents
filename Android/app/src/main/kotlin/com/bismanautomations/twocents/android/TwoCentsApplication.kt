package com.bismanautomations.twocents.android

import android.app.Application
import com.bismanautomations.twocents.android.data.AppGraph

class TwoCentsApplication : Application() {
    lateinit var graph: AppGraph
        private set

    override fun onCreate() {
        super.onCreate()
        graph = AppGraph(this)
    }
}
