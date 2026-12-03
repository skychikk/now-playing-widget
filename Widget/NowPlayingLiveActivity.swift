import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct NowPlayingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NowPlayingAttributes.self) { context in
            LiveActivityLockView(state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.6))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivityArt(state: state, size: 54, corner: 14)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ActivityBars(state: state)
                        .frame(width: 36, height: 28)
                        .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.title)
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(1)
                        Text(state.artist)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        ActivityProgress(state: state)
                        ActivityControls(state: state, size: 18)
                    }
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                ActivityArt(state: state, size: 24, corner: 6)
            } compactTrailing: {
                ActivityBars(state: state)
                    .frame(width: 20, height: 14)
            } minimal: {
                ActivityArt(state: state, size: 22, corner: 11)
            }
            .keylineTint(state.accentColor)
        }
    }
}

/// Lock Screen banner.
struct LiveActivityLockView: View {
    let state: NowPlayingAttributes.ContentState

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ActivityArt(state: state, size: 56, corner: 12)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        ActivityBars(state: state).frame(width: 16, height: 11)
                        Text(state.trackSource == .spotify ? "SPOTIFY" : "СЕЙЧАС ИГРАЕТ")
                            .font(.system(size: 10, weight: .heavy))
                            .tracking(1)
                            .foregroundStyle(state.accentColor)
                    }
                    Text(state.title)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                    Text(state.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            ActivityProgress(state: state)
            ActivityControls(state: state, size: 18)
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

struct ActivityArt: View {
    let state: NowPlayingAttributes.ContentState
    let size: CGFloat
    let corner: CGFloat

    var body: some View {
        Group {
            if let data = state.art, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [state.accentColor, state.accent2Color], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// Little waveform from the song's own shape.
struct ActivityBars: View {
    let state: NowPlayingAttributes.ContentState

    var body: some View {
        let levels = Waveform.levels(seed: StableHash.of("\(state.title)|\(state.artist)"), count: 5)
        GeometryReader { geo in
            HStack(alignment: .center, spacing: geo.size.width * 0.12) {
                ForEach(0..<levels.count, id: \.self) { i in
                    Capsule()
                        .fill(LinearGradient(colors: [state.accentColor, state.accent2Color], startPoint: .bottom, endPoint: .top))
                        .frame(height: geo.size.height * (state.isPlaying ? levels[i] : 0.2))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

struct ActivityProgress: View {
    let state: NowPlayingAttributes.ContentState

    var body: some View {
        VStack(spacing: 3) {
            Group {
                if state.isPlaying {
                    ProgressView(timerInterval: state.startDate...state.endDate, countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                } else {
                    ProgressView(value: min(1, state.elapsed / max(state.duration, 1)))
                }
            }
            .progressViewStyle(.linear)
            .tint(state.accentColor)

            HStack {
                Group {
                    if state.isPlaying {
                        Text(timerInterval: state.startDate...state.endDate, countsDown: false, showsHours: false)
                    } else {
                        Text(TimeFormat.clock(state.elapsed))
                    }
                }
                Spacer()
                Text(TimeFormat.clock(state.duration))
            }
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.6))
        }
    }
}

struct ActivityControls: View {
    let state: NowPlayingAttributes.ContentState
    let size: CGFloat

    var body: some View {
        HStack {
            if let id = state.trackID, let liked = state.isLiked {
                Button(intent: ToggleLikeIntent(trackID: id, isLiked: liked)) {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .foregroundStyle(liked ? Color(hex: 0xFB7185) : .white)
                        .frame(width: 40, height: 36)
                }
                .buttonStyle(.plain)
            } else {
                Color.clear.frame(width: 40, height: 36)
            }
            Spacer()
            Button(intent: PreviousTrackIntent(source: state.trackSource)) {
                Image(systemName: "backward.fill").frame(width: 44, height: 36)
            }
            .buttonStyle(.plain)
            Button(intent: TogglePlaybackIntent(source: state.trackSource, isPlaying: state.isPlaying)) {
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: size + 4, weight: .bold))
                    .frame(width: 52, height: 36)
            }
            .buttonStyle(.plain)
            Button(intent: NextTrackIntent(source: state.trackSource)) {
                Image(systemName: "forward.fill").frame(width: 44, height: 36)
            }
            .buttonStyle(.plain)
            Spacer()
            Color.clear.frame(width: 40, height: 36)
        }
        .font(.system(size: size, weight: .bold))
        .foregroundStyle(.white)
    }
}
