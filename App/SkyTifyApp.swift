import SwiftUI
import WidgetKit

@main
struct SkyTifyApp: App {
    @StateObject private var spotify = SpotifyConnection()
    @StateObject private var music = MusicAccess()
    @StateObject private var live = LiveUpdater()
    @StateObject private var store = NowPlayingStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(spotify)
                .environmentObject(music)
                .environmentObject(live)
                .preferredColorScheme(.dark)
                .onOpenURL { url in spotify.handle(url) }
        }
    }
}
