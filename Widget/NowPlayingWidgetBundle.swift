import SwiftUI
import WidgetKit

@main
struct NowPlayingWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        ListsWidget()
        TodayStatsWidget()
        TopArtistsWidget()
        NowPlayingLiveActivity()
        if #available(iOS 18.0, *) {
            PlayPauseControl()
            NextTrackControl()
        }
    }
}

struct NowPlayingWidget: Widget {
    let kind = "NowPlayingWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SkyTifyWidgetConfig.self, provider: NowPlayingProvider()) { entry in
            NowPlayingEntryView(entry: entry)
        }
        .configurationDisplayName("SkyTify")
        .description("Трек из Spotify или «Музыки»: обложка, живая звуковая дорожка и кнопки.")
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryRectangular, .accessoryCircular, .accessoryInline,
        ])
        .contentMarginsDisabled()
    }
}
