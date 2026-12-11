import SwiftUI

/// "Мой Wrapped": the chosen period as story slides, each one shareable.
struct WrappedView: View {
    let stats: ListeningStats
    let periodText: String
    @Environment(\.dismiss) private var dismiss
    @State private var page = ScreenshotMode.page
    @State private var shareImage: Image?

    private var slideCount: Int { 6 }

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $page) {
                ForEach(0..<slideCount, id: \.self) { index in
                    WrappedSlide(stats: stats, periodText: periodText, index: index, live: true)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()

            VStack(spacing: 12) {
                HStack(spacing: 4) {
                    ForEach(0..<slideCount, id: \.self) { index in
                        Capsule()
                            .fill(.white.opacity(index <= page ? 0.95 : 0.3))
                            .frame(height: 3)
                    }
                }
                HStack {
                    Text("Мой Wrapped").font(.headline)
                    Spacer()
                    if let shareImage {
                        ShareLink(item: shareImage, preview: SharePreview("Мой Wrapped", image: shareImage)) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(width: 44, height: 44)
                        }
                    }
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Закрыть")
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        .task(id: page) { render() }
    }

    private func render() {
        let renderer = ImageRenderer(
            content: WrappedSlide(stats: stats, periodText: periodText, index: page, live: false)
                .frame(width: 360, height: 640)
        )
        renderer.scale = 3
        shareImage = renderer.uiImage.map { Image(uiImage: $0) }
    }
}

struct WrappedSlide: View {
    let stats: ListeningStats
    let periodText: String
    let index: Int
    /// Live slides animate in; the shared picture is drawn still.
    let live: Bool
    @State private var shown = false
    private let profile = ProfileStore.shared

    private var palettes: [[Color]] {
        [
            [Color(hex: 0x6D28D9), Color(hex: 0xEC4899)],
            [Color(hex: 0x0F766E), Color(hex: 0x22D3EE)],
            [Color(hex: 0x1D4ED8), Color(hex: 0x8B5CF6)],
            [Color(hex: 0xC2410C), Color(hex: 0xFACC15)],
            [Color(hex: 0xBE123C), Color(hex: 0xF97316)],
            [Color(hex: 0x111827), Color(hex: 0x4C1D95)],
        ]
    }

    var body: some View {
        let colors = palettes[index % palettes.count]
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.white.opacity(0.18), .clear], center: .topTrailing, startRadius: 0, endRadius: 420)
            content
                .padding(28)
                .padding(.top, live ? 70 : 20)
                .opacity(shown || !live ? 1 : 0)
                .offset(y: shown || !live ? 0 : 30)
        }
        .foregroundStyle(.white)
        .onAppear {
            withAnimation(.spring(duration: 0.7).delay(0.1)) { shown = true }
        }
        .onDisappear { shown = false }
    }

    @ViewBuilder
    private var content: some View {
        switch index {
        case 0: minutesSlide
        case 1: topArtistSlide
        case 2: topTracksSlide
        case 3: personaSlide
        case 4: rhythmSlide
        default: summarySlide
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 13, weight: .heavy))
            .tracking(2)
            .opacity(0.75)
    }

    private var minutesSlide: some View {
        let minutes = Int(stats.minutes.rounded())
        return VStack(alignment: .leading, spacing: 14) {
            caption(periodText)
            Spacer()
            if profile.hasProfile {
                AvatarView(image: profile.avatar, name: profile.name, size: 64)
            }
            Text(profile.trimmedName.isEmpty ? "Ты слушал музыку" : "\(profile.trimmedName), ты слушал музыку")
                .font(.system(size: 26, weight: .bold))
            Text(minutes.formatted())
                .font(.system(size: 96, weight: .heavy, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(RussianPlural.word(minutes, "минуту", "минуты", "минут"))
                .font(.system(size: 30, weight: .bold))
            Text("Это \(String(format: "%.1f", stats.minutes / 60)) ч — \(stats.trackCount) \(RussianPlural.word(stats.trackCount, "трек", "трека", "треков"))")
                .font(.system(size: 17, weight: .medium))
                .opacity(0.8)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var topArtistSlide: some View {
        if let top = stats.topArtists.first {
            VStack(spacing: 18) {
                caption("Артист периода")
                Spacer()
                ArtworkThumb(url: top.artworkURL, seedText: top.title, size: 200, circle: true)
                    .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 3))
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                Text(top.title)
                    .font(.system(size: 38, weight: .heavy))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .lineLimit(2)
                Text(top.subtitle + " вместе")
                    .font(.system(size: 18, weight: .semibold))
                    .opacity(0.8)
                Spacer()
            }
        } else {
            emptySlide
        }
    }

    private var topTracksSlide: some View {
        VStack(alignment: .leading, spacing: 16) {
            caption("Твои треки")
            Spacer()
            ForEach(Array(stats.topTracks.prefix(5).enumerated()), id: \.offset) { index, track in
                HStack(spacing: 14) {
                    Text("\(index + 1)")
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                        .frame(width: 32)
                    ArtworkThumb(url: track.artworkURL, seedText: track.title, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(.system(size: 17, weight: .bold)).lineLimit(1)
                        Text(track.subtitle).font(.system(size: 14)).opacity(0.75).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            if stats.topTracks.isEmpty { Text("Пока пусто").font(.title2.weight(.bold)) }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var personaSlide: some View {
        if let persona = stats.persona, let hour = stats.peakHour {
            VStack(spacing: 16) {
                caption("Кто ты как слушатель")
                Spacer()
                Text(persona.emoji).font(.system(size: 120))
                Text(persona.title)
                    .font(.system(size: 38, weight: .heavy))
                    .multilineTextAlignment(.center)
                Text("Чаще всего музыка играет около \(hour):00")
                    .font(.system(size: 18, weight: .semibold))
                    .opacity(0.8)
                Spacer()
            }
        } else {
            emptySlide
        }
    }

    private var rhythmSlide: some View {
        let activeDays = Set(stats.plays.map { Calendar.current.startOfDay(for: $0.startedAt) }).count
        return VStack(alignment: .leading, spacing: 22) {
            caption("Твой ритм")
            Spacer()
            bigNumber("\(activeDays)", RussianPlural.word(activeDays, "день с музыкой", "дня с музыкой", "дней с музыкой"))
            bigNumber("\(stats.artistCount)", RussianPlural.word(stats.artistCount, "артист", "артиста", "артистов"))
            bigNumber("🔥 \(stats.streak)", RussianPlural.word(stats.streak, "день подряд", "дня подряд", "дней подряд"))
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bigNumber(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(size: 54, weight: .heavy, design: .rounded))
            Text(label).font(.system(size: 18, weight: .semibold)).opacity(0.8)
        }
    }

    private var summarySlide: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                if profile.hasProfile {
                    AvatarView(image: profile.avatar, name: profile.name, size: 40)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(profile.displayName).font(.system(size: 18, weight: .heavy)).lineLimit(1)
                        Text("SkyTify Wrapped").font(.system(size: 13, weight: .bold)).opacity(0.7)
                    }
                } else {
                    Image(systemName: "waveform")
                    Text("SkyTify Wrapped").font(.system(size: 20, weight: .heavy))
                }
            }
            caption(periodText)
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    caption("Артисты")
                    ForEach(Array(stats.topArtists.prefix(5).enumerated()), id: \.offset) { index, artist in
                        Text("\(index + 1). \(artist.title)").font(.system(size: 15, weight: .bold)).lineLimit(1)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    caption("Треки")
                    ForEach(Array(stats.topTracks.prefix(5).enumerated()), id: \.offset) { index, track in
                        Text("\(index + 1). \(track.title)").font(.system(size: 15, weight: .bold)).lineLimit(1)
                    }
                }
            }
            Spacer()
            HStack(alignment: .bottom) {
                bigNumber(Int(stats.minutes.rounded()).formatted(), "минут музыки")
                Spacer()
                if let persona = stats.persona {
                    Text(persona.emoji).font(.system(size: 54))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptySlide: some View {
        VStack(spacing: 12) {
            Spacer()
            Text("🎧").font(.system(size: 80))
            Text("Нужно немного больше музыки").font(.title2.weight(.bold)).multilineTextAlignment(.center)
            Spacer()
        }
    }
}
