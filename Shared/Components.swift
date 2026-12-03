import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Waveform

struct WaveformView: View {
    let seed: UInt64
    let barCount: Int
    let progress: Double
    let frame: Int
    let isPlaying: Bool
    let accent: Color
    var mirrored = false
    var monochrome = false
    /// Continuous animation phase (app preview); widgets use `frame`.
    var phase: Double? = nil
    /// 0...1: bars sink towards zero when playback pauses.
    var level: Double = 1
    /// Second color of the played gradient (Pulse); white by default.
    var accent2: Color? = nil
    /// Color of bars not played yet (white on dark, dark on light).
    var baseColor: Color = .white
    @Environment(\.widgetCustom) private var custom

    var body: some View {
        let mirrored = self.mirrored || custom.wave == .mirrored
        let dots = custom.wave == .dots
        let levels = Waveform.animated(
            Waveform.levels(seed: seed, count: barCount),
            progress: progress, phase: phase ?? Double(frame), playing: isPlaying
        ).map { max(0.06, $0 * level) }
        let played = Int((progress * Double(barCount)).rounded(.down))

        GeometryReader { geo in
            let n = CGFloat(max(barCount, 1))
            let gap = max(1.5, geo.size.width / n * 0.38)
            let barWidth = max(1.5, (geo.size.width - gap * (n - 1)) / n)
            let topHeight = mirrored ? geo.size.height * 0.68 : geo.size.height
            let bottomHeight = mirrored ? max(0, geo.size.height - topHeight - 2) : 0

            HStack(alignment: .top, spacing: gap) {
                ForEach(0..<levels.count, id: \.self) { i in
                    let level = CGFloat(levels[i])
                    let style = barStyle(index: i, played: played)
                    let dot = min(barWidth + gap * 0.8, barWidth * (0.45 + level))
                    VStack(spacing: 2) {
                        Capsule()
                            .fill(style)
                            .frame(width: dots ? dot : barWidth, height: dots ? dot : max(barWidth, topHeight * level))
                            .frame(height: topHeight, alignment: mirrored && !dots ? .bottom : .center)
                        if mirrored && !dots {
                            Capsule()
                                .fill(style)
                                .opacity(0.28)
                                .frame(width: barWidth, height: max(barWidth, bottomHeight * level * 0.9))
                                .frame(height: bottomHeight, alignment: .top)
                        }
                    }
                    .shadow(color: glow(index: i, played: played), radius: 4)
                    // Tinted / clear Home Screen: the played part takes the accent tint
                    .widgetAccentable(i <= played)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func barStyle(index i: Int, played: Int) -> AnyShapeStyle {
        if monochrome {
            return AnyShapeStyle(Color.white.opacity(i <= played ? 1 : 0.35))
        }
        if i < played {
            return AnyShapeStyle(LinearGradient(colors: [accent, accent2 ?? .white], startPoint: .bottom, endPoint: .top))
        }
        if i == played {
            return AnyShapeStyle(baseColor)
        }
        return AnyShapeStyle(baseColor.opacity(0.24))
    }

    private func glow(index i: Int, played: Int) -> Color {
        guard !monochrome, isPlaying, abs(i - played) <= 1 else { return .clear }
        return accent.opacity(0.9)
    }
}

// MARK: - Artwork & vinyl

extension Image {
    /// With tinted or clear Home Screen icons iOS hides widget images unless
    /// told otherwise. This keeps the cover visible, desaturated and tinted
    /// to match the rest of the Home Screen.
    @ViewBuilder
    func clearModeArtwork() -> some View {
        if #available(iOS 18.0, *) {
            self.widgetAccentedRenderingMode(.accentedDesaturated)
        } else {
            self
        }
    }
}

struct ArtworkView: View {
    let image: UIImage?
    let palette: Palette
    let size: CGFloat
    var corner: CGFloat = 14
    @Environment(\.widgetCustom) private var custom

    var body: some View {
        let corner = custom.cover == .circle ? size / 2 : self.corner
        ZStack {
            if let image {
                Image(uiImage: image).resizable().clearModeArtwork().scaledToFill()
            } else {
                LinearGradient(colors: [palette.accent, palette.top], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.45), radius: 10, y: 6)
    }
}

/// A record sliding out of the sleeve; it turns a little on every frame.
struct VinylView: View {
    let image: UIImage?
    let palette: Palette
    let size: CGFloat
    let rotation: Double

    var body: some View {
        ZStack {
            ZStack {
                Circle().fill(
                    RadialGradient(colors: [Color(white: 0.17), Color(white: 0.03)],
                                   center: .center, startRadius: 0, endRadius: size / 2)
                )
                ForEach(0..<7, id: \.self) { i in
                    Circle()
                        .stroke(Color.white.opacity(0.07), lineWidth: 0.6)
                        .padding(size * (0.06 + CGFloat(i) * 0.04))
                }
                Group {
                    if let image {
                        Image(uiImage: image).resizable().clearModeArtwork().scaledToFill()
                    } else {
                        palette.accent
                    }
                }
                .frame(width: size * 0.38, height: size * 0.38)
                .clipShape(Circle())
                // A mark on the label makes the spin visible.
                Capsule()
                    .fill(Color.white.opacity(0.55))
                    .frame(width: size * 0.012, height: size * 0.07)
                    .offset(y: -size * 0.13)
                Circle().fill(Color.black).frame(width: size * 0.05, height: size * 0.05)
            }
            .rotationEffect(.degrees(rotation))

            // The light reflection stays still while the record turns.
            Circle().fill(
                AngularGradient(colors: [.clear, .white.opacity(0.16), .clear, .clear, .white.opacity(0.1), .clear],
                                center: .center)
            )
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.5), radius: 8, x: 4, y: 4)
    }
}

// MARK: - Badges, chips, time

struct EqualizerBadge: View {
    let frame: Int
    let isPlaying: Bool
    let accent: Color
    var source: TrackSource = .appleMusic
    var compact = false
    @Environment(\.widgetCustom) private var custom

    var body: some View {
        if custom.showBadge {
            badge
        } else if source == .spotify && custom.showSource {
            SpotifyTag().widgetAccentable()
        }
    }

    private var badge: some View {
        HStack(spacing: 5) {
            HStack(alignment: .bottom, spacing: 1.5) {
                ForEach(0..<4, id: \.self) { i in
                    let level = isPlaying ? 0.3 + 0.7 * abs(sin(Double(frame) * 1.7 + Double(i) * 1.3)) : 0.25
                    Capsule().fill(accent).frame(width: 2.5, height: 10 * level).widgetAccentable()
                }
            }
            .frame(height: 10, alignment: .bottom)

            if !(compact && source == .spotify && custom.showSource) {
                Text(custom.badgeLabel(isPlaying: isPlaying))
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(1.2)
                    .foregroundStyle(accent)
                    .lineLimit(1)
            }
            if source == .spotify && custom.showSource {
                SpotifyTag().widgetAccentable()
            }
        }
    }
}

/// Small green tag so it's clear where the track comes from.
struct SpotifyTag: View {
    static let green = Color(red: 0.11, green: 0.73, blue: 0.33)

    var body: some View {
        Text("SPOTIFY")
            .font(.system(size: 8, weight: .black))
            .tracking(0.8)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .hidden()
            .background(Capsule().fill(Self.green))
            .overlay {
                Text("SPOTIFY")
                    .font(.system(size: 8, weight: .black))
                    .tracking(0.8)
                    .lineLimit(1)
                    .fixedSize()
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
    }
}

struct InfoChip: View {
    let text: String
    let symbol: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold))
            Text(text).font(.system(size: 10, weight: .semibold)).lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.white.opacity(0.13)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
    }
}

enum TimeFormat {
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Counts up live while playing (the system redraws timer text every second).
struct ElapsedText: View {
    let track: TrackInfo
    let date: Date

    var body: some View {
        Group {
            if track.isPlaying {
                Text(timerInterval: track.startDate...track.endDate, countsDown: false, showsHours: false)
            } else {
                Text(TimeFormat.clock(track.elapsed(at: date)))
            }
        }
        .monospacedDigit()
    }
}

struct RemainingText: View {
    let track: TrackInfo
    let date: Date

    var body: some View {
        HStack(spacing: 0) {
            Text("−")
            if track.isPlaying {
                Text(timerInterval: min(date, track.endDate)...track.endDate, countsDown: true, showsHours: false)
            } else {
                Text(TimeFormat.clock(track.duration - track.elapsed(at: date)))
            }
        }
        .monospacedDigit()
    }
}

/// Moves smoothly on its own between timeline frames.
struct LiveProgressBar: View {
    let track: TrackInfo
    let date: Date
    let accent: Color

    var body: some View {
        Group {
            if track.isPlaying {
                ProgressView(timerInterval: track.startDate...track.endDate, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            } else {
                ProgressView(value: track.progress(at: date))
            }
        }
        .progressViewStyle(.linear)
        .tint(accent)
    }
}

// MARK: - Buttons

struct ControlButton<Intent: AppIntent>: View {
    let intent: Intent
    let symbol: String
    var size: CGFloat = 16
    var filled = false
    var tint: Color = .white

    var body: some View {
        Button(intent: intent) {
            Group {
                if filled {
                    KnockoutCircle(symbol: symbol, iconSize: size, fill: .white)
                        .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: size, weight: .bold))
                        .foregroundStyle(tint)
                }
            }
            .frame(width: size * 2.1, height: size * 2.1)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

struct PlayPauseButton: View {
    let source: TrackSource
    let isPlaying: Bool
    var size: CGFloat = 16

    var body: some View {
        ControlButton(intent: TogglePlaybackIntent(source: source, isPlaying: isPlaying),
                      symbol: isPlaying ? "pause.fill" : "play.fill", size: size, filled: true)
    }
}

// MARK: - Background

struct ArtworkBackground: View {
    let artwork: UIImage?
    let palette: Palette

    var body: some View {
        ZStack {
            LinearGradient(colors: [palette.top, palette.bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let artwork {
                // Color.clear takes exactly the offered size, so the filled
                // image can't make the background (and the screen) bigger.
                Color.clear.overlay {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 28)
                        .opacity(0.5)
                }
                .clipped()
            }
            RadialGradient(colors: [palette.accent.opacity(0.35), .clear], center: .topTrailing, startRadius: 0, endRadius: 240)
            LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// A filled circle with the icon cut out of it. Unlike a dark icon on a
/// light circle, it stays readable when iOS paints the whole widget in a
/// single color (tinted and clear Home Screen icons).
struct KnockoutCircle: View {
    let symbol: String
    let iconSize: CGFloat
    var fill: Color = .white

    var body: some View {
        Circle()
            .fill(fill)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: iconSize, weight: .bold))
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
    }
}

/// Heart that adds the Spotify track to "Liked Songs" (or removes it).
struct LikeButton: View {
    let trackID: String
    let isLiked: Bool
    var size: CGFloat = 15
    var tint: Color = .white

    var body: some View {
        Button(intent: ToggleLikeIntent(trackID: trackID, isLiked: isLiked)) {
            Image(systemName: isLiked ? "heart.fill" : "heart")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(isLiked ? Color(hex: 0xFB7185) : tint.opacity(0.8))
                .frame(width: size * 2.4, height: size * 2.4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .widgetAccentable(isLiked)
    }
}
