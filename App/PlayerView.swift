import MediaPlayer
import SwiftUI

/// Full-screen player: big cover, live waveform, seeking, like, queue,
/// sleep timer and a card to share in stories.
struct PlayerView: View {
    @EnvironmentObject private var store: NowPlayingStore
    @EnvironmentObject private var spotify: SpotifyConnection
    @EnvironmentObject private var sleep: SleepTimer

    @State private var scrubValue: Double?
    @State private var queue: [SpotifyAPI.PlayerState.Item] = []
    @State private var shareImage: Image?
    @State private var likeOverride: Bool?
    @State private var sheet: PlayerSheet?
    @State private var showParty = ScreenshotMode.screen == "party"
    @State private var wallpaperImage: Image?
    @ObservedObject private var notes = NotesStore.shared

    enum PlayerSheet: String, Identifiable {
        case search, playlists, devices, note
        var id: String { rawValue }
    }

    private var track: TrackInfo? { store.result?.track }

    var body: some View {
        ZStack {
            ArtworkBackground(artwork: track?.artwork, palette: track?.palette ?? .idle)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.8), value: track?.title)
            if let track {
                ScrollView {
                    VStack(spacing: 20) {
                        actionRow(track)
                        TimelineView(.animation(paused: !track.isPlaying)) { context in
                            liveHeader(track, at: context.date)
                        }
                        scrubber(track)
                        controls(track)
                        extras(track)
                        if !queue.isEmpty { queueCard }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
            .defaultScrollAnchor(ScreenshotMode.anchor)
            } else {
                VStack(spacing: 24) {
                    emptyState
                    actionRow(nil)
                        .padding(.horizontal, 20)
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .search: SearchSheet()
            case .playlists: PlaylistsSheet()
            case .devices: DevicesSheet()
            case .note:
                if let track { NoteEditor(title: track.title, artist: track.artist) }
            }
        }
        .fullScreenCover(isPresented: $showParty) { PartyView() }
        .foregroundStyle(.white)
        .task(id: track?.title) {
            likeOverride = nil
            await loadQueue()
            renderShareCard()
            renderWallpaper()
        }
    }

    // MARK: Actions

    private func actionRow(_ track: TrackInfo?) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if spotify.isConnected {
                    chip("Поиск", "magnifyingglass") { sheet = .search }
                    chip("Плейлисты", "music.note.list") { sheet = .playlists }
                    chip("Где играть", "hifispeaker.2.fill") { sheet = .devices }
                }
                if let track {
                    chip("Вечеринка", "party.popper.fill") { showParty = true }
                    let hasNote = notes.note(title: track.title, artist: track.artist) != nil
                    chip(hasNote ? "Заметка ✓" : "Заметка", "note.text") { sheet = .note }
                    if let wallpaperImage {
                        ShareLink(item: wallpaperImage, preview: SharePreview("Обои: \(track.title)", image: wallpaperImage)) {
                            chipLabel("Обои", "photo.on.rectangle.angled")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { chipLabel(title, symbol) }
            .buttonStyle(.plain)
    }

    private func chipLabel(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(Capsule().fill(.white.opacity(0.14)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
    }

    private func renderWallpaper() {
        guard let track else {
            wallpaperImage = nil
            return
        }
        let renderer = ImageRenderer(content: CoverWallpaper(track: track))
        renderer.scale = 3
        wallpaperImage = renderer.uiImage.map { Image(uiImage: $0) }
    }

    // MARK: Header with the live waveform

    private func liveHeader(_ track: TrackInfo, at date: Date) -> some View {
        let phase = date.timeIntervalSinceReferenceDate * 1.6
        let breath = track.isPlaying ? 1 + 0.015 * (1 + sin(phase * 2.4)) : 0.92
        let progress = scrubValue.map { $0 / max(track.duration, 1) } ?? track.progress(at: date)
        return VStack(spacing: 18) {
            ArtworkView(image: track.artwork, palette: track.palette, size: 290, corner: 26)
                .scaleEffect(breath)
                .animation(.spring(duration: 0.5), value: track.isPlaying)
                .padding(.top, 8)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.system(size: 22, weight: .bold))
                        .lineLimit(2)
                    Text(track.artist)
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                likeButton(track)
            }

            WaveformView(seed: track.seed, barCount: 48, progress: progress, frame: 0,
                         isPlaying: track.isPlaying, accent: track.palette.accent, mirrored: true,
                         phase: phase, level: track.isPlaying ? 1 : 0.15, accent2: track.palette.accent2)
                .frame(height: 74)
        }
    }

    @ViewBuilder
    private func likeButton(_ track: TrackInfo) -> some View {
        if let id = track.trackID {
            let liked = likeOverride ?? track.isLiked ?? false
            Button {
                likeOverride = !liked
                Task {
                    try? await SpotifyAPI.setSaved(!liked, trackID: id)
                    await store.refresh()
                }
            } label: {
                Image(systemName: liked ? "heart.fill" : "heart")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(liked ? Color(hex: 0xFB7185) : .white)
                    .frame(width: 48, height: 48)
                    .contentTransition(.symbolEffect(.replace))
            }
            .disabled(!spotify.hasLibraryAccess)
            .opacity(spotify.hasLibraryAccess ? 1 : 0.4)
        }
    }

    // MARK: Seeking

    private func scrubber(_ track: TrackInfo) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = scrubValue ?? track.elapsed(at: context.date)
            VStack(spacing: 4) {
                Slider(
                    value: Binding(get: { elapsed }, set: { scrubValue = $0 }),
                    in: 0...max(track.duration, 1),
                    onEditingChanged: { editing in
                        if !editing, let value = scrubValue {
                            Task { await seek(track, to: value) }
                        }
                    }
                )
                .tint(track.palette.accent)
                HStack {
                    Text(TimeFormat.clock(elapsed))
                    Spacer()
                    Text("−" + TimeFormat.clock(track.duration - elapsed))
                }
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private func seek(_ track: TrackInfo, to seconds: Double) async {
        if track.source == .spotify {
            try? await SpotifyAPI.send(.seek(Int(seconds * 1000)))
        } else {
            MPMusicPlayerController.systemMusicPlayer.currentPlaybackTime = seconds
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
        await store.refresh()
        scrubValue = nil
    }

    // MARK: Controls

    private func controls(_ track: TrackInfo) -> some View {
        HStack {
            controlButton("shuffle", size: 18, tint: track.shuffleOn ? track.palette.accent : .white.opacity(0.55)) {
                _ = try? await ToggleShuffleIntent(source: track.source, isOn: track.shuffleOn).perform()
            }
            Spacer()
            controlButton("backward.fill", size: 26) {
                _ = try? await PreviousTrackIntent(source: track.source).perform()
            }
            Spacer()
            Button {
                Task {
                    _ = try? await TogglePlaybackIntent(source: track.source, isPlaying: track.isPlaying).perform()
                    await store.refresh()
                }
            } label: {
                Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 74, height: 74)
                    .background(Circle().fill(.white))
                    .contentTransition(.symbolEffect(.replace))
            }
            Spacer()
            controlButton("forward.fill", size: 26) {
                _ = try? await NextTrackIntent(source: track.source).perform()
            }
            Spacer()
            controlButton(track.repeatSymbol, size: 18, tint: track.repeatOn ? track.palette.accent : .white.opacity(0.55)) {
                _ = try? await CycleRepeatIntent(source: track.source, current: track.repeatState).perform()
            }
        }
        .buttonStyle(.plain)
    }

    private func controlButton(_ symbol: String, size: CGFloat, tint: Color = .white,
                               action: @escaping () async -> Void) -> some View {
        Button {
            Task {
                await action()
                await store.refresh()
            }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
    }

    // MARK: Device, sleep timer, sharing

    private func extras(_ track: TrackInfo) -> some View {
        VStack(spacing: 12) {
            if let device = track.deviceName {
                Label("Играет на: \(device)", systemImage: track.deviceSymbol)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            HStack(spacing: 10) {
                sleepMenu(track)
                if let shareImage {
                    ShareLink(item: shareImage, preview: SharePreview("\(track.title) — \(track.artist)", image: shareImage)) {
                        Label("В сторис", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .tint(.white)
            if spotify.isConnected && !spotify.hasLibraryAccess && track.source == .spotify {
                SpotifyAccessCard(reason: "кнопке «Нравится»")
            }
        }
    }

    private func sleepMenu(_ track: TrackInfo) -> some View {
        Menu {
            if sleep.isActive {
                Button("Отменить таймер", systemImage: "xmark.circle", role: .destructive) { sleep.cancel() }
            }
            Button("Когда закончится трек", systemImage: "music.note") { sleep.startUntilTrackEnds(track) }
            ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                Button("Через \(minutes) мин", systemImage: "moon.zzz") { sleep.start(minutes: minutes) }
            }
        } label: {
            Group {
                if let fireDate = sleep.fireDate {
                    Label {
                        Text(timerInterval: Date()...max(Date(), fireDate), countsDown: true, showsHours: false)
                            .monospacedDigit()
                    } icon: {
                        Image(systemName: "moon.zzz.fill")
                    }
                } else {
                    Label("Таймер сна", systemImage: "moon.zzz")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
    }

    private func renderShareCard() {
        guard let track else {
            shareImage = nil
            return
        }
        let renderer = ImageRenderer(content: NowPlayingShareCard(track: track))
        renderer.scale = 3
        shareImage = renderer.uiImage.map { Image(uiImage: $0) }
    }

    // MARK: Queue

    private func loadQueue() async {
        if ScreenshotMode.isDemo {
            queue = Array(ScreenshotMode.demoTracks.dropFirst(3).prefix(4))
            return
        }
        guard track?.source == .spotify, let items = try? await SpotifyAPI.queue() else {
            queue = []
            return
        }
        queue = Array(items.prefix(5))
    }

    private var queueCard: some View {
        Card(title: "Далее в очереди", symbol: "text.line.first.and.arrowtriangle.forward", tint: .white) {
            ForEach(Array(queue.enumerated()), id: \.offset) { index, item in
                HStack(spacing: 12) {
                    ArtworkThumb(url: TopView.image(item.album?.images, min: 100), seedText: item.name, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(item.artists?.map(\.name).joined(separator: ", ") ?? "")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text("\(index + 1)").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.4))
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "music.note.list")
                .font(.system(size: 54, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            Text("Ничего не играет")
                .font(.title2.weight(.bold))
            Text("Включи музыку в Spotify или «Музыке», и здесь появится плеер.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.65))
        }
        .padding(32)
    }
}

/// Story-sized card (9:16) with the cover, the track and its waveform.
struct NowPlayingShareCard: View {
    let track: TrackInfo

    var body: some View {
        VStack(spacing: 24) {
            HStack(spacing: 8) {
                if ProfileStore.shared.hasProfile {
                    AvatarView(image: ProfileStore.shared.avatar, name: ProfileStore.shared.name, size: 30)
                    Text("\(ProfileStore.shared.displayName) слушает").font(.system(size: 16, weight: .bold)).lineLimit(1)
                } else {
                    Image(systemName: "waveform").font(.system(size: 18, weight: .bold))
                    Text("Сейчас играет").font(.system(size: 16, weight: .bold))
                }
                Spacer()
                Text("SkyTify").font(.system(size: 14, weight: .heavy, design: .rounded)).opacity(0.7)
            }
            Spacer(minLength: 0)
            ArtworkView(image: track.artwork, palette: track.palette, size: 260, corner: 28)
            VStack(spacing: 6) {
                Text(track.title)
                    .font(.system(size: 26, weight: .heavy))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text(track.artist)
                    .font(.system(size: 18, weight: .medium))
                    .opacity(0.75)
                    .lineLimit(1)
            }
            WaveformView(seed: track.seed, barCount: 40, progress: 0.42, frame: 0, isPlaying: false,
                         accent: track.palette.accent, mirrored: true, accent2: track.palette.accent2)
                .frame(height: 70)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(30)
        .frame(width: 360, height: 640)
        .background(
            ZStack {
                LinearGradient(colors: [track.palette.top, track.palette.bottom], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [track.palette.accent.opacity(0.45), .clear], center: .top, startRadius: 0, endRadius: 420)
            }
        )
    }
}
