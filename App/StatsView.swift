import Charts
import SwiftUI
import UniformTypeIdentifiers

struct StatsView: View {
    @EnvironmentObject private var spotify: SpotifyConnection
    @EnvironmentObject private var live: LiveUpdater
    @ObservedObject private var log = ListeningLog.shared

    @AppStorage("statsPeriod") private var periodRaw = StatsPeriod.week.rawValue
    @State private var customStart = Calendar.current.date(byAdding: .day, value: -13, to: Date()) ?? Date()
    @State private var customEnd = Date()
    @State private var shareImage: Image?
    @State private var showImporter = false
    @State private var showWrapped = ScreenshotMode.screen == "wrapped"
    @State private var isImporting = false
    @State private var importMessage: AppMessage?
    @Environment(\.displayScale) private var displayScale

    private let pink = Color(red: 0.98, green: 0.24, blue: 0.35)
    private let accent = Color(red: 0.24, green: 0.89, blue: 1.0)

    private var period: StatsPeriod { StatsPeriod(rawValue: periodRaw) ?? .week }
    private var interval: DateInterval { period.interval(customStart: customStart, customEnd: customEnd) }

    var body: some View {
        let stats = ListeningStats(plays: log.allPlays, interval: interval)

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    periodPicker
                    if let range = period.spotifyRange {
                        SpotifyTopCard(range: range)
                    }
                    if stats.trackCount == 0 {
                        emptyState
                    } else {
                        hero(stats)
                        Button {
                            showWrapped = true
                        } label: {
                            Label("Мой Wrapped за этот период", systemImage: "sparkles.rectangle.stack.fill")
                                .fontWeight(.bold)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: 0xEC4899))
                        tiles(stats)
                        if period != .all {
                            ComparePeriodsCard(plays: log.allPlays, interval: interval, period: period)
                        }
                        DailyGoalCard(plays: log.allPlays)
                        ListeningCalendarCard(plays: log.allPlays)
                        if period == .today {
                            hoursChart(stats, title: "По часам")
                        } else {
                            daysChart(stats)
                            hoursChart(stats, title: "Когда ты слушаешь")
                        }
                        sourcesCard(stats)
                        rankedCard(title: "Топ артистов", symbol: "music.mic", items: stats.topArtists, circle: true,
                                   note: "По минутам прослушивания за выбранный период")
                        rankedCard(title: "Топ треков", symbol: "music.note", items: stats.topTracks, circle: false,
                                   note: "По числу прослушиваний за выбранный период")
                        DiscoveriesCard(allPlays: log.allPlays, interval: interval)
                        shareButton
                    }
                    RecordsCard(plays: log.allPlays)
                    AchievementsCard(plays: log.allPlays)
                    TimeMachineCard(plays: log.allPlays)
                    WeeklyReportCard()
                    historyImportCard
                    BackupCard()
                    Text("Статистика, история и «Сегодня» считаются из одного дневника SkyTify на этом iPhone: он пишет музыку, пока SkyTify открыт или включено «Мгновенное обновление», подтягивает последние 50 треков из Spotify и всю историю из загруженного файла. Вкладка «Топ» показывает данные самого Spotify и медиатеки «Музыки», поэтому там цифры другие.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.45))
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 8)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(ScreenshotMode.anchor)
            .background(AppBackground())
            .navigationTitle("Статистика")
            .refreshable { await importSpotify() }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result, !urls.isEmpty else { return }
                Task { await importExport(urls) }
            }
            .alert(item: $importMessage) { message in
                Alert(title: Text(message.title), message: Text(message.text), dismissButton: .default(Text("OK")))
            }
        }
        .foregroundStyle(.white)
        .task { await importSpotify() }
        .fullScreenCover(isPresented: $showWrapped) {
            WrappedView(stats: stats, periodText: intervalText)
        }
        .task(id: shareKey(stats)) { renderShareCard(stats) }
    }

    private func importSpotify() async {
        guard spotify.hasStatsAccess, let recent = try? await SpotifyAPI.recentlyPlayed() else { return }
        log.importSpotify(recent)
    }

    // MARK: Period

    private var periodPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(StatsPeriod.allCases) { option in
                        Button {
                            withAnimation(.spring(duration: 0.35)) { periodRaw = option.rawValue }
                        } label: {
                            Text(option == .custom ? "Свой период" : option.rawValue)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .foregroundStyle(option == period ? Color.black : Color.white)
                                .background(Capsule().fill(option == period ? Color.white : Color.white.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)

            if period == .custom {
                HStack(spacing: 12) {
                    DatePicker("С", selection: $customStart, in: ...Date(), displayedComponents: .date)
                    DatePicker("по", selection: $customEnd, in: ...Date(), displayedComponents: .date)
                }
                .font(.subheadline.weight(.semibold))
                .environment(\.locale, Locale(identifier: "ru_RU"))
                .padding(12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Text(intervalText)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.55))
        }
    }

    private var intervalText: String {
        if period == .all {
            guard let first = log.allPlays.last?.startedAt else { return "За всё время" }
            return "С \(first.formatted(.dateTime.day().month(.wide).year())) по сегодня"
        }
        let end = interval.end.addingTimeInterval(-1)
        let style = Date.FormatStyle.dateTime.day().month(.wide).locale(Locale(identifier: "ru_RU"))
        if Calendar.current.isDate(interval.start, inSameDayAs: end) {
            return interval.start.formatted(style.weekday(.wide))
        }
        let calendar = Calendar.current
        let sameYear = calendar.component(.year, from: interval.start) == calendar.component(.year, from: end)
        return "\(interval.start.formatted(sameYear ? style : style.year())) — \(end.formatted(style.year()))"
    }

    // MARK: Blocks

    private var emptyState: some View {
        Card(title: "Пока пусто", symbol: "music.note.list", tint: accent) {
            Text("За этот период SkyTify ещё ничего не записал. Включи музыку, пока приложение открыто, и статистика начнёт копиться.")
                .cardText()
            if !live.isEnabled {
                Text("💡 Включи «Мгновенное обновление» на вкладке «Виджет», чтобы SkyTify записывал музыку и в фоне.")
                    .cardText()
            }
            if spotify.isConnected && !spotify.hasStatsAccess {
                Text("💡 Переподключи Spotify на вкладке «Топ», чтобы подтянуть историю из Spotify.")
                    .cardText()
            }
        }
    }

    private func hero(_ stats: ListeningStats) -> some View {
        let minutes = Int(stats.minutes.rounded())
        return VStack(spacing: 6) {
            Text(minutes.formatted())
                .font(.system(size: 64, weight: .heavy, design: .rounded))
                .contentTransition(.numericText())
                .foregroundStyle(LinearGradient(colors: [.white, accent], startPoint: .top, endPoint: .bottom))
            Text(RussianPlural.word(minutes, "минута музыки", "минуты музыки", "минут музыки"))
                .font(.headline)
                .foregroundStyle(.white.opacity(0.8))
            if let persona = stats.persona {
                Text("\(persona.emoji) \(persona.title)")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(.white.opacity(0.12)))
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func tiles(_ stats: ListeningStats) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            StatTile(value: stats.trackCount.formatted(), label: RussianPlural.word(stats.trackCount, "трек", "трека", "треков"), symbol: "music.note", tint: accent)
            StatTile(value: stats.artistCount.formatted(), label: RussianPlural.word(stats.artistCount, "артист", "артиста", "артистов"), symbol: "music.mic", tint: .purple)
            StatTile(value: "\(stats.streak)", label: RussianPlural.word(stats.streak, "день подряд", "дня подряд", "дней подряд"), symbol: "flame.fill", tint: .orange)
            StatTile(value: String(format: "%.1f", stats.minutes / 60), label: "часов", symbol: "clock.fill", tint: SpotifyTag.green)
        }
    }

    private func daysChart(_ stats: ListeningStats) -> some View {
        let unit = stats.bucketUnit
        let title = unit == .day ? "По дням" : (unit == .weekOfYear ? "По неделям" : "По месяцам")
        return Card(title: title, symbol: "calendar", tint: accent) {
            Chart(stats.days) { day in
                BarMark(
                    x: .value("Период", day.day, unit: unit),
                    y: .value("Минуты", day.minutes)
                )
                .foregroundStyle(LinearGradient(colors: [accent, .purple], startPoint: .top, endPoint: .bottom))
                .cornerRadius(4)
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(.white.opacity(0.1))
                    AxisValueLabel().foregroundStyle(.white.opacity(0.6))
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                    if unit == .month {
                        AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits)).foregroundStyle(.white.opacity(0.6))
                    } else {
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated)).foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            .environment(\.locale, Locale(identifier: "ru_RU"))
            .frame(height: 170)
            if let best = stats.days.max(by: { $0.minutes < $1.minutes }), best.minutes > 0 {
                Text(bestText(best, unit: unit))
                    .cardText()
            }
        }
    }

    private func hoursChart(_ stats: ListeningStats, title: String) -> some View {
        Card(title: title, symbol: "clock", tint: .orange) {
            Chart(stats.hours) { hour in
                BarMark(
                    x: .value("Час", hour.hour),
                    y: .value("Минуты", hour.minutes)
                )
                .foregroundStyle(hour.hour == stats.peakHour ? Color.orange : Color.orange.opacity(0.4))
                .cornerRadius(3)
            }
            .chartXScale(domain: 0...23)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                    AxisValueLabel {
                        if let hour = value.as(Int.self) { Text("\(hour):00") }
                    }
                    .foregroundStyle(.white.opacity(0.6))
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 120)
            if let peak = stats.peakHour, let persona = stats.persona {
                Text("Чаще всего ты слушаешь около \(peak):00 — \(persona.title.lowercased()) \(persona.emoji)")
                    .cardText()
            }
        }
    }

    private func sourcesCard(_ stats: ListeningStats) -> some View {
        let total = max(stats.minutes, 0.0001)
        let parts: [(name: String, minutes: Double, color: Color)] = [
            ("Spotify", stats.spotifyMinutes, SpotifyTag.green),
            ("«Музыка»", stats.appleMinutes, pink),
        ]
        return Card(title: "Откуда музыка", symbol: "chart.pie.fill", tint: .white) {
            HStack(spacing: 20) {
                Chart(parts, id: \.name) { part in
                    SectorMark(angle: .value("Минуты", part.minutes), innerRadius: .ratio(0.62), angularInset: 2)
                        .foregroundStyle(part.color)
                        .cornerRadius(4)
                }
                .frame(width: 110, height: 110)

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(parts, id: \.name) { part in
                        HStack(spacing: 8) {
                            Circle().fill(part.color).frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(part.name).font(.subheadline.weight(.semibold))
                                Text("\(Int((part.minutes / total * 100).rounded()))% · \(Int(part.minutes.rounded())) мин")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                    }
                }
            }
        }
    }

    private func rankedCard(title: String, symbol: String, items: [ListeningStats.Ranked], circle: Bool, note: String) -> some View {
        Card(title: title, symbol: symbol, tint: circle ? .purple : accent) {
            Text(note).font(.caption).foregroundStyle(.white.opacity(0.5))
            let maxValue = items.map(\.value).max() ?? 1
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                RankedRow(rank: index + 1, item: item, circle: circle,
                          fraction: item.value / max(maxValue, 0.0001),
                          valueText: circle ? item.subtitle : "\(Int(item.value)) ×")
            }
        }
    }

    // MARK: Full Spotify history

    private var historyImportCard: some View {
        Card(title: "Вся история Spotify", symbol: "tray.and.arrow.down.fill", tint: SpotifyTag.green) {
            Text("Spotify отдаёт приложениям только последние 50 треков. Всю историю за годы можно загрузить файлом из твоих данных Spotify — тогда «Всё время» покажет всё с первого дня аккаунта.")
                .cardText()
            DisclosureGroup("Как получить файл") {
                VStack(alignment: .leading, spacing: 8) {
                    Step(1, "Открой spotify.com → Аккаунт → «Конфиденциальность» (кнопка ниже).")
                    Step(2, "В «Скачать свои данные» отметь «Расширенная история потоковой передачи» и нажми «Запросить данные».")
                    Step(3, "Подтверди запрос в письме от Spotify. Архив придёт на почту: обычно за несколько дней, максимум за 30.")
                    Step(4, "Скачай архив из письма → в «Файлах» нажми на него, чтобы распаковать.")
                    Step(5, "Нажми «Загрузить файлы» и выбери все Streaming_History_Audio_….json.")
                    Text("Пришёл архив «Spotify Technical Log Information»? Это технический журнал за последние полгода — его тоже можно загрузить: выбери в нём RawCoreStream.json и RawCoreStream_1.json. Названия треков SkyTify узнает у Spotify, поэтому Spotify должен быть подключён.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                    Link(destination: URL(string: "https://www.spotify.com/account/privacy/")!) {
                        Label("Открыть «Конфиденциальность» Spotify", systemImage: "safari")
                    }
                    .padding(.top, 4)
                }
                .padding(.top, 8)
            }
            .font(.subheadline.weight(.semibold))
            .tint(.white)
            Button {
                showImporter = true
            } label: {
                HStack {
                    if isImporting { ProgressView().tint(.black) }
                    Label(isImporting ? "Загружаю…" : "Загрузить файлы", systemImage: "doc.badge.plus")
                        .fontWeight(.bold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(SpotifyTag.green)
            .foregroundStyle(.black)
            .disabled(isImporting)
        }
    }

    private func importExport(_ urls: [URL]) async {
        isImporting = true
        defer { isImporting = false }
        let summary = await log.importSpotifyExport(urls)
        if summary.files == 0 {
            importMessage = AppMessage(title: "Не получилось прочитать файлы",
                                       text: "Выбери файлы Streaming_History_Audio_….json, StreamingHistory_music_….json или RawCoreStream….json из распакованного архива Spotify.")
            return
        }
        var lines = ["Добавлено прослушиваний: \(summary.added.formatted())"]
        if let earliest = summary.earliest {
            lines.append("История с \(earliest.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "ru_RU"))))")
        }
        if summary.duplicates > 0 { lines.append("Уже были: \(summary.duplicates.formatted())") }
        if summary.tooShort > 0 { lines.append("Короче 30 секунд (Spotify их не считает): \(summary.tooShort.formatted())") }
        if summary.noTrack > 0 { lines.append("Без названия трека (подкасты, видео): \(summary.noTrack.formatted())") }
        if summary.technicalLog && summary.unnamed > 0 {
            lines.append(spotify.isConnected
                ? "Spotify не назвал треки: \(summary.unnamed.formatted()). Попробуй загрузить ещё раз позже."
                : "Подключи Spotify во вкладке «Виджет» и загрузи ещё раз: в этом файле только коды треков, названия я узнаю у Spotify.")
        }
        if summary.noDate > 0 { lines.append("Не понял дату: \(summary.noDate.formatted())") }
        if summary.added == 0 && summary.duplicates == 0 && !summary.technicalLog && !summary.sampleKeys.isEmpty {
            lines.append("Поля в файле: \(summary.sampleKeys.prefix(12).joined(separator: ", ")) — пришли этот скриншот, и я поправлю загрузку.")
        }
        if !summary.unreadable.isEmpty { lines.append("Не прочитались: \(summary.unreadable.joined(separator: ", "))") }
        importMessage = AppMessage(title: summary.added > 0 ? "История загружена 🎉" : "Ничего не добавилось",
                                   text: lines.joined(separator: "\n"))
        if summary.added > 0 { periodRaw = StatsPeriod.all.rawValue }
    }

    private func bestText(_ best: ListeningStats.DayMinutes, unit: Calendar.Component) -> String {
        let ru = Locale(identifier: "ru_RU")
        let minutes = RussianPlural.minutes(Int(best.minutes.rounded()))
        switch unit {
        case .month:
            return "Самый музыкальный месяц — \(best.day.formatted(.dateTime.month(.wide).year().locale(ru))): \(minutes)"
        case .weekOfYear:
            return "Самая музыкальная неделя — с \(best.day.formatted(.dateTime.day().month(.wide).year().locale(ru))): \(minutes)"
        default:
            return "Самый музыкальный день — \(best.day.formatted(.dateTime.day().month(.wide).locale(ru))): \(minutes)"
        }
    }

    // MARK: Sharing

    private var shareButton: some View {
        Group {
            if let shareImage {
                ShareLink(item: shareImage, preview: SharePreview("Моя музыка в SkyTify", image: shareImage)) {
                    Label("Поделиться статистикой", systemImage: "square.and.arrow.up")
                        .fontWeight(.bold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)
            }
        }
    }

    private func shareKey(_ stats: ListeningStats) -> String {
        "\(periodRaw)|\(stats.trackCount)|\(Int(stats.minutes))|\(customStart.timeIntervalSince1970)|\(customEnd.timeIntervalSince1970)"
    }

    private func renderShareCard(_ stats: ListeningStats) {
        guard stats.trackCount > 0 else {
            shareImage = nil
            return
        }
        let renderer = ImageRenderer(content: ShareCard(stats: stats, periodText: intervalText))
        renderer.scale = max(displayScale, 2)
        if let uiImage = renderer.uiImage {
            shareImage = Image(uiImage: uiImage)
        }
    }
}

// MARK: - Pieces

private struct StatTile: View {
    let value: String
    let label: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 28, weight: .heavy, design: .rounded))
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct RankedRow: View {
    let rank: Int
    let item: ListeningStats.Ranked
    let circle: Bool
    let fraction: Double
    let valueText: String
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if let url = URL.spotify(item.uri) { openURL(url) }
        } label: {
            HStack(spacing: 12) {
                Text("\(rank)")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(rank <= 3 ? Color.yellow : Color.white.opacity(0.5))
                    .frame(width: 22)
                ArtworkThumb(url: item.artworkURL, seedText: item.title, size: 44, circle: circle)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if !circle {
                        Text(item.subtitle).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                    GeometryReader { geo in
                        Capsule()
                            .fill(LinearGradient(colors: [.purple, Color(red: 0.24, green: 0.89, blue: 1.0)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, geo.size.width * fraction))
                    }
                    .frame(height: 4)
                }
                Text(valueText)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .buttonStyle(.plain)
    }
}

/// The picture shared from the Stats tab.
private struct ShareCard: View {
    let stats: ListeningStats
    let periodText: String
    private let profile = ProfileStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                if profile.hasProfile {
                    AvatarView(image: profile.avatar, name: profile.name, size: 34)
                    Text(profile.displayName).font(.system(size: 20, weight: .heavy)).lineLimit(1)
                } else {
                    Image(systemName: "waveform").font(.system(size: 20, weight: .bold))
                    Text("SkyTify").font(.system(size: 22, weight: .heavy, design: .rounded))
                }
                Spacer()
                Text(periodText).font(.system(size: 11, weight: .semibold)).opacity(0.7).lineLimit(1)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text(Int(stats.minutes.rounded()).formatted())
                    .font(.system(size: 72, weight: .heavy, design: .rounded))
                Text(RussianPlural.word(Int(stats.minutes.rounded()), "минута музыки", "минуты музыки", "минут музыки"))
                    .font(.system(size: 18, weight: .bold))
                    .opacity(0.85)
                if let persona = stats.persona {
                    Text("\(persona.emoji) \(persona.title)")
                        .font(.system(size: 16, weight: .bold))
                        .padding(.top, 8)
                }
            }

            section("Топ артистов", stats.topArtists.prefix(3).map { ($0.title, $0.subtitle) })
            section("Топ треков", stats.topTracks.prefix(3).map { ($0.title, $0.subtitle) })

            Spacer(minLength: 0)
            HStack {
                Text("\(stats.trackCount) \(RussianPlural.word(stats.trackCount, "трек", "трека", "треков")) · \(stats.artistCount) \(RussianPlural.word(stats.artistCount, "артист", "артиста", "артистов"))")
                Spacer()
                if stats.streak > 1 { Text("🔥 \(stats.streak)") }
            }
            .font(.system(size: 13, weight: .semibold))
            .opacity(0.75)
        }
        .foregroundStyle(.white)
        .padding(28)
        .frame(width: 360, height: 640)
        .background(
            ZStack {
                LinearGradient(colors: [Color(red: 0.23, green: 0.12, blue: 0.55), Color(red: 0.02, green: 0.03, blue: 0.09)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Color(red: 0.11, green: 0.73, blue: 0.33).opacity(0.45), .clear],
                               center: .bottomTrailing, startRadius: 0, endRadius: 380)
            }
        )
    }

    private func section(_ title: String, _ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .heavy))
                .tracking(1.5)
                .opacity(0.6)
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1)").font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundStyle(.yellow)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.0).font(.system(size: 16, weight: .bold)).lineLimit(1)
                        Text(row.1).font(.system(size: 12)).opacity(0.65).lineLimit(1)
                    }
                }
            }
        }
    }
}
