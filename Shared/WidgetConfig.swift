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

    @Parameter(title: "Стиль", default: .auto)
    var style: WidgetStyleOption

    init() {}
}

enum WidgetStyleOption: String, AppEnum {
    case auto, classic, pulse

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Стиль"
    static let caseDisplayRepresentations: [WidgetStyleOption: DisplayRepresentation] = [
        .auto: "Как в приложении",
        .classic: "Классический",
        .pulse: "Pulse",
    ]

    var resolved: WidgetDesign {
        switch self {
        case .classic: return .classic
        case .pulse: return .pulse
        case .auto: return WidgetSettings.design
        }
    }
}
