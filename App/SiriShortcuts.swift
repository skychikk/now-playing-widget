import AppIntents
import SwiftUI

/// "Что играет в SkyTify?"
struct WhatIsPlayingIntent: AppIntent {
    static let title: LocalizedStringResource = "Что сейчас играет"
    static let description = IntentDescription("Называет трек, который играет в Spotify или «Музыке».")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = await NowPlayingSource.current()
        guard let track = now.track else {
            return .result(dialog: "Сейчас ничего не играет.")
        }
        let state = track.isPlaying ? "Сейчас играет" : "На паузе"
        return .result(dialog: "\(state): \(track.title) — \(track.artist).")
    }
}

/// "Сколько я слушал сегодня в SkyTify?"
struct TodayMinutesIntent: AppIntent {
    static let title: LocalizedStringResource = "Сколько я слушал сегодня"
    static let description = IntentDescription("Минуты музыки за сегодня по дневнику SkyTify.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let start = Calendar.current.startOfDay(for: Date())
        let stats = ListeningStats(plays: ListeningLog.shared.allPlays, interval: DateInterval(start: start, end: Date().addingTimeInterval(1)))
        let minutes = Int(stats.minutes.rounded())
        if minutes == 0 {
            return .result(dialog: "Сегодня ты ещё ничего не слушал. Самое время!")
        }
        var text = "Сегодня \(minutes) \(RussianPlural.word(minutes, "минута", "минуты", "минут")) музыки"
        if let artist = stats.topArtists.first { text += ", больше всего — \(artist.title)" }
        return .result(dialog: "\(text).")
    }
}

struct SkyTifyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: WhatIsPlayingIntent(),
            phrases: ["Что играет в \(.applicationName)", "Что сейчас играет в \(.applicationName)"],
            shortTitle: "Что играет",
            systemImageName: "music.note"
        )
        AppShortcut(
            intent: SmartPlayPauseIntent(),
            phrases: ["Пауза в \(.applicationName)", "Продолжи музыку в \(.applicationName)"],
            shortTitle: "Пауза / старт",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: SmartNextIntent(),
            phrases: ["Следующий трек в \(.applicationName)", "Переключи трек в \(.applicationName)"],
            shortTitle: "Следующий трек",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: TodayMinutesIntent(),
            phrases: ["Сколько я слушал сегодня в \(.applicationName)", "Моя музыка сегодня в \(.applicationName)"],
            shortTitle: "Музыка сегодня",
            systemImageName: "chart.bar.fill"
        )
    }
}
