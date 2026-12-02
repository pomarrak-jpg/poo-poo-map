import SwiftUI
import Charts

/// Someone's poop stats: today, per day, a 7-day chart, by type, and by tier.
struct StatsSection: View {
    let posts: [Post]

    private var calendar: Calendar { .current }

    private var todayCount: Int {
        posts.filter { calendar.isDateInToday($0.createdAt) }.count
    }

    /// The last 7 days, oldest first, including days with zero.
    private var lastSevenDays: [(day: Date, count: Int)] {
        let today = calendar.startOfDay(for: .now)
        return (0..<7).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: today)!
            let count = posts.filter { calendar.isDate($0.createdAt, inSameDayAs: day) }.count
            return (day, count)
        }
    }

    private var weekTotal: Int { lastSevenDays.reduce(0) { $0 + $1.count } }

    private var byType: [(type: PoopType, count: Int)] {
        PoopType.allCases.map { type in (type, posts.filter { $0.types.contains(type) }.count) }
    }

    private var byTier: [(rating: Rating, count: Int)] {
        Rating.allCases.map { tier in (tier, posts.filter { $0.rating == tier }.count) }
    }

    /// Average tier, rounded to the nearest one.
    private var averageTier: Rating? {
        let rated = posts.compactMap(\.rating)
        guard !rated.isEmpty else { return nil }
        let avg = Double(rated.map(\.index).reduce(0, +)) / Double(rated.count)
        return Rating.allCases[Int(avg.rounded())]
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                StatTile(value: "\(todayCount)", label: "Today")
                StatTile(value: String(format: "%.1f", Double(weekTotal) / 7), label: "Per day (7d)")
                StatTile(value: averageTier?.rawValue ?? "–", label: "Avg tier", color: averageTier?.color)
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
                .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
                .frame(height: 160)
            }

            GroupBox("🔎 By type") {
                VStack(spacing: 10) {
                    ForEach(byType, id: \.type) { item in
                        BarRow(label: "\(item.type.emoji) \(item.type.label)", count: item.count,
                               total: max(posts.count, 1), color: .brown)
                    }
                }
            }

            GroupBox("🏆 By tier") {
                VStack(spacing: 10) {
                    ForEach(byTier, id: \.rating) { item in
                        BarRow(label: item.rating.rawValue, count: item.count,
                               total: max(posts.count, 1), color: item.rating.color)
                    }
                }
            }
        }
    }
}

struct StatTile: View {
    let value: String
    let label: String
    var color: Color? = nil

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(color ?? .primary)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct BarRow: View {
    let label: String
    let count: Int
    let total: Int
    let color: Color

    var body: some View {
        HStack {
            Text(label)
                .lineLimit(1)
                .fixedSize()
                .frame(width: 104, alignment: .leading)
            GeometryReader { geo in
                // No bar at all for zero, so empty rows stay empty.
                if count > 0 {
                    Capsule()
                        .fill(color.opacity(0.8))
                        .frame(width: max(10, geo.size.width * CGFloat(count) / CGFloat(total)))
                }
            }
            .frame(height: 10)
            Text("\(count)")
                .font(.callout.monospacedDigit())
                .frame(width: 30, alignment: .trailing)
        }
    }
}
