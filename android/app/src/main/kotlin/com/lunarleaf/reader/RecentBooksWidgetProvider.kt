package com.lunarleaf.reader

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

object HomeWidgetPrefs {
    const val PREFS_NAME = "lunarleaf_home_widgets"
    const val KEY_SNAPSHOT_JSON = "snapshot_json"
}

/**
 * Android Home Screen Widget displaying up to 3 recently read LunarLeaf books
 * with progress badges and one-tap resume straight into the reader.
 */
class RecentBooksWidgetProvider : AppWidgetProvider() {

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
            val component = ComponentName(context, RecentBooksWidgetProvider::class.java)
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
            val views = RemoteViews(context.packageName, R.layout.widget_recent_books)
            val prefs = context.getSharedPreferences(HomeWidgetPrefs.PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(HomeWidgetPrefs.KEY_SNAPSHOT_JSON, null)

            val launchHomeIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val launchHomePending = PendingIntent.getActivity(
                context,
                1000,
                launchHomeIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_recent_header, launchHomePending)

            val rowIds = intArrayOf(R.id.widget_book_row_1, R.id.widget_book_row_2, R.id.widget_book_row_3)
            val titleIds = intArrayOf(R.id.widget_book_title_1, R.id.widget_book_title_2, R.id.widget_book_title_3)
            val metaIds = intArrayOf(R.id.widget_book_meta_1, R.id.widget_book_meta_2, R.id.widget_book_meta_3)

            var booksArray = JSONArray()
            if (!raw.isNullOrBlank()) {
                try {
                    val json = JSONObject(raw)
                    booksArray = json.optJSONArray("recentBooks") ?: JSONArray()
                } catch (_: Exception) {
                    booksArray = JSONArray()
                }
            }

            if (booksArray.length() == 0) {
                views.setViewVisibility(R.id.widget_recent_empty, View.VISIBLE)
                views.setOnClickPendingIntent(R.id.widget_recent_empty, launchHomePending)
                for (rowId in rowIds) {
                    views.setViewVisibility(rowId, View.GONE)
                }
            } else {
                views.setViewVisibility(R.id.widget_recent_empty, View.GONE)
                for (i in rowIds.indices) {
                    if (i < booksArray.length()) {
                        val book = booksArray.getJSONObject(i)
                        val bookId = book.optString("id", "")
                        val title = book.optString("title", "Untitled Book")
                        val author = book.optString("author", "")
                        val format = book.optString("format", "BOOK")
                        val pct = book.optInt("progressPercent", 0)
                        val meta = if (author.isNotBlank()) "$author · $pct%" else "$format · $pct%"

                        views.setViewVisibility(rowIds[i], View.VISIBLE)
                        views.setTextViewText(titleIds[i], title)
                        views.setTextViewText(metaIds[i], meta)

                        val openIntent = Intent(
                            Intent.ACTION_VIEW,
                            Uri.parse("lunarleaf://open-book?id=${Uri.encode(bookId)}"),
                            context,
                            MainActivity::class.java
                        ).apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                        }
                        val pending = PendingIntent.getActivity(
                            context,
                            2000 + widgetId * 10 + i,
                            openIntent,
                            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                        )
                        views.setOnClickPendingIntent(rowIds[i], pending)
                    } else {
                        views.setViewVisibility(rowIds[i], View.GONE)
                    }
                }
            }

            manager.updateAppWidget(widgetId, views)
        }
    }
}
