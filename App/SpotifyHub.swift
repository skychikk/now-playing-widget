import SwiftUI
import UIKit

// MARK: - Search

struct SearchSheet: View {
    @EnvironmentObject private var store: NowPlayingStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results = SpotifyAPI.SearchResults()
    @State private var isLoading = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            List {
                if let errorText {
                    Text(errorText).foregroundStyle(.orange).listRowBackground(Color.white.opacity(0.06))
                }
                if query.isEmpty {
                    Text("Найди трек, альбом или плейлист — нажатие включит его в Spotify (нужен Premium и открытый Spotify на любом устройстве).")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.6))
                        .listRowBackground(Color.clear)
                }
                if !results.tracks.isEmpty {
                    Section("Треки") {
                        ForEach(results.tracks.indices, id: \.self) { index in
                            let track = results.tracks[index]
                            row(title: track.name,
                                subtitle: track.artists?.map(\.name).joined(separator: ", ") ?? "",
                                image: TopView.image(track.album?.images, min: 100),
                                uri: track.uri)
                        }
                    }
                }
                if !results.albums.isEmpty {
                    Section("Альбомы") {
                        ForEach(results.albums) { album in
                            row(title: album.name,
                                subtitle: album.artists?.map(\.name).joined(separator: ", ") ?? "Альбом",
                                image: TopView.image(album.images, min: 100),
                                uri: album.uri)
                        }
                    }
                }
                if !results.playlists.isEmpty {
                    Section("Плейлисты") {
                        ForEach(results.playlists) { playlist in
                            row(title: playlist.name,
                                subtitle: playlist.owner?.display_name ?? "Плейлист",
                                image: TopView.image(playlist.images, min: 100),
                                uri: playlist.uri)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("Поиск")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Трек, артист, плейлист")
            .overlay { if isLoading { ProgressView().tint(.white) } }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } }
            }
            .task(id: query) { await search() }
        }
        .preferredColorScheme(.dark)
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2 else {
            results = SpotifyAPI.SearchResults()
            return
        }
        try? await Task.sleep(nanoseconds: 350_000_000) // wait until typing pauses
        guard !Task.isCancelled else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            results = try await SpotifyAPI.search(text)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func row(title: String, subtitle: String, image: String?, uri: String?) -> some View {
        Button {
            guard let uri else { return }
            Task {
                do {
                    try await SpotifyAPI.play(uri: uri)
                    try? await Task.sleep(nanoseconds: 800_000_000)
                    await store.refresh()
                    dismiss()
                } catch {
                    errorText = playError(error)
                }
            }
        } label: {
            HStack(spacing: 12) {
                ArtworkThumb(url: image, seedText: title, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(SpotifyTag.green)
            }
        }
        .listRowBackground(Color.white.opacity(0.06))
    }
}

func playError(_ error: Error) -> String {
    if case SpotifyError.http(403) = error {
        return "Spotify разрешает включать музыку из других приложений только с Premium."
    }
    return error.localizedDescription
}

// MARK: - Playlists

struct PlaylistsSheet: View {
    @EnvironmentObject private var store: NowPlayingStore
    @EnvironmentObject private var spotify: SpotifyConnection
    @Environment(\.dismiss) private var dismiss
    @State private var playlists: [SpotifyAPI.SimplePlaylist] = []
    @State private var isLoading = true
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !spotify.hasPlaylistAccess {
                        SpotifyAccessCard(reason: "твоим плейлистам")
                    }
                    if let errorText {
                        Text(errorText).font(.subheadline).foregroundStyle(.orange)
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 18) {
                        ForEach(playlists) { playlist in
                            Button {
                                Task {
                                    do {
                                        try await SpotifyAPI.play(uri: playlist.uri)
                                        try? await Task.sleep(nanoseconds: 800_000_000)
                                        await store.refresh()
                                        dismiss()
                                    } catch {
                                        errorText = playError(error)
                                    }
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ArtworkThumb(url: TopView.image(playlist.images, min: 300), seedText: playlist.name, size: 160)
                                    Text(playlist.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    if let total = playlist.tracks?.total {
                                        Text("\(total) \(RussianPlural.word(total, "трек", "трека", "треков"))")
                                            .font(.caption)
                                            .foregroundStyle(.white.opacity(0.55))
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
            .overlay { if isLoading { ProgressView().tint(.white) } }
            .background(AppBackground())
            .navigationTitle("Мои плейлисты")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } }
            }
            .task(id: spotify.hasPlaylistAccess) {
                isLoading = true
                defer { isLoading = false }
                do {
                    playlists = try await SpotifyAPI.myPlaylists()
                } catch {
                    errorText = error.localizedDescription
                }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Devices

struct DevicesSheet: View {
    @EnvironmentObject private var store: NowPlayingStore
    @Environment(\.dismiss) private var dismiss
    @State private var devices: [SpotifyAPI.Device] = []
    @State private var isLoading = true
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            List {
                if devices.isEmpty && !isLoading {
                    Text("Устройств не видно. Открой Spotify на телефоне, компьютере или колонке — и они появятся здесь.")
                        .foregroundStyle(.white.opacity(0.7))
                        .listRowBackground(Color.white.opacity(0.06))
                }
                if let errorText {
                    Text(errorText).foregroundStyle(.orange).listRowBackground(Color.white.opacity(0.06))
                }
                ForEach(devices.indices, id: \.self) { index in
                    let device = devices[index]
                    Button {
                        guard let id = device.id else { return }
                        Task {
                            do {
                                try await SpotifyAPI.transfer(to: id)
                                try? await Task.sleep(nanoseconds: 800_000_000)
                                await load()
                                await store.refresh()
                            } catch {
                                errorText = playError(error)
                            }
                        }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: Self.symbol(device.type))
                                .font(.title2)
                                .frame(width: 36)
                                .foregroundStyle(device.is_active ? SpotifyTag.green : .white)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name).font(.body.weight(.semibold))
                                Text(device.is_active ? "Играет сейчас" : device.type)
                                    .font(.caption)
                                    .foregroundStyle(device.is_active ? SpotifyTag.green : .white.opacity(0.55))
                            }
                            Spacer()
                            if device.is_active {
                                Image(systemName: "speaker.wave.2.fill").foregroundStyle(SpotifyTag.green)
                            }
                        }
                    }
                    .listRowBackground(Color.white.opacity(0.06))
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .overlay { if isLoading { ProgressView().tint(.white) } }
            .navigationTitle("Где играть")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } }
            }
            .task { await load() }
            .refreshable { await load() }
        }
        .preferredColorScheme(.dark)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            devices = try await SpotifyAPI.devices()
        } catch {
            errorText = error.localizedDescription
        }
    }

    static func symbol(_ type: String) -> String {
        switch type.lowercased() {
        case "computer": return "laptopcomputer"
        case "smartphone": return "iphone"
        case "tablet": return "ipad"
        case "tv", "castvideo": return "tv"
        case "automobile": return "car.fill"
        case "gameconsole": return "gamecontroller.fill"
        default: return "hifispeaker.fill"
        }
    }
}

// MARK: - Party mode

/// Full-screen visualizer: giant ring and wave in the cover's colors.
/// The screen stays on while it's open.
struct PartyView: View {
    @EnvironmentObject private var store: NowPlayingStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let track = store.result?.track
        TimelineView(.animation) { context in
            let phase = context.date.timeIntervalSinceReferenceDate * 1.8
            ZStack {
                Color.black.ignoresSafeArea()
                if let track {
                    RadialGradient(colors: [track.palette.accent.opacity(0.45 + 0.15 * sin(phase * 2.2)), .clear],
                                   center: .center, startRadius: 0, endRadius: 520)
                        .ignoresSafeArea()
                    VStack(spacing: 28) {
                        RingWaveView(
                            levels: Waveform.animated(Waveform.levels(seed: track.seed, count: 64),
                                                      progress: track.progress(at: context.date), phase: phase,
                                                      playing: track.isPlaying),
                            progress: track.progress(at: context.date),
                            colorA: track.palette.accent,
                            colorB: track.palette.accent2,
                            baseColor: .white,
                            artwork: track.artwork,
                            palette: track.palette,
                            breath: track.isPlaying ? 1 + 0.03 * (1 + sin(phase * 2.4)) : 0.94
                        )
                        .frame(width: 340, height: 340)
                        WaveformView(seed: track.seed &+ 1, barCount: 56, progress: track.progress(at: context.date), frame: 0,
                                     isPlaying: track.isPlaying, accent: track.palette.accent, mirrored: true,
                                     phase: phase * 1.3, accent2: track.palette.accent2)
                            .frame(height: 90)
                            .padding(.horizontal, 20)
                        VStack(spacing: 4) {
                            Text(track.title).font(.system(size: 28, weight: .heavy)).lineLimit(1)
                            Text(track.artist).font(.system(size: 18)).opacity(0.7).lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                    }
                } else {
                    Text("Включи музыку 🎉").font(.title.weight(.bold)).foregroundStyle(.white)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 54, height: 54)
            }
            .accessibilityLabel("Закрыть")
        }
        .statusBarHidden()
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

// MARK: - Wallpaper

/// iPhone wallpaper made from the blurred cover (1290 × 2796).
struct CoverWallpaper: View {
    let track: TrackInfo
    var withCover = true

    var body: some View {
        ZStack {
            LinearGradient(colors: [track.palette.accent, track.palette.accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let artwork = track.artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 430, height: 932)
                    .blur(radius: 50)
                    .scaleEffect(1.25)
            }
            LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
            if withCover {
                ArtworkView(image: track.artwork, palette: track.palette, size: 220, corner: 26)
                    .offset(y: 170)
            }
        }
        .frame(width: 430, height: 932)
        .clipped()
    }
}

// MARK: - Notes

struct NoteEditor: View {
    let title: String
    let artist: String
    @ObservedObject private var notes = NotesStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var note = TrackNote()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.title3.weight(.bold))
                        Text(artist).foregroundStyle(.white.opacity(0.6))
                    }
                    Text("Метки").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                    FlowTags(tags: NotesStore.quickTags, selected: Set(note.tags)) { tag in
                        if let index = note.tags.firstIndex(of: tag) {
                            note.tags.remove(at: index)
                        } else {
                            note.tags.append(tag)
                        }
                    }
                    Text("Заметка").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                    TextField("Например: включить на ДР у Маши", text: $note.text, axis: .vertical)
                        .lineLimit(3...8)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.08)))
                    Text("Заметки ищутся во вкладке «История».")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.45))
                }
                .padding(20)
            }
            .background(AppBackground())
            .navigationTitle("Заметка к треку")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Сохранить") {
                        notes.set(note, title: title, artist: artist)
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
            .onAppear { note = notes.note(title: title, artist: artist) ?? TrackNote() }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }
}

/// Wrapping row of tag chips.
struct FlowTags: View {
    let tags: [String]
    let selected: Set<String>
    let toggle: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(tags, id: \.self) { tag in
                Button {
                    toggle(tag)
                } label: {
                    Text(tag)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .background(Capsule().fill(selected.contains(tag) ? Color.white : .white.opacity(0.1)))
                        .foregroundStyle(selected.contains(tag) ? Color.black : .white)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
