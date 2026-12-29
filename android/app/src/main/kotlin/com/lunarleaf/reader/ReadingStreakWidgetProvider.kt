package com.lunarleaf.reader

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.RemoteViews
import org.json.JSONObject

/**
 * Android Home Screen Widget displaying the user's Daily Reading Streak,
 * today's reading minutes vs. daily goal, and finished books count.
 */
class ReadingStreakWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (widgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, widgetId)
        }
    }

    companion object {
        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, ReadingStreakWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            for (id in ids) {
                updateWidget(context, manager, id)
            }
        }

        private fun updateWidget(
            context: Context,
            manager: AppWidgetManager,
            widgetId: Int
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_reading_streak)
            val prefs = context.getSharedPreferences(HomeWidgetPrefs.PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(HomeWidgetPrefs.KEY_SNAPSHOT_JSON, null)

            var currentStreak = 0
            var todayMinutes = 0
            var dailyGoalMinutes = 30
            var progressPct = 0
            var finishedBooks = 0

            if (!raw.isNullOrBlank()) {
                try {
                    val json = JSONObject(raw)
                    currentStreak = json.optInt("currentStreakDays", 0)
                    todayMinutes = json.optInt("todayMinutes", 0)
                    dailyGoalMinutes = json.optInt("dailyGoalMinutes", 30)
                    progressPct = json.optInt("dailyGoalProgressPercent", 0)
                    finishedBooks = json.optInt("totalBooksFinished", 0)
                } catch (_: Exception) {
                    // Use defaults
                }
            }

            val dayWord = if (currentStreak == 1) "day" else "days"
            views.setTextViewText(R.id.widget_streak_days, "$currentStreak $dayWord")
            views.setTextViewText(
                R.id.widget_streak_goal_text,
                "Today: $todayMinutes / $dailyGoalMinutes min  ·  $finishedBooks finished"
            )
            views.setProgressBar(R.id.widget_streak_progress, 100, progressPct.coerceIn(0, 100), false)

            val statsIntent = Intent(
                Intent.ACTION_VIEW,
                Uri.parse("lunarleaf://stats"),
                context,
                MainActivity::class.java
            ).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pending = PendingIntent.getActivity(
                context,
                3000 + widgetId,
                statsIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_streak_root, pending)

            manager.updateAppWidget(widgetId, views)
        }
    }
}
