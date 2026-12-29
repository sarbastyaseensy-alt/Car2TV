package com.car2tv.auto

import android.content.Intent
import androidx.car.app.CarAppService
import androidx.car.app.CarContext
import androidx.car.app.Screen
import androidx.car.app.Session
import androidx.car.app.model.ItemList
import androidx.car.app.model.ListTemplate
import androidx.car.app.model.Row
import androidx.car.app.model.Template
import androidx.car.app.validation.HostValidator

/**
 * Companion Android Auto / Android Automotive OS template scaffold.
 *
 * Uses official AndroidX Car App Library templates (`ListTemplate`).
 * Note: For parked video playback on Android Automotive OS, add a dedicated
 * distraction-optimized / parked Activity with Media3 ExoPlayer.
 */
class Car2TVCarAppService : CarAppService() {
    override fun createHostValidator(): HostValidator =
        HostValidator.ALLOW_ALL_HOSTS_VALIDATOR // Replace with ALLOWLIST for production Play Store builds.

    override fun onCreateSession(): Session = object : Session() {
        override fun onCreateScreen(intent: Intent): Screen = ChannelsScreen(carContext)
    }
}

class ChannelsScreen(carContext: CarContext) : Screen(carContext) {
    override fun onGetTemplate(): Template {
        val list = ItemList.Builder()
            .addItem(
                Row.Builder()
                    .setTitle("Apple BipBop HLS (Demo)")
                    .addText("Test Streams • LIVE")
                    .setOnClickListener { /* Wire to Media3 ExoPlayer / MediaSession */ }
                    .build()
            )
            .addItem(
                Row.Builder()
                    .setTitle("Big Buck Bunny (HLS)")
                    .addText("Open Movies • VOD")
                    .setOnClickListener { /* Wire to Media3 ExoPlayer / MediaSession */ }
                    .build()
            )
            .build()

        return ListTemplate.Builder()
            .setSingleList(list)
            .setTitle("Car2TV")
            .build()
    }
}
