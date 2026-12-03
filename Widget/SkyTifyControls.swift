import AppIntents
import SwiftUI
import WidgetKit

// Buttons for Control Center, the Lock Screen and the Action button (iOS 18).
// They figure out by themselves whether Spotify or the Music app is playing.

@available(iOS 18.0, *)
struct PlayPauseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "SkyTifyPlayPause") {
            ControlWidgetButton(action: SmartPlayPauseIntent()) {
                Label("Пауза / старт", systemImage: "playpause.fill")
            }
        }
        .displayName("Пауза / старт")
        .description("SkyTify: пауза или продолжение в Spotify или «Музыке».")
    }
}

@available(iOS 18.0, *)
struct NextTrackControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "SkyTifyNext") {
            ControlWidgetButton(action: SmartNextIntent()) {
                Label("Следующий трек", systemImage: "forward.fill")
            }
        }
        .displayName("Следующий трек")
        .description("SkyTify: следующий трек в Spotify или «Музыке».")
    }
}
