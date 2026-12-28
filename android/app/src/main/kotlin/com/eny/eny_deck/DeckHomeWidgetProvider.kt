package com.eny.eny_deck

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class DeckHomeWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            updateWidget(context, appWidgetManager, id)
        }
    }

    companion object {
        fun updateAll(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(ComponentName(context, DeckHomeWidgetProvider::class.java))
            for (id in ids) {
                updateWidget(context, mgr, id)
            }
        }

        private fun actionIntent(context: Context, action: String, reqCode: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                putExtra(MainActivity.EXTRA_ACTION, action)
            }
            return PendingIntent.getActivity(
                context,
                reqCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        private fun updateWidget(context: Context, mgr: AppWidgetManager, widgetId: Int) {
            val prefs = context.getSharedPreferences(MainActivity.PREFS, Context.MODE_PRIVATE)
            val host = prefs.getString("host", "eNY Deck Live") ?: "eNY Deck Live"
            val cpu = prefs.getInt("cpu", 0)
            val ram = prefs.getInt("ram", 0)
            val battery = prefs.getInt("battery", 0)
            val online = prefs.getBoolean("online", false)

            val views = RemoteViews(context.packageName, R.layout.deck_home_widget)
            views.setTextViewText(R.id.widget_title, if (online) "$host • Live" else "eNY Deck • Offline")
            views.setTextViewText(R.id.widget_cpu, "CPU $cpu%")
            views.setTextViewText(R.id.widget_ram, "RAM $ram%")
            views.setTextViewText(R.id.widget_bat, "BAT $battery%")

            views.setOnClickPendingIntent(R.id.widget_root, actionIntent(context, "open", 5000))
            views.setOnClickPendingIntent(R.id.btn_lock, actionIntent(context, "lock", 5001))
            views.setOnClickPendingIntent(R.id.btn_mic, actionIntent(context, "mic_mute", 5002))
            views.setOnClickPendingIntent(R.id.btn_awake, actionIntent(context, "awake", 5003))
            views.setOnClickPendingIntent(R.id.btn_ping, actionIntent(context, "ping_laptop", 5004))

            mgr.updateAppWidget(widgetId, views)
        }
    }
}
