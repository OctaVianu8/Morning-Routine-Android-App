package com.octavianu.morning_glory.wear

import android.app.Application

class WatchApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Status.publishVersion(this)
    }
}
