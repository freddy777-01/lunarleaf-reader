import SwiftUI
import WidgetKit

struct LunarLeafRecentBook: Codable, Identifiable {
    let id: String
    let title: String
    let author: String
    let format: String
    let progressPercent: Int
}

struct LunarLeafWidgetSnapshot: Codable {
    let recentBooks: [LunarLeafRecentBook]
    let currentStreakDays: Int
    let longestStreakDays: Int
    let todayMinutes: Int
    let dailyGoalMinutes: Int
    let dailyGoalProgressPercent: Int
    let totalBooksFinished: Int

    static let placeholder = LunarLeafWidgetSnapshot(
        recentBooks: [
            LunarLeafRecentBook(
                id: "sample",
                title: "LunarLeaf Reading Guide",
                author: "LunarLeaf",
                format: "EPUB",
                progressPercent: 42
            )
        ],
        currentStreakDays: 5,
        longestStreakDays: 12,
        todayMinutes: 20,
        dailyGoalMinutes: 30,
        dailyGoalProgressPercent: 67,
        totalBooksFinished: 3
    )

    static func load() -> LunarLeafWidgetSnapshot {
        let defaults = UserDefaults(suiteName: "group.com.lunarleaf.reader") ?? UserDefaults.standard
        guard let raw = defaults.string(forKey: "lunarleaf_widget_snapshot"),
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(LunarLeafWidgetSnapshot.self, from: data)
        else {
            return .placeholder
        }
        return decoded
    }
}

struct LunarLeafEntry: TimelineEntry {
    let date: Date
    let snapshot: LunarLeafWidgetSnapshot
}

struct LunarLeafTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> LunarLeafEntry {
        LunarLeafEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (LunarLeafEntry) -> Void) {
        completion(LunarLeafEntry(date: Date(), snapshot: .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LunarLeafEntry>) -> Void) {
        let entry = LunarLeafEntry(date: Date(), snapshot: .load())
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

struct RecentBooksWidgetView: View {
    let entry: LunarLeafEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("LunarLeaf · Recent Books")
                .font(.caption.bold())
                .foregroundColor(Color(red: 0.98, green: 0.75, blue: 0.14))

            if entry.snapshot.recentBooks.isEmpty {
                Text("Open a book in LunarLeaf Reader to quick-resume here.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ForEach(entry.snapshot.recentBooks.prefix(3)) { book in
                    Link(destination: URL(string: "lunarleaf://open-book?id=\(book.id)")!) {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(book.title)
                                    .font(.caption.bold())
                                    .lineLimit(1)
                                Text(book.author.isEmpty ? book.format : book.author)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text("\(book.progressPercent)%")
                                .font(.caption2.bold())
                                .foregroundColor(Color(red: 0.96, green: 0.62, blue: 0.04))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(8)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .containerBackground(Color(red: 0.11, green: 0.10, blue: 0.09), for: .widget)
    }
}

struct ReadingStreakWidgetView: View {
    let entry: LunarLeafEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("LunarLeaf · Streak")
                .font(.caption.bold())
                .foregroundColor(Color(red: 0.98, green: 0.75, blue: 0.14))
            Text("\(entry.snapshot.currentStreakDays) \(entry.snapshot.currentStreakDays == 1 ? "day" : "days")")
                .font(.title2.bold())
                .foregroundColor(.white)
            Text("Today: \(entry.snapshot.todayMinutes)/\(entry.snapshot.dailyGoalMinutes) min")
                .font(.caption2)
                .foregroundColor(.secondary)
            ProgressView(value: Double(entry.snapshot.dailyGoalProgressPercent), total: 100.0)
                .tint(Color(red: 0.96, green: 0.62, blue: 0.04))
            Text("\(entry.snapshot.totalBooksFinished) finished")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(12)
        .widgetURL(URL(string: "lunarleaf://stats"))
        .containerBackground(Color(red: 0.11, green: 0.10, blue: 0.09), for: .widget)
    }
}

struct RecentBooksWidget: Widget {
    let kind = "RecentBooksWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LunarLeafTimelineProvider()) { entry in
            RecentBooksWidgetView(entry: entry)
        }
        .configurationDisplayName("LunarLeaf Recent Books")
        .description("Quick-resume your recently read books.")
        .supportedFamilies([.systemMedium])
    }
}

struct ReadingStreakWidget: Widget {
    let kind = "ReadingStreakWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LunarLeafTimelineProvider()) { entry in
            ReadingStreakWidgetView(entry: entry)
        }
        .configurationDisplayName("LunarLeaf Reading Streak")
        .description("Track your daily reading streak and goal.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct LunarLeafWidgetsBundle: WidgetBundle {
    var body: some Widget {
        RecentBooksWidget()
        ReadingStreakWidget()
    }
}
