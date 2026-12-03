import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Pulse design
//
// Dark glass, colors taken from the cover, and a ring waveform around a
// round cover. Used by the widget ("Стиль: Pulse") and by the app's
// "Дизайн Pulse" studio, where `phase` and `level` animate it at 60 fps.
// On the Home Screen iOS redraws widgets only every few seconds, so there
// the waveform steps frame by frame.

extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }
}

struct PulseColors {
    let text: Color
    let text2: Color
    let button: Color
    let buttonIcon: Color
    let barBase: Color

    static func forScheme(_ scheme: ColorScheme) -> PulseColors {
        if scheme == .light {
            return PulseColors(text: Color(hex: 0x0F172A), text2: Color(hex: 0x475569),
                               button: Color(hex: 0x0F172A), buttonIcon: .white, barBase: Color(hex: 0x0F172A))
        }
        return PulseColors(text: Color(hex: 0xF8FAFC), text2: Color(hex: 0x94A3B8),
                           button: Color(hex: 0xF8FAFC), buttonIcon: Color(hex: 0x0F0F23), barBase: .white)
    }
}

/// Glass-like background tinted by the cover.
struct PulseBackground: View {
    let artwork: UIImage?
    let palette: Palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        ZStack {
            Color(hex: light ? 0xEEF0F7 : 0x0F0F23)
            if let artwork {
                Color.clear.overlay {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 34)
                        .opacity(light ? 0.35 : 0.5)
                }
                .clipped()
            }
            (light ? Color.white.opacity(0.72) : Color(hex: 0x121224).opacity(0.76))
            RadialGradient(colors: [palette.accent.opacity(light ? 0.22 : 0.42), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 260)
            RadialGradient(colors: [palette.accent2.opacity(light ? 0.14 : 0.24), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 240)
        }
    }
}

/// Cover "breathing": a little bigger on the beat while playing, smaller on pause.
func pulseBreath(_ track: TrackInfo, frame: Int, phase: Double?) -> CGFloat {
    guard track.isPlaying else { return 0.94 }
    if let phase { return 1 + 0.015 * (1 + sin(phase * 2.4)) }
    return frame % 2 == 0 ? 1.0 : 1.03
}

private func pulseLevels(_ track: TrackInfo, count: Int, progress: Double, frame: Int, phase: Double?, level: Double) -> [Double] {
    Waveform.animated(Waveform.levels(seed: track.seed, count: count),
                      progress: progress, phase: phase ?? Double(frame), playing: track.isPlaying)
        .map { max(0.05, $0 * level) }
}

// MARK: Small

struct PulseSmallView: View {
    let entry: NowPlayingEntry
    let track: TrackInfo
    var phase: Double? = nil

    var body: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { geo in
                PulseArtworkFill(image: track.artwork, palette: track.palette)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .scaleEffect(track.isPlaying ? pulseBreath(track, frame: entry.frame, phase: phase) : 1)
                    .clipped()
            }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.system(size: 12))
                        .opacity(0.88)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                PulseEqualizer(isPlaying: track.isPlaying, frame: entry.frame, phase: phase)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.top, 9)
            .padding(.bottom, 11)
            .background(Color(hex: 0x0C0C1C).opacity(0.7))
            .overlay(alignment: .top) {
                Rectangle().fill(.white.opacity(0.12)).frame(height: 0.5)
            }
        }
    }
}

struct PulseArtworkFill: View {
    let image: UIImage?
    let palette: Palette

    var body: some View {
        if let image {
            Image(uiImage: image).resizable().clearModeArtwork().scaledToFill()
        } else {
            ZStack {
                LinearGradient(colors: [palette.accent, palette.accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
    }
}

struct PulseEqualizer: View {
    let isPlaying: Bool
    let frame: Int
    var phase: Double? = nil

    var body: some View {
        let t = phase.map { $0 * 3.2 } ?? Double(frame)
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                let level = isPlaying ? 0.28 + 0.72 * abs(sin(t * 1.7 + Double(i) * 1.15)) : 0.18
                Capsule()
                    .fill(.white)
                    .frame(width: 3.5, height: 22 * level)
            }
        }
        .frame(height: 22, alignment: .bottom)
        .widgetAccentable()
    }
}

// MARK: Medium

struct PulseMediumView: View {
    let entry: NowPlayingEntry
    let track: TrackInfo
    var phase: Double? = nil
    var level: Double = 1
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetCustom) private var custom

    var body: some View {
        let colors = PulseColors.forScheme(scheme)
        HStack(spacing: 14) {
            ArtworkView(image: track.artwork, palette: track.palette, size: 116, corner: 14)
                .scaleEffect(pulseBreath(track, frame: entry.frame, phase: phase))

            VStack(alignment: .leading, spacing: 0) {
                Text(track.title)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 13))
                    .foregroundStyle(colors.text2)
                    .lineLimit(1)
                if custom.wave != .hidden {
                    WaveformView(seed: track.seed, barCount: 32, progress: entry.progress, frame: entry.frame,
                                 isPlaying: track.isPlaying, accent: track.palette.accent,
                                 phase: phase, level: level, accent2: track.palette.accent2, baseColor: colors.barBase)
                        .frame(height: 28)
                        .padding(.top, 6)
                }
                LiveProgressBar(track: track, date: entry.date, accent: track.palette.accent)
                    .padding(.top, 6)
                if custom.showTime {
                    HStack {
                        ElapsedText(track: track, date: entry.date)
                        Spacer()
                        RemainingText(track: track, date: entry.date)
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(colors.text2)
                    .padding(.top, 3)
                }
                Spacer(minLength: 0)
                if custom.showControls {
                    HStack(spacing: 0) {
                        ControlButton(intent: PreviousTrackIntent(source: track.source), symbol: "backward.fill", size: 13, tint: colors.text)
                        Spacer(minLength: 0)
                        PulsePlayButton(track: track, diameter: 38, colors: colors)
                        Spacer(minLength: 0)
                        ControlButton(intent: NextTrackIntent(source: track.source), symbol: "forward.fill", size: 13, tint: colors.text)
                    }
                }
            }
        }
        .foregroundStyle(colors.text)
        .padding(16)
    }
}

struct PulsePlayButton: View {
    let track: TrackInfo
    let diameter: CGFloat
    let colors: PulseColors

    var body: some View {
        Button(intent: TogglePlaybackIntent(source: track.source, isPlaying: track.isPlaying)) {
            KnockoutCircle(symbol: track.isPlaying ? "pause.fill" : "play.fill", iconSize: diameter * 0.38, fill: colors.button)
                .frame(width: diameter, height: diameter)
                .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .widgetAccentable()
    }
}

// MARK: Large

struct PulseLargeView: View {
    let entry: NowPlayingEntry
    let track: TrackInfo
    var phase: Double? = nil
    var level: Double = 1
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetCustom) private var custom

    var body: some View {
        let colors = PulseColors.forScheme(scheme)
        let accent = track.palette.accent
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ArtworkView(image: track.artwork, palette: track.palette, size: 44, corner: 11)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(colors.text2)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if track.source == .spotify && custom.showSource { SpotifyTag().widgetAccentable() }
                if custom.showControls, let id = track.trackID, let liked = track.isLiked {
                    LikeButton(trackID: id, isLiked: liked, tint: colors.text)
                }
            }

            RingWaveView(
                levels: custom.wave == .hidden ? [] : pulseLevels(track, count: 48, progress: entry.progress, frame: entry.frame, phase: phase, level: level),
                progress: entry.progress,
                colorA: accent,
                colorB: track.palette.accent2,
                baseColor: colors.barBase,
                artwork: track.artwork,
                palette: track.palette,
                breath: pulseBreath(track, frame: entry.frame, phase: phase)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 4)

            LiveProgressBar(track: track, date: entry.date, accent: accent)
            if custom.showTime {
                HStack {
                    HStack(spacing: 0) {
                        ElapsedText(track: track, date: entry.date)
                        Text(" / \(TimeFormat.clock(track.duration))")
                    }
                    Spacer()
                    RemainingText(track: track, date: entry.date)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(colors.text2)
                .padding(.top, 5)
            }

            if custom.showControls {
            HStack(spacing: 0) {
                ControlButton(intent: ToggleShuffleIntent(source: track.source, isOn: track.shuffleOn), symbol: "shuffle",
                              size: 13, tint: track.shuffleOn ? colors.text : colors.text2)
                Spacer(minLength: 0)
                ControlButton(intent: PreviousTrackIntent(source: track.source), symbol: "backward.fill", size: 17, tint: colors.text)
                Spacer(minLength: 0)
                PulsePlayButton(track: track, diameter: 52, colors: colors)
                Spacer(minLength: 0)
                ControlButton(intent: NextTrackIntent(source: track.source), symbol: "forward.fill", size: 17, tint: colors.text)
                Spacer(minLength: 0)
                ControlButton(intent: CycleRepeatIntent(source: track.source, current: track.repeatState), symbol: track.repeatSymbol,
                              size: 13, tint: track.repeatOn ? colors.text : colors.text2)
            }
            .padding(.top, 4)
            }
        }
        .foregroundStyle(colors.text)
        .padding(18)
    }
}

/// Bars around a circle; the played part is bright, the rest faint.
struct RingWaveView: View {
    let levels: [Double]
    let progress: Double
    let colorA: Color
    let colorB: Color
    let baseColor: Color
    let artwork: UIImage?
    let palette: Palette
    let breath: CGFloat
    @Environment(\.widgetCustom) private var custom

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let dots = custom.wave == .dots
            let coverSize = size * (levels.isEmpty ? 0.86 : 0.5)
            let inner = coverSize / 2 + 7
            let avail = max(6, size / 2 - inner - 2)
            let base = inner + avail / 2
            let n = max(levels.count, 1)
            let barW = max(2.0, 2 * Double.pi * base / Double(n) * 0.5)

            ZStack {
                ForEach(0..<levels.count, id: \.self) { i in
                    let length = barW * 0.6 + levels[i] * (avail - barW)
                    let played = Double(i) / Double(n) < progress
                    let dotSize = barW * (0.7 + levels[i] * 0.8)
                    Capsule()
                        .fill(played
                              ? AnyShapeStyle(LinearGradient(colors: [colorA, colorB], startPoint: .top, endPoint: .bottom))
                              : AnyShapeStyle(baseColor.opacity(0.26)))
                        .frame(width: dots ? dotSize : barW, height: dots ? dotSize : length)
                        .position(x: size / 2, y: size / 2 - (dots ? inner + dotSize / 2 + levels[i] * (avail - dotSize) : base))
                        .frame(width: size, height: size)
                        .rotationEffect(.degrees(Double(i) / Double(n) * 360))
                        .widgetAccentable(played)
                }
                ArtworkView(image: artwork, palette: palette, size: coverSize, corner: coverSize / 2)
                    .scaleEffect(breath)
            }
            .frame(width: size, height: size)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }
}
