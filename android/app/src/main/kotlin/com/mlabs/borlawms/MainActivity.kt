package com.mlabs.borlawms

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ContentResolver
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)

        // Channels with Borla's own tones. A channel's sound is fixed once
        // created, so these use new ids rather than the old ones.
        val toned = listOf(
            Triple("borla_offer", "New pickup offers", "borla_offer"),
            Triple("borla_bookings", "Bookings and plans", "borla_tick"),
            Triple("borla_recycling", "Recycling listings", "borla_accepted"),
            Triple("borla_orders", "Bin orders", "borla_coin"),
            Triple("borla_team", "Team and payouts", "borla_completed"),
        )
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        toned.forEach { (id, name, sound) ->
            val ch = NotificationChannel(id, name, NotificationManager.IMPORTANCE_HIGH)
            ch.setSound(Uri.parse("${ContentResolver.SCHEME_ANDROID_RESOURCE}://$packageName/raw/$sound"), attrs)
            ch.enableVibration(true)
            if (id == "borla_offer") ch.vibrationPattern = longArrayOf(0, 400, 200, 400, 200, 600)
            manager.createNotificationChannel(ch)
        }

        // Older channels kept so pushes from the current backend still show.
        listOf(
            "ride_requests" to "Ride requests",
            "scheduled_rides" to "Scheduled rides",
            "client_updates" to "Client updates",
            "scheduled_accepted" to "Scheduled accepted",
            "recycling_requests" to "Recycling requests",
            "recycling_status" to "Recycling status",
            "high_importance_channel" to "Important",
        ).forEach { (id, name) ->
            manager.createNotificationChannel(NotificationChannel(id, name, NotificationManager.IMPORTANCE_HIGH))
        }
    }
}
