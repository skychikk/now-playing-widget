import SwiftUI
import WidgetKit

@main
struct SkyTifyApp: App {
    @StateObject private var spotify = SpotifyConnection()
    @StateObject private var music = MusicAccess()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(spotify)
                .environmentObject(music)
                .preferredColorScheme(.dark)
                .onOpenURL { url in spotify.handle(url) }
        }
    }
}
