import AuthenticationServices
import MediaPlayer
import SwiftUI
import UIKit
import WidgetKit

struct ContentView: View {
    @EnvironmentObject private var spotify: SpotifyConnection
    @EnvironmentObject private var music: MusicAccess
    @EnvironmentObject private var live: LiveUpdater
    @EnvironmentObject private var activities: LiveActivityManager
    @Environment(\.webAuthenticationSession) private var webAuth

    @EnvironmentObject private var store: NowPlayingStore
    private var nowPlaying: NowPlayingSource.Result? { store.result }
    @State private var previewSize: PreviewSize = .medium
    @AppStorage("widgetTab.section") private var section = "settings"

    private var palette: Palette { nowPlaying?.track?.palette ?? .idle }

    private var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "?"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 18) {
                    header
                    Picker("Раздел", selection: $section.animation(.spring(duration: 0.4))) {
                        Text("Настройки").tag("settings")
                        Text("Дизайн Pulse").tag("design")
                    }
                    .pickerStyle(.segmented)
                    if section == "design" {
                        PulseStudioView()
                    } else {
                        preview
                        liveCard
                        CloudAccountCard()
                        AppearanceCard()
                        spotifyCard.id("spotify")
                        musicCard
                        howToCard
                        diagnosticsCard
                    }
                    Text("SkyTify не собирает данные: вход в Spotify и токены хранятся только на этом iPhone.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.45))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                        .padding(.bottom, 24)
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(ScreenshotMode.anchor)
            .onChange(of: spotify.connectRequested) { _, requested in
                guard requested else { return }
                spotify.connectRequested = false
                section = "settings"
                withAnimation { proxy.scrollTo("spotify", anchor: .top) }
                if !spotify.isConnected && spotify.hasValidClientID {
                    Task { await spotify.connect(using: webAuth) }
                }
            }
        }
        .background {
            ArtworkBackground(artwork: nowPlaying?.track?.artwork, palette: palette)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.8), value: nowPlaying?.track?.title)
        }
        .foregroundStyle(.white)
        .alert(item: $spotify.message) { message in
            Alert(title: Text(message.title), message: Text(message.text), dismissButton: .default(Text("OK")))
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 6) {
            ProfileHeaderButton()
                .padding(.bottom, 10)
            HStack(spacing: 10) {
                Image(systemName: "waveform")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(palette.accent)
                    .symbolEffect(.variableColor.iterative, isActive: nowPlaying?.track?.isPlaying == true)
                Text("SkyTify")
                    .font(.system(size: 38, weight: .heavy, design: .rounded))
            }
            Text("Виджет «Сейчас играет» для Spotify и «Музыки»")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.7))
            Text("версия \(appVersion)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.4))
        }
        .padding(.top, 24)
    }

    // MARK: Live preview

    enum PreviewSize: String, CaseIterable, Identifiable {
        case small = "Маленький"
        case medium = "Средний"
        case large = "Большой"
        var id: String { rawValue }

        var size: CGSize {
            switch self {
            case .small: return CGSize(width: 158, height: 158)
            case .medium: return CGSize(width: 338, height: 158)
            case .large: return CGSize(width: 338, height: 354)
            }
        }

        var family: WidgetFamily {
            switch self {
            case .small: return .systemSmall
            case .medium: return .systemMedium
            case .large: return .systemLarge
            }
        }
    }

    private var preview: some View {
        VStack(spacing: 12) {
            Picker("Размер", selection: $previewSize.animation(.spring(duration: 0.4))) {
                ForEach(PreviewSize.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            TimelineView(.periodic(from: .now, by: NowPlayingProvider.step)) { context in
                widgetPreview(at: context.date)
            }
            .fontDesign(.rounded)
            .frame(width: previewSize.size.width, height: previewSize.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
            .animation(.easeInOut(duration: 0.6), value: nowPlaying?.track?.title)

            Text(previewCaption)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
        }
    }

    private var previewCaption: String {
        guard let track = nowPlaying?.track else {
            return "Так виджет выглядит, когда ничего не играет. Включи музыку, и здесь появится живое превью."
        }
        let source = track.source == .spotify ? "Spotify" : "«Музыки»"
        return "Живое превью: трек из \(source). На экране «Домой» будет так же."
    }

    @ViewBuilder
    private func widgetPreview(at date: Date) -> some View {
        let track = nowPlaying?.track
        let entry = NowPlayingEntry(
            date: date,
            track: track,
            frame: track.map { Int($0.elapsed(at: date) / NowPlayingProvider.step) } ?? 0,
            spotifyConnected: nowPlaying?.spotifyConnected ?? spotify.isConnected,
            spotifyError: nowPlaying?.spotifyError
        )
        ZStack {
            ArtworkBackground(artwork: track?.artwork, palette: track?.palette ?? .idle)
            if let track {
                switch previewSize {
                case .small: SmallNowPlayingView(entry: entry, track: track)
                case .medium: MediumNowPlayingView(entry: entry, track: track)
                case .large: LargeNowPlayingView(entry: entry, track: track)
                }
            } else {
                IdleView(family: previewSize.family, spotifyConnected: entry.spotifyConnected,
                         spotifyError: entry.spotifyError)
            }
        }
    }

    // MARK: Instant update

    private var liveCard: some View {
        Card(title: "Мгновенное обновление", symbol: "bolt.fill", tint: .yellow) {
            Toggle(isOn: $live.isEnabled) {
                Text(live.isEnabled ? "Включено" : "Выключено").font(.subheadline.weight(.semibold))
            }
            .tint(.yellow)
            Text("Виджет меняет трек через пару секунд после переключения. SkyTify тихо работает в фоне: звук не играет и музыке не мешает, но батарея садится чуть быстрее.")
                .cardText()
            Divider().overlay(.white.opacity(0.15))
            Toggle(isOn: $activities.isEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Экран блокировки и Dynamic Island").font(.subheadline.weight(.semibold))
                    Text(activities.systemAllows
                         ? "Плашка с треком и кнопками. Появляется, когда открываешь SkyTify во время музыки."
                         : "Выключено в Настройках → SkyTify → Live Activity")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .tint(.yellow)
            if live.isEnabled {
                if let lastChange = live.lastChange {
                    StatusRow(ok: true, text: "Последнее обновление: " + lastChange.formatted(date: .omitted, time: .standard))
                } else {
                    StatusRow(ok: live.isRunning, text: live.isRunning ? "Следит за музыкой" : "Не запустилось, переключи ещё раз")
                }
                Label("Не закрывай SkyTify свайпом из списка приложений, иначе слежение остановится.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.yellow.opacity(0.85))
            }
        }
    }

    // MARK: Spotify

    private var spotifyCard: some View {
        Card(title: "Spotify", symbol: "antenna.radiowaves.left.and.right", tint: SpotifyTag.green) {
            if spotify.isConnected {
                StatusRow(ok: true, text: "Подключено" + (spotify.userName.map { ": \($0)" } ?? ""))
                Text("Виджет показывает, что играет в твоём Spotify на любом устройстве. Кнопки управления работают с Premium.")
                    .cardText()
                if !SpotifySessionStore.usesSharedContainer {
                    widgetKeySection
                }
                Button(role: .destructive) {
                    spotify.disconnect()
                } label: {
                    Label("Отключить Spotify", systemImage: "xmark.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.red)
            } else {
                StatusRow(ok: false, text: "Не подключено")

                VStack(alignment: .leading, spacing: 6) {
                    Text("Client ID").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                    TextField("32 символа с developer.spotify.com", text: $spotify.clientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.callout, design: .monospaced))
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.3)))
                }

                CopyRow(label: "Redirect URI", value: SpotifyAPI.redirectURI)

                Button {
                    Task { await spotify.connect(using: webAuth) }
                } label: {
                    HStack {
                        if spotify.isWorking { ProgressView().tint(.black) }
                        Text("Подключить Spotify").fontWeight(.bold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(SpotifyTag.green)
                .foregroundStyle(.black)
                .disabled(spotify.isWorking || !spotify.hasValidClientID)

                DisclosureGroup("Где взять Client ID") {
                    VStack(alignment: .leading, spacing: 8) {
                        Step(1, "Открой developer.spotify.com/dashboard и войди своим Spotify.")
                        Step(2, "Create app → любое имя и описание.")
                        Step(3, "В Redirect URIs вставь адрес выше (кнопка копирования) → Add.")
                        Step(4, "Отметь Web API → Save.")
                        Step(5, "Settings → скопируй Client ID и вставь сюда.")
                        Step(6, "User Management → добавь email своего Spotify‑аккаунта.")
                        Link(destination: URL(string: "https://developer.spotify.com/dashboard")!) {
                            Label("Открыть Spotify for Developers", systemImage: "safari")
                        }
                        .padding(.top, 4)
                    }
                    .padding(.top, 8)
                }
                .font(.subheadline.weight(.semibold))
                .tint(.white)
            }
        }
    }

    /// Installs without an App Group: the widget needs its own Spotify login.
    private var widgetKeySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Ещё один шаг для виджета", systemImage: "key.fill")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.yellow)
            Text("Твоя программа для установки не создала общую папку для приложения и виджета, поэтому виджету нужен свой ключ Spotify.")
                .cardText()
            VStack(alignment: .leading, spacing: 8) {
                Step(1, "Нажми кнопку ниже и подтверди вход: ключ скопируется.")
                Step(2, "Зажми виджет SkyTify на экране «Домой» → «Изменить виджет».")
                Step(3, "Нажми на поле «Ключ Spotify» → «Вставить» → закрой.")
            }
            Button {
                Task { await spotify.copyWidgetKey(using: webAuth) }
            } label: {
                HStack {
                    if spotify.isWorking { ProgressView().tint(.black) }
                    Label(spotify.widgetKeyCopied ? "Скопировать ключ ещё раз" : "Скопировать ключ для виджета",
                          systemImage: "doc.on.doc.fill")
                        .fontWeight(.bold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(.yellow)
            .foregroundStyle(.black)
            .disabled(spotify.isWorking)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.yellow.opacity(0.1)))
    }

    // MARK: Apple Music

    private var musicCard: some View {
        Card(title: "Apple Music", symbol: "music.note", tint: Color(red: 0.98, green: 0.24, blue: 0.35)) {
            switch music.status {
            case .authorized:
                StatusRow(ok: true, text: "Доступ есть")
                Text("Когда играет «Музыка», виджет показывает её трек.").cardText()
            case .denied, .restricted:
                StatusRow(ok: false, text: "Доступ запрещён")
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("Открыть настройки", systemImage: "gear").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            default:
                StatusRow(ok: false, text: "Доступ не выдан")
                Button {
                    music.request()
                } label: {
                    Label("Разрешить доступ к «Музыке»", systemImage: "checkmark.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: How to

    private var howToCard: some View {
        Card(title: "Как добавить виджет", symbol: "square.grid.2x2", tint: palette.accent) {
            VStack(alignment: .leading, spacing: 8) {
                Step(1, "Зажми пустое место на экране «Домой», пока иконки не задрожат.")
                Step(2, "Нажми «Изменить» → «Добавить виджет» (на iOS 17 — «+» слева вверху).")
                Step(3, "Найди SkyTify и листай вбок, чтобы выбрать размер.")
                Step(4, "«Добавить виджет» → «Готово».")
                Step(5, "Для экрана блокировки: зажми его → «Настроить» → «Экран блокировки» → поле под часами.")
            }
        }
    }
}

extension ContentView {
    /// Helps figure out what the sideloading tool did to the App Group.
    var diagnosticsCard: some View {
        Card(title: "Диагностика", symbol: "stethoscope", tint: .white.opacity(0.7)) {
            DisclosureGroup("Подробности для отладки") {
                VStack(alignment: .leading, spacing: 6) {
                    DiagnosticRow(name: "Общая папка", value: SpotifySessionStore.usesSharedContainer ? "есть ✅" : "нет — режим ключа 🔑")
                    DiagnosticRow(name: "Bundle ID", value: Bundle.main.bundleIdentifier ?? "—")
                    DiagnosticRow(name: "Группы в подписи", value: list(SharedStore.signedGroups))
                    DiagnosticRow(name: "Группы в профиле", value: list(SharedStore.profileGroups))
                    DiagnosticRow(name: "Проверены", value: list(SharedStore.candidateGroups))
                    DiagnosticRow(name: "Версия", value: (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "—")
                }
                .padding(.top, 8)
                .textSelection(.enabled)
            }
            .font(.subheadline.weight(.semibold))
            .tint(.white)
        }
    }

    private func list(_ items: [String]) -> String {
        items.isEmpty ? "нет" : items.joined(separator: "\n")
    }
}

private struct DiagnosticRow: View {
    let name: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(.white.opacity(0.55))
            Text(value).font(.system(.caption, design: .monospaced)).foregroundStyle(.white.opacity(0.9))
        }
    }
}

// MARK: - Building blocks

struct Card<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(tint)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
        )
    }
}

struct StatusRow: View {
    let ok: Bool
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(ok ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
                .shadow(color: ok ? .green : .orange, radius: 4)
            Text(text).font(.subheadline.weight(.semibold))
        }
    }
}

private struct CopyRow: View {
    let label: String
    let value: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
            HStack {
                Text(value)
                    .font(.system(.callout, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                Button {
                    UIPasteboard.general.string = value
                    withAnimation { copied = true }
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        withAnimation { copied = false }
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.borderless)
                .tint(.white)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.3)))
        }
    }
}

struct Step: View {
    let number: Int
    let text: String

    init(_ number: Int, _ text: String) {
        self.number = number
        self.text = text
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.heavy))
                .frame(width: 20, height: 20)
                .background(Circle().fill(.white.opacity(0.15)))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension Text {
    func cardText() -> some View {
        font(.subheadline).foregroundStyle(.white.opacity(0.75))
    }
}
