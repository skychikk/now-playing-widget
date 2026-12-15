import SwiftUI

// MARK: - Listening calendar

/// Squares for every day of the last 20 weeks: the brighter, the more music.
struct ListeningCalendarCard: View {
    let plays: [Play]
    @State private var selected: Date?

    private let weeks = 20
    private let accent = Color(hex: 0x34D399)

    private var minutesPerDay: [Date: Double] {
        let calendar = Calendar.current
        var result: [Date: Double] = [:]
        for play in plays {
            result[calendar.startOfDay(for: play.startedAt), default: 0] += play.listened / 60
        }
        return result
    }

    /// Columns of weeks (Monday first), oldest on the left.
    private var columns: [[Date]] {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let today = calendar.startOfDay(for: Date())
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        return (0..<weeks).reversed().map { back in
            let start = calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek) ?? thisWeek
            return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        }
    }

    var body: some View {
        let perDay = minutesPerDay
        let maxMinutes = max(perDay.values.max() ?? 1, 1)
        let today = Calendar.current.startOfDay(for: Date())
        let activeDays = perDay.keys.filter { $0 > Calendar.current.date(byAdding: .weekOfYear, value: -weeks, to: today)! }.count

        Card(title: "Календарь музыки", symbol: "square.grid.3x3.fill", tint: accent) {
            GeometryReader { geo in
                let gap: CGFloat = 3
                let size = (geo.size.width - 18 - gap * CGFloat(weeks - 1)) / CGFloat(weeks)
                HStack(alignment: .top, spacing: gap) {
                    VStack(spacing: gap) {
                        ForEach(["П", "", "С", "", "П", "", "В"].indices, id: \.self) { i in
                            Text(["П", "", "С", "", "П", "", "В"][i])
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.white.opacity(0.4))
                                .frame(width: 14, height: size)
                        }
                    }
                    ForEach(columns.indices, id: \.self) { column in
                        VStack(spacing: gap) {
                            ForEach(columns[column], id: \.self) { day in
                                let minutes = perDay[day] ?? 0
                                RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                                    .fill(day > today ? Color.clear : color(minutes: minutes, max: maxMinutes))
                                    .frame(width: size, height: size)
                                    .overlay {
                                        if selected == day {
                                            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                                                .strokeBorder(.white, lineWidth: 1.5)
                                        }
                                    }
                                    .onTapGesture {
                                        withAnimation(.easeInOut(duration: 0.2)) { selected = selected == day ? nil : day }
                                    }
                            }
                        }
                    }
                }
            }
            .frame(height: 7 * 14 + 6 * 3)

            HStack {
                if let selected {
                    Text("\(selected.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ru_RU")))): \(RussianPlural.minutes(Int((perDay[selected] ?? 0).rounded())))")
                        .font(.caption.weight(.semibold))
                } else {
                    Text("\(activeDays) \(RussianPlural.word(activeDays, "день", "дня", "дней")) с музыкой за \(weeks) недель · нажми на клетку")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Text("меньше").font(.system(size: 9)).foregroundStyle(.white.opacity(0.5))
                    ForEach([0.0, 0.25, 0.5, 0.75, 1.0], id: \.self) { level in
                        RoundedRectangle(cornerRadius: 2).fill(color(minutes: level * maxMinutes, max: maxMinutes)).frame(width: 9, height: 9)
                    }
                    Text("больше").font(.system(size: 9)).foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }

    private func color(minutes: Double, max: Double) -> Color {
        guard minutes > 0 else { return .white.opacity(0.07) }
        let level = min(1, minutes / max)
        return accent.opacity(0.25 + 0.75 * level)
    }
}

// MARK: - This period vs the previous one

struct ComparePeriodsCard: View {
    let plays: [Play]
    let interval: DateInterval
    let period: StatsPeriod

    private var previous: DateInterval {
        let calendar = Calendar.current
        switch period {
        case .today:
            let start = calendar.date(byAdding: .day, value: -1, to: interval.start) ?? interval.start
            // Same part of yesterday, so the comparison is fair
            return DateInterval(start: start, duration: Date().timeIntervalSince(interval.start))
        default:
            let length = interval.duration
            return DateInterval(start: interval.start.addingTimeInterval(-length), end: interval.start)
        }
    }

    private var previousName: String {
        switch period {
        case .today: return "вчера к этому времени"
        case .week: return "прошлая неделя"
        case .month: return "прошлый месяц"
        case .halfYear: return "прошлые полгода"
        case .year: return "прошлый год"
        default: return "прошлый такой же период"
        }
    }

    var body: some View {
        let now = ListeningStats(plays: plays, interval: interval)
        let before = ListeningStats(plays: plays, interval: previous)
        let nowTop = now.topArtists.map(\.title)
        let beforeTop = before.topArtists.map(\.title)
        let newcomers = nowTop.filter { !beforeTop.contains($0) }
        let dropped = beforeTop.filter { !nowTop.contains($0) }

        Card(title: "Сравнение", symbol: "arrow.left.arrow.right", tint: Color(hex: 0xFBBF24)) {
            Text("Против: \(previousName)").font(.caption).foregroundStyle(.white.opacity(0.55))
            HStack(spacing: 10) {
                compareTile("Минуты", now.minutes, before.minutes)
                compareTile("Треки", Double(now.trackCount), Double(before.trackCount))
                compareTile("Артисты", Double(now.artistCount), Double(before.artistCount))
            }
            if !newcomers.isEmpty {
                Label("Ворвались в топ: \(newcomers.joined(separator: ", "))", systemImage: "arrow.up.right.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color(hex: 0x34D399))
            }
            if !dropped.isEmpty {
                Label("Выпали из топа: \(dropped.joined(separator: ", "))", systemImage: "arrow.down.right.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color(hex: 0xF87171))
            }
            if before.trackCount == 0 {
                Text("За прошлый период записей нет — сравнение появится, когда накопится история.")
                    .cardText()
            }
        }
    }

    private func compareTile(_ title: String, _ now: Double, _ before: Double) -> some View {
        let change: Double? = before > 0 ? (now - before) / before * 100 : nil
        let up = (change ?? 0) >= 0
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
            Text(Int(now.rounded()).formatted())
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let change {
                Label("\(up ? "+" : "")\(Int(change.rounded()))%", systemImage: up ? "arrow.up" : "arrow.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(up ? Color(hex: 0x34D399) : Color(hex: 0xF87171))
            } else {
                Text("—").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.4))
            }
            Text("было \(Int(before.rounded()).formatted())").font(.caption2).foregroundStyle(.white.opacity(0.45))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.06)))
    }
}

// MARK: - Records

struct RecordsCard: View {
    let plays: [Play]

    private struct Record: Identifiable {
        let id: String
        let emoji: String
        let title: String
        let value: String
        let detail: String
    }

    private var records: [Record] {
        let calendar = Calendar.current
        let ru = Locale(identifier: "ru_RU")
        var result: [Record] = []

        // Most music in one day
        var perDay: [Date: Double] = [:]
        for play in plays { perDay[calendar.startOfDay(for: play.startedAt), default: 0] += play.listened / 60 }
        if let best = perDay.max(by: { $0.value < $1.value }) {
            result.append(Record(id: "day", emoji: "📅", title: "Самый музыкальный день",
                                 value: RussianPlural.minutes(Int(best.value.rounded())),
                                 detail: best.key.formatted(.dateTime.day().month(.wide).year().locale(ru))))
        }

        // Longest run of days in a row
        let days = perDay.keys.sorted()
        var longest = 0, run = 0
        var runStart: Date?, bestStart: Date?, bestEnd: Date?
        var previous: Date?
        for day in days {
            if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == day {
                run += 1
            } else {
                run = 1
                runStart = day
            }
            if run > longest {
                longest = run
                bestStart = runStart
                bestEnd = day
            }
            previous = day
        }
        if longest > 0, let bestStart, let bestEnd {
            let style = Date.FormatStyle.dateTime.day().month(.abbreviated).locale(ru)
            result.append(Record(id: "streak", emoji: "🔥", title: "Самая длинная серия",
                                 value: "\(longest) \(RussianPlural.word(longest, "день", "дня", "дней"))",
                                 detail: "\(bestStart.formatted(style)) — \(bestEnd.formatted(style))"))
        }

        // Most played track
        var perTrack: [String: (Int, Play)] = [:]
        for play in plays {
            let entry = perTrack[play.key]
            perTrack[play.key] = ((entry?.0 ?? 0) + 1, entry?.1 ?? play)
        }
        if let best = perTrack.values.max(by: { $0.0 < $1.0 }) {
            result.append(Record(id: "track", emoji: "🔁", title: "Самый заслушанный трек",
                                 value: "\(best.0) ×", detail: "\(best.1.title) — \(best.1.artist)"))
        }

        // Favourite artist of all time
        var perArtist: [String: Double] = [:]
        for play in plays { perArtist[play.mainArtist, default: 0] += play.listened / 60 }
        if let best = perArtist.max(by: { $0.value < $1.value }) {
            result.append(Record(id: "artist", emoji: "👑", title: "Артист всех времён",
                                 value: best.key, detail: RussianPlural.minutes(Int(best.value.rounded()))))
        }

        // Longest session: plays with less than 15 minutes between them
        let ordered = plays.sorted { $0.startedAt < $1.startedAt }
        var bestSession = 0.0, session = 0.0
        var sessionDay: Date?, bestSessionDay: Date?
        var lastEnd: Date?
        for play in ordered {
            if let lastEnd, play.startedAt.timeIntervalSince(lastEnd) < 15 * 60 {
                session += play.listened
            } else {
                session = play.listened
                sessionDay = play.startedAt
            }
            if session > bestSession {
                bestSession = session
                bestSessionDay = sessionDay
            }
            lastEnd = play.startedAt.addingTimeInterval(play.listened)
        }
        if bestSession > 0, let bestSessionDay {
            let hours = bestSession / 3600
            result.append(Record(id: "session", emoji: "🎧", title: "Самая долгая сессия",
                                 value: hours >= 1 ? String(format: "%.1f ч", hours) : RussianPlural.minutes(Int((bestSession / 60).rounded())),
                                 detail: bestSessionDay.formatted(.dateTime.day().month(.wide).locale(ru))))
        }

        // Busiest month
        var perMonth: [Date: Double] = [:]
        for play in plays {
            let month = calendar.dateInterval(of: .month, for: play.startedAt)?.start ?? play.startedAt
            perMonth[month, default: 0] += play.listened / 3600
        }
        if perMonth.count > 1, let best = perMonth.max(by: { $0.value < $1.value }) {
            result.append(Record(id: "month", emoji: "🏆", title: "Лучший месяц",
                                 value: String(format: "%.0f ч", best.value),
                                 detail: best.key.formatted(.dateTime.month(.wide).year().locale(ru))))
        }
        return result
    }

    var body: some View {
        Card(title: "Рекорды", symbol: "medal.fill", tint: Color(hex: 0xFB923C)) {
            if plays.isEmpty {
                Text("Рекорды появятся, когда накопится история.").cardText()
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    ForEach(records) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(record.emoji).font(.system(size: 22))
                            Text(record.title).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                            Text(record.value)
                                .font(.system(size: 18, weight: .heavy, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            Text(record.detail)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.55))
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.06)))
                    }
                }
            }
        }
    }
}
