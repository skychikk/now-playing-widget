import ActivityKit
import SwiftUI
import UIKit

/// Starts, updates and ends the Live Activity (Lock Screen and Dynamic
/// Island). iOS lets an app start one only while it's open; after that it
/// can be updated from the background (with "Instant update" on).
@MainActor
final class LiveActivityManager: ObservableObject {
    static let shared = LiveActivityManager()

    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.key)
            if !isEnabled { endAll() }
        }
    }

    private static let key = "LiveActivityEnabled"
    private var lastState: NowPlayingAttributes.ContentState?

    private init() {
        isEnabled = UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true
    }

    var systemAllows: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func update(with track: TrackInfo?) {
        let demoAllowed = ScreenshotMode.value("SKYTIFY_ACTIVITY") == "1"
        guard isEnabled, systemAllows, !ScreenshotMode.isDemo || demoAllowed else { return }
        let activities = Activity<NowPlayingAttributes>.activities

        guard let track else {
            // Nothing in any player any more.
            if !activities.isEmpty { endAll() }
            lastState = nil
            return
        }

        let state = NowPlayingAttributes.ContentState(track: track)
        if let activity = activities.first {
            guard needsUpdate(state) else { return }
            lastState = state
            Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
        } else if track.isPlaying, UIApplication.shared.applicationState == .active {
            lastState = state
            _ = try? Activity.request(
                attributes: NowPlayingAttributes(),
                content: ActivityContent(state: state, staleDate: nil),
                pushType: nil
            )
        }
    }

    /// Only send real changes: the progress bar runs on its own.
    private func needsUpdate(_ state: NowPlayingAttributes.ContentState) -> Bool {
        guard let last = lastState else { return true }
        return last.title != state.title
            || last.artist != state.artist
            || last.isPlaying != state.isPlaying
            || last.isLiked != state.isLiked
            || abs(last.startDate.timeIntervalSince(state.startDate)) > 3
    }

    func endAll() {
        for activity in Activity<NowPlayingAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        lastState = nil
    }
}
