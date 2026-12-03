import ActivityKit
import SwiftUI
import UIKit

/// Live Activity on the Lock Screen and in the Dynamic Island.
/// The app starts it while music plays and keeps it up to date (in the
/// background too, with "Instant update" on).
struct NowPlayingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var source: String
        var isPlaying: Bool
        var startDate: Date
        var duration: Double
        var elapsed: Double
        var accent: UInt32
        var accent2: UInt32
        /// Tiny JPEG cover (a Live Activity update must stay under 4 KB).
        var art: Data?
        var trackID: String?
        var isLiked: Bool?

        var endDate: Date { startDate.addingTimeInterval(duration) }
        var trackSource: TrackSource { TrackSource(rawValue: source) ?? .appleMusic }
        var accentColor: Color { Color(hex: accent) }
        var accent2Color: Color { Color(hex: accent2) }
    }
}

extension NowPlayingAttributes.ContentState {
    init(track: TrackInfo, now: Date = Date()) {
        self.init(
            title: track.title,
            artist: track.artist,
            source: track.source.rawValue,
            isPlaying: track.isPlaying,
            startDate: track.startDate,
            duration: track.duration,
            elapsed: track.elapsed(at: now),
            accent: track.palette.accent.hexValue,
            accent2: track.palette.accent2.hexValue,
            art: track.artwork.flatMap(Self.thumbnail),
            trackID: track.trackID,
            isLiked: track.isLiked
        )
    }

    /// Smallest cover that still looks fine at Dynamic Island size.
    private static func thumbnail(_ image: UIImage) -> Data? {
        for side in [64.0, 48.0, 36.0] {
            if let data = image.downscaled(maxSide: side).jpegData(compressionQuality: 0.55), data.count < 2600 {
                return data
            }
        }
        return nil
    }
}

extension Color {
    /// 0xRRGGBB of this color (sRGB).
    var hexValue: UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> UInt32 { UInt32(max(0, min(255, (v * 255).rounded()))) }
        return (byte(r) << 16) | (byte(g) << 8) | byte(b)
    }
}
