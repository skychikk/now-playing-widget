import SwiftUI
import UserNotifications

/// Sunday evening notification with the week in music. The text is
/// refreshed every time SkyTify is opened, so it reflects the latest week.
@MainActor
enum WeeklyReport {
    private static let id = "skytify.weekly-report"
    static let enabledKey = "weeklyReportEnabled"

    nonisolated static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "weeklyReportEnabled") }

    static func enable(_ on: Bool) async -> Bool {
        UserDefaults.standard.set(on, forKey: enabledKey)
        if on {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            if !granted {
                UserDefaults.standard.set(false, forKey: enabledKey)
                return false
            }
            reschedule()
        } else {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        }
        return true
    }

    static func reschedule() {
        guard isEnabled else { return }
        let calendar = Calendar.current
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? calendar.startOfDay(for: Date())
        let stats = ListeningStats(plays: ListeningLog.shared.allPlays, interval: DateInterval(start: weekStart, end: Date().addingTimeInterval(1)))

        let content = UNMutableNotificationContent()
        content.title = "Твоя неделя в музыке 🎧"
        let minutes = Int(stats.minutes.rounded())
        var lines = ["\(minutes) \(RussianPlural.word(minutes, "минута", "минуты", "минут")) музыки, \(stats.trackCount) \(RussianPlural.word(stats.trackCount, "трек", "трека", "треков"))."]
        if let artist = stats.topArtists.first { lines.append("Артист недели — \(artist.title).") }
        if let track = stats.topTracks.first { lines.append("Трек недели — «\(track.title)».") }
        if stats.streak > 1 { lines.append("Серия: \(stats.streak) \(RussianPlural.word(stats.streak, "день", "дня", "дней")) подряд 🔥") }
        content.body = lines.joined(separator: " ")
        content.sound = .default

        var when = DateComponents()
        when.weekday = 1 // Sunday
        when.hour = 19
        when.minute = 30
        let request = UNNotificationRequest(identifier: id, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
        UNUserNotificationCenter.current().add(request)
    }
}

struct WeeklyReportCard: View {
    @State private var enabled = WeeklyReport.isEnabled
    @State private var denied = false

    var body: some View {
        Card(title: "Еженедельный отчёт", symbol: "bell.badge.fill", tint: Color(hex: 0xFBBF24)) {
            Toggle(isOn: Binding(get: { enabled }, set: { newValue in
                enabled = newValue
                Task {
                    let ok = await WeeklyReport.enable(newValue)
                    if !ok {
                        enabled = false
                        denied = true
                    }
                }
            })) {
                Text("Уведомление по воскресеньям в 19:30").font(.subheadline.weight(.semibold))
            }
            .tint(Color(hex: 0xFBBF24))
            Text(denied
                 ? "Уведомления выключены в Настройках → SkyTify → Уведомления."
                 : "Минуты за неделю, артист и трек недели, серия дней. Текст обновляется, когда открываешь SkyTify.")
                .cardText()
        }
    }
}

// MARK: - "On this day"

struct TimeMachineCard: View {
    let plays: [Play]

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.dateComponents([.month, .day, .year], from: Date())
        let earlier = plays.filter {
            let c = calendar.dateComponents([.month, .day, .year], from: $0.startedAt)
            return c.month == today.month && c.day == today.day && c.year != today.year
        }
        let byYear = Dictionary(grouping: earlier) { calendar.component(.year, from: $0.startedAt) }

        Card(title: "В этот день", symbol: "clock.arrow.2.circlepath", tint: Color(hex: 0xA78BFA)) {
            if byYear.isEmpty {
                Text("Здесь будет то, что ты слушал в этот день в прошлые годы. Загрузи историю Spotify в карточке «Вся история Spotify» ниже — и машина времени заработает.")
                    .cardText()
            } else {
                ForEach(byYear.keys.sorted(by: >), id: \.self) { year in
                    let list = (byYear[year] ?? []).sorted { $0.startedAt < $1.startedAt }
                    let ago = (today.year ?? year) - year
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(ago) \(RussianPlural.word(ago, "год", "года", "лет")) назад · \(String(year))")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(Color(hex: 0xA78BFA))
                        ForEach(list.prefix(4)) { play in
                            HStack(spacing: 10) {
                                ArtworkThumb(url: play.artworkURL, seedText: play.title, size: 36)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(play.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(play.artist).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                                }
                            }
                        }
                        if list.count > 4 {
                            Text("и ещё \(list.count - 4)").font(.caption).foregroundStyle(.white.opacity(0.5))
                        }
                    }
                }
            }
        }
    }
}
