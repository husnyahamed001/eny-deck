package com.eny.eny_deck

import android.content.Context
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        const val CHANNEL = "com.eny.eny_deck/widget"
        const val PREFS = "eny_deck_widget_prefs"
        const val EXTRA_ACTION = "extra_deck_action"
    }

    private var pendingAction: String? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        pendingAction = intent.getStringExtra(EXTRA_ACTION)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingAction = intent?.getStringExtra(EXTRA_ACTION)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "updateWidget" -> {
                    val host = call.argument<String>("host") ?: "eNY Deck"
                    val cpu = call.argument<Int>("cpu") ?: 0
                    val ram = call.argument<Int>("ram") ?: 0
                    val battery = call.argument<Int>("battery") ?: 0
                    val online = call.argument<Boolean>("online") ?: false

                    val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    prefs.edit()
                        .putString("host", host)
                        .putInt("cpu", cpu)
                        .putInt("ram", ram)
                        .putInt("battery", battery)
                        .putBoolean("online", online)
                        .apply()

                    DeckHomeWidgetProvider.updateAll(this)
                    result.success(true)
                }
                "consumePendingAction" -> {
                    val act = pendingAction
                    pendingAction = null
                    result.success(act)
                }
                else -> result.notImplemented()
            }
        }
    }
}
