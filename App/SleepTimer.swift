import MediaPlayer
import SwiftUI

/// "Выключить музыку через N минут". Keeps SkyTify awake in the background
/// (through LiveUpdater's silent audio) until it fires.
@MainActor
final class SleepTimer: ObservableObject {
    @Published private(set) var fireDate: Date?
    weak var live: LiveUpdater?
    private var task: Task<Void, Never>?

    var isActive: Bool { fireDate != nil }

    func start(seconds: TimeInterval) {
        cancel()
        let date = Date().addingTimeInterval(max(5, seconds))
        fireDate = date
        live?.hold("sleep-timer", true)
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(5, seconds) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.fire()
        }
    }

    func start(minutes: Int) {
        start(seconds: Double(minutes) * 60)
    }

    /// Stops when the current track ends.
    func startUntilTrackEnds(_ track: TrackInfo) {
        start(seconds: track.endDate.timeIntervalSinceNow - 1)
    }

    func cancel() {
        task?.cancel()
        task = nil
        fireDate = nil
        live?.hold("sleep-timer", false)
    }

    private func fire() async {
        if SpotifySessionStore.load() != nil {
            try? await SpotifyAPI.send(.pause)
        }
        MPMusicPlayerController.systemMusicPlayer.pause()
        task = nil
        fireDate = nil
        live?.hold("sleep-timer", false)
    }
}
