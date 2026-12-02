import AppIntents
import WidgetKit

/// Widget settings ("Изменить виджет"). The key is only needed when the
/// sideloading tool couldn't create an App Group: the app then asks to
/// paste it here.
struct SkyTifyWidgetConfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "SkyTify"
    static let description = IntentDescription("Ключ Spotify нужен, только если приложение SkyTify попросило вставить его сюда.")

    @Parameter(title: "Ключ Spotify")
    var spotifyKey: String?

    init() {}
}
