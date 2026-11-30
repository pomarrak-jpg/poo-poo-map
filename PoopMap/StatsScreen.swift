import SwiftUI
import Charts

/// Your poop stats: today, this week, per day, and by type.
struct StatsScreen: View {
    @EnvironmentObject private var model: AppModel

    private var calendar: Calendar { .current }

    private var mine: [Post] { model.myPosts }

    private var todayCount: Int {
        mine.filter { calendar.isDateInToday($0.createdAt) }.count
    }

    /// The last 7 days, oldest first, including days with zero.
    private var lastSevenDays: [(day: Date, count: Int)] {
        let today = calendar.startOfDay(for: .now)
        return (0..<7).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: today)!
            let count = mine.filter { calendar.isDate($0.createdAt, inSameDayAs: day) }.count
            return (day, count)
        }
    }

    private var weekTotal: Int { lastSevenDays.reduce(0) { $0 + $1.count } }

    private var byType: [(type: PoopType, count: Int)] {
        PoopType.allCases.map { type in
            (type, mine.filter { $0.types.contains(type) }.count)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        StatTile(value: "\(todayCount)", label: "Today")
                        StatTile(value: String(format: "%.1f", Double(weekTotal) / 7), label: "Per day (7d)")
                        StatTile(value: "\(mine.count)", label: "All time")
                    }

                    GroupBox("💩 Poops per day") {
                        Chart(lastSevenDays, id: \.day) { item in
                            BarMark(
                                x: .value("Day", item.day, unit: .day),
                                y: .value("Poops", item.count)
                            )
                            .foregroundStyle(.brown)
                            .annotation(position: .top) {
                                if item.count > 0 {
                                    Text("\(item.count)").font(.caption2)
                                }
                            }
                        }
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .day)) { _ in
                                AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                            }
                        }
                        .chartYAxis {
                            AxisMarks(values: .automatic(desiredCount: 3))
                        }
                        .frame(height: 180)
                    }

                    GroupBox("🔎 By type") {
                        VStack(spacing: 10) {
                            ForEach(byType, id: \.type) { item in
                                TypeRow(type: item.type, count: item.count, total: max(mine.count, 1))
                            }
                        }
                    }

                    GroupBox("🕒 Recent") {
                        if mine.isEmpty {
                            Text("Lock your first poop to start tracking.")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            VStack(spacing: 8) {
                                ForEach(mine.prefix(10)) { post in
                                    HStack {
                                        Text(post.emoji)
                                        Text(post.typesLabel)
                                        Spacer()
                                        Text(post.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Stats")
            .refreshable { await model.refresh() }
        }
    }
}

private struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct TypeRow: View {
    let type: PoopType
    let count: Int
    let total: Int

    var body: some View {
        HStack {
            Text(type.emoji)
            Text(type.label).frame(width: 60, alignment: .leading)
            GeometryReader { geo in
                Capsule()
                    .fill(.brown.opacity(0.7))
                    .frame(width: max(4, geo.size.width * CGFloat(count) / CGFloat(total)))
            }
            .frame(height: 10)
            Text("\(count)")
                .font(.callout.monospacedDigit())
                .frame(width: 30, alignment: .trailing)
        }
    }
}
