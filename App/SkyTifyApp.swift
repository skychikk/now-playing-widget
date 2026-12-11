import SwiftUI
import WidgetKit

@main
struct SkyTifyApp: App {
    @StateObject private var spotify = SpotifyConnection()
    @StateObject private var music = MusicAccess()
    @StateObject private var live = LiveUpdater()
    @StateObject private var store = NowPlayingStore()
    @StateObject private var sleep = SleepTimer()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(spotify)
                .environmentObject(music)
                .environmentObject(live)
                .environmentObject(sleep)
                .environmentObject(LiveActivityManager.shared)
                .onAppear { sleep.live = live }
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if !CloudAccount.shared.handle(url) { spotify.handle(url) }
                }
        }
    }
}
