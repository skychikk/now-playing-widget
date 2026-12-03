import AppIntents
import WidgetKit

/// Widget settings ("Изменить виджет"). The key is only needed when the
/// sideloading tool couldn't create an App Group: the app then asks to
/// paste it here.
struct SkyTifyWidgetConfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "SkyTify"
    static let description = IntentDescription("Ключ Spotify нужен, только если приложение SkyTify попросило вставить его сюда.")

    @Parameter(title: "Стиль", default: .auto)
    var style: WidgetStyleOption

    @Parameter(title: "Волна", default: .bars)
    var wave: WaveStyle

    @Parameter(title: "Цвет", default: .cover)
    var accent: AccentChoice

    @Parameter(title: "Фон", default: .cover)
    var background: BackgroundChoice

    @Parameter(title: "Обложка", default: .rounded)
    var cover: CoverShape

    @Parameter(title: "Шрифт", default: .auto)
    var font: FontChoice

    @Parameter(title: "Кнопки управления", default: true)
    var showControls: Bool

    @Parameter(title: "Время трека", default: true)
    var showTime: Bool

    @Parameter(title: "Бейдж «Сейчас играет»", default: true)
    var showBadge: Bool

    @Parameter(title: "Свой текст бейджа")
    var badgeText: String?

    @Parameter(title: "Метка Spotify", default: true)
    var showSource: Bool

    @Parameter(title: "Ключ Spotify")
    var spotifyKey: String?

    init() {}

    var customization: WidgetCustomization {
        WidgetCustomization(wave: wave, accent: accent, background: background, cover: cover, font: font,
                            showControls: showControls, showTime: showTime, showBadge: showBadge,
                            showSource: showSource, badgeText: badgeText)
    }

    /// Applies this widget's settings to a timeline entry.
    func styled(_ entry: NowPlayingEntry) -> NowPlayingEntry {
        var styled = entry
        styled.design = style.resolved
        styled.custom = customization
        if var track = styled.track {
            track.palette = customization.apply(to: track.palette)
            styled.track = track
        }
        return styled
    }
}

enum WidgetStyleOption: String, AppEnum {
    case auto, classic, pulse, cover

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Стиль"
    static let caseDisplayRepresentations: [WidgetStyleOption: DisplayRepresentation] = [
        .auto: "Как в приложении",
        .classic: "Классический",
        .pulse: "Pulse",
        .cover: "Только обложка",
    ]

    var resolved: WidgetDesign {
        switch self {
        case .classic: return .classic
        case .pulse: return .pulse
        case .cover: return .cover
        case .auto: return WidgetSettings.design
        }
    }
}
