import SwiftUI
import UIKit
import WidgetKit

/// "Дизайн Pulse": a live, 60 fps preview of the Pulse widgets on a Home
/// Screen, with the same switches as the HTML mockup, plus the choice of
/// which design the real widget uses.
struct PulseStudioView: View {
    enum HomeLook: String, CaseIterable, Identifiable {
        case color = "Цветные"
        case tinted = "Тонированные"
        case clear = "Прозрачные"
        var id: String { rawValue }
    }

    enum Wallpaper: String, CaseIterable, Identifiable {
        case cover = "Обложка"
        case aurora = "Аврора"
        case ocean = "Океан"
        case sunset = "Закат"
        case graphite = "Графит"
        var id: String { rawValue }
    }

    @EnvironmentObject private var store: NowPlayingStore

    @AppStorage("pulse.look") private var lookRaw = HomeLook.color.rawValue
    @AppStorage("pulse.light") private var light = false
    @AppStorage("pulse.wallpaper") private var wallpaperRaw = Wallpaper.cover.rawValue
    @AppStorage("pulse.tintFromCover") private var tintFromCover = true
    @AppStorage("pulse.tintHex") private var tintHex = 0xA78BFA
    @State private var design: WidgetDesign = WidgetSettings.design
    @State private var custom = WidgetCustomization()

    // Preview playback (only animates the preview)
    @State private var useDemo = false
    @State private var demoIndex = 0
    @State private var playing = true
    @State private var phaseBase: Double = 0
    @State private var phaseStart = Date()
    @State private var demoElapsedBase: Double = 84
    @State private var levelFrom: Double = 1
    @State private var levelChange = Date.distantPast

    private var look: HomeLook { HomeLook(rawValue: lookRaw) ?? .color }
    private var wallpaper: Wallpaper { Wallpaper(rawValue: wallpaperRaw) ?? .cover }
    private var realTrack: TrackInfo? { store.result?.track }
    private var showsDemo: Bool { useDemo || realTrack == nil }

    private let tints: [UInt32] = [0xA78BFA, 0xF472B6, 0x34D399, 0x60A5FA, 0xFBBF24, 0xF87171]

    var body: some View {
        VStack(spacing: 16) {
            TimelineView(.animation) { context in
                homeScreen(at: context.date)
            }
            playerCard
            looksCard
            customizeCard
            applyCard
        }
    }

    // MARK: Time

    private func phase(at date: Date) -> Double {
        playing ? phaseBase + date.timeIntervalSince(phaseStart) : phaseBase
    }

    /// Bars rise or sink over ~400 ms when playback starts or pauses.
    private func level(at date: Date) -> Double {
        let target = playing ? 1.0 : 0.06
        let t = min(1, max(0, date.timeIntervalSince(levelChange) / 0.4))
        let eased = 1 - pow(1 - t, 3)
        return levelFrom + (target - levelFrom) * eased
    }

    private func togglePlaying() {
        let now = Date()
        levelFrom = level(at: now)
        levelChange = now
        if playing {
            phaseBase = phase(at: now)
            demoElapsedBase = demoElapsed(at: now)
        } else {
            phaseStart = now
        }
        withAnimation(.spring(duration: 0.45)) { playing.toggle() }
    }

    private func nextTrack() {
        withAnimation(.spring(duration: 0.4)) {
            if showsDemo {
                demoIndex = (demoIndex + 1) % DemoTrack.all.count
            }
            useDemo = true
            demoElapsedBase = 0
            phaseStart = Date()
        }
    }

    private func demoElapsed(at date: Date) -> Double {
        let duration = DemoTrack.all[demoIndex].duration
        let elapsed = playing ? demoElapsedBase + date.timeIntervalSince(phaseStart) : demoElapsedBase
        return elapsed.truncatingRemainder(dividingBy: duration)
    }

    private func currentTrack(at date: Date) -> TrackInfo {
        var track: TrackInfo
        if !showsDemo, let realTrack {
            track = realTrack
        } else {
            track = DemoTrack.all[demoIndex].track(elapsed: demoElapsed(at: date), playing: playing, now: date)
        }
        track.palette = custom.apply(to: track.palette)
        return track
    }

    // MARK: Home screen preview

    private func homeScreen(at date: Date) -> some View {
        let track = currentTrack(at: date)
        let phase = phase(at: date) * 1.6
        let level = level(at: date)
        let frame = Int(phase)
        let entry = NowPlayingEntry(date: date, track: track, frame: frame, design: .pulse)

        return VStack(spacing: 18) {
            HStack {
                Text("9:41").font(.system(size: 15, weight: .semibold))
                Spacer()
                Image(systemName: "cellularbars")
                Image(systemName: "wifi")
                Image(systemName: "battery.100")
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(light ? Color(hex: 0x0F172A) : .white)
            .padding(.horizontal, 10)

            styledWidget(track: track, size: CGSize(width: 338, height: 158)) {
                PulseMediumView(entry: entry, track: track, phase: phase, level: level)
            }

            HStack(alignment: .top, spacing: 18) {
                styledWidget(track: track, size: CGSize(width: 158, height: 158), small: true) {
                    PulseSmallView(entry: entry, track: track, phase: phase)
                }
                appIcons
            }
            .frame(width: 338, alignment: .leading)

            styledWidget(track: track, size: CGSize(width: 338, height: 354)) {
                PulseLargeView(entry: entry, track: track, phase: phase, level: level)
            }
        }
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .background {
            wallpaperView(track: track)
                .animation(.easeInOut(duration: 0.6), value: track.title)
        }
        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 36, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .environment(\.colorScheme, light && custom.background == .cover ? .light : .dark)
        .environment(\.widgetCustom, custom)
        .fontDesign(custom.fontDesign(for: .pulse))
        .allowsHitTesting(false)
    }

    private var tintColor: Color {
        if tintFromCover {
            return (showsDemo ? DemoTrack.all[demoIndex].palette : (realTrack?.palette ?? .idle)).accent
        }
        return Color(hex: UInt32(tintHex))
    }

    /// One widget on the preview Home Screen, in the chosen icon style.
    @ViewBuilder
    private func styledWidget<Content: View>(track: TrackInfo, size: CGSize, small: Bool = false,
                                             @ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let widget = ZStack {
            if look == .clear {
                Rectangle().fill(.ultraThinMaterial)
                LinearGradient(colors: [.white.opacity(light ? 0.4 : 0.16), .white.opacity(light ? 0.18 : 0.03)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            } else if !small {
                studioBackground(track)
            }
            content()
                .saturation(look == .clear ? 0 : 1)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(look == .clear ? 0.4 : 0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 10)

        if look == .tinted {
            widget
                .saturation(0)
                .colorMultiply(light ? tintColor.opacity(0.9) : tintColor)
                .brightness(light ? 0 : 0.05)
        } else {
            widget
        }
    }

    private var appIcons: some View {
        let apps: [(String, String, [Color])] = [
            ("Музыка", "music.note", [Color(hex: 0xFB7185), Color(hex: 0xE11D48)]),
            ("Фото", "camera.macro", [Color(hex: 0xFDE68A), Color(hex: 0xF59E0B)]),
            ("Сообщения", "message.fill", [Color(hex: 0x4ADE80), Color(hex: 0x16A34A)]),
            ("Настройки", "gearshape.fill", [Color(hex: 0x94A3B8), Color(hex: 0x475569)]),
        ]
        return LazyVGrid(columns: [GridItem(.fixed(64), spacing: 18), GridItem(.fixed(64))], spacing: 10) {
            ForEach(apps, id: \.0) { app in
                VStack(spacing: 5) {
                    ZStack {
                        switch look {
                        case .color:
                            LinearGradient(colors: app.2, startPoint: .top, endPoint: .bottom)
                        case .tinted:
                            Color(hex: light ? 0xFFFFFF : 0x101020)
                        case .clear:
                            Rectangle().fill(.ultraThinMaterial)
                            LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        }
                        Image(systemName: app.1)
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(look == .tinted ? tintColor : (look == .clear && light ? Color(hex: 0x0F172A) : .white))
                    }
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(.white.opacity(look == .clear ? 0.45 : 0), lineWidth: 1))
                    Text(app.0)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(light ? Color(hex: 0x0F172A) : .white)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
    }

    @ViewBuilder
    private func wallpaperView(track: TrackInfo) -> some View {
        switch wallpaper {
        case .cover:
            ZStack {
                LinearGradient(colors: [track.palette.accent, track.palette.accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
                if let artwork = track.artwork {
                    Image(uiImage: artwork).resizable().scaledToFill().blur(radius: 40).scaleEffect(1.3)
                }
                (light ? Color.white.opacity(0.32) : Color.black.opacity(0.3))
            }
        default:
            presetWallpaper(wallpaperColors(wallpaper))
        }
    }

    private func presetWallpaper(_ colors: [Color]) -> some View {
        ZStack {
            colors[3]
            RadialGradient(colors: [colors[0], .clear], center: UnitPoint(x: 0.15, y: 0.15), startRadius: 0, endRadius: 320)
            RadialGradient(colors: [colors[1], .clear], center: UnitPoint(x: 0.9, y: 0.35), startRadius: 0, endRadius: 300)
            RadialGradient(colors: [colors[2], .clear], center: UnitPoint(x: 0.45, y: 0.95), startRadius: 0, endRadius: 360)
        }
    }

    private func wallpaperColors(_ wallpaper: Wallpaper) -> [Color] {
        let dark: [Wallpaper: [UInt32]] = [
            .aurora: [0x7C3AED, 0xDB2777, 0x0EA5E9, 0x0B0B1F],
            .ocean: [0x0891B2, 0x1D4ED8, 0x14B8A6, 0x06121F],
            .sunset: [0xEA580C, 0xDB2777, 0xCA8A04, 0x1A0B0B],
            .graphite: [0x334155, 0x475569, 0x1E293B, 0x0A0C12],
        ]
        let lightSet: [Wallpaper: [UInt32]] = [
            .aurora: [0xC4B5FD, 0xF9A8D4, 0x7DD3FC, 0xEEF0FB],
            .ocean: [0xA5F3FC, 0xBFDBFE, 0x99F6E4, 0xEEF6FB],
            .sunset: [0xFED7AA, 0xFBCFE8, 0xFEF08A, 0xFBF3EE],
            .graphite: [0xE2E8F0, 0xCBD5E1, 0xF1F5F9, 0xF4F5F8],
        ]
        return ((light ? lightSet : dark)[wallpaper] ?? [0, 0, 0, 0]).map { Color(hex: $0) }
    }

    // MARK: Controls

    private var playerCard: some View {
        Card(title: "Превью", symbol: "play.circle.fill", tint: .white) {
            HStack(spacing: 10) {
                Button {
                    togglePlaying()
                } label: {
                    Label(playing ? "Играет" : "Пауза", systemImage: playing ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                Button {
                    nextTrack()
                } label: {
                    Label("Сменить трек", systemImage: "forward.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
            }
            .tint(.white)
            if realTrack != nil {
                Picker("Трек", selection: $useDemo.animation()) {
                    Text("Мой трек").tag(false)
                    Text("Демо").tag(true)
                }
                .pickerStyle(.segmented)
            }
            Text("Здесь волна живёт с частотой 60 кадров в секунду. На экране «Домой» iOS обновляет виджеты редко, поэтому там она меняется кадрами раз в пару секунд.")
                .cardText()
        }
    }

    private var looksCard: some View {
        Card(title: "Экран «Домой»", symbol: "square.grid.2x2.fill", tint: .white) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Иконки").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                Picker("Иконки", selection: $lookRaw.animation(.easeInOut(duration: 0.4))) {
                    ForEach(HomeLook.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Оттенок для тонированных").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        SwatchButton(fill: AnyShapeStyle(LinearGradient(colors: coverColors, startPoint: .topLeading, endPoint: .bottomTrailing)),
                                     selected: tintFromCover, symbol: "music.note") {
                            tintFromCover = true
                        }
                        ForEach(tints, id: \.self) { hex in
                            SwatchButton(fill: AnyShapeStyle(Color(hex: hex)), selected: !tintFromCover && UInt32(tintHex) == hex) {
                                tintFromCover = false
                                tintHex = Int(hex)
                            }
                        }
                    }
                    .padding(4)
                }
                .scrollIndicators(.hidden)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Тема").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                Picker("Тема", selection: $light.animation(.easeInOut(duration: 0.4))) {
                    Text("Тёмная").tag(false)
                    Text("Светлая").tag(true)
                }
                .pickerStyle(.segmented)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Обои").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(Wallpaper.allCases) { option in
                            VStack(spacing: 4) {
                                SwatchButton(fill: wallpaperSwatch(option), selected: wallpaper == option,
                                             symbol: option == .cover ? "music.note" : nil) {
                                    withAnimation(.easeInOut(duration: 0.5)) { wallpaperRaw = option.rawValue }
                                }
                                Text(option.rawValue).font(.caption2).foregroundStyle(.white.opacity(0.6))
                            }
                        }
                    }
                    .padding(4)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var coverColors: [Color] {
        let palette = showsDemo ? DemoTrack.all[demoIndex].palette : (realTrack?.palette ?? .idle)
        return [palette.accent, palette.accent2]
    }

    private func wallpaperSwatch(_ option: Wallpaper) -> AnyShapeStyle {
        if option == .cover {
            return AnyShapeStyle(LinearGradient(colors: coverColors, startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        let c = wallpaperColors(option)
        return AnyShapeStyle(LinearGradient(colors: [c[0], c[1], c[2]], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    @ViewBuilder
    private func studioBackground(_ track: TrackInfo) -> some View {
        switch custom.background {
        case .cover:
            PulseBackground(artwork: track.artwork, palette: track.palette)
        case .gradient:
            ZStack {
                LinearGradient(colors: [track.palette.accent, track.palette.accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
                Color.black.opacity(0.4)
            }
        case .dark:
            ZStack {
                Color(hex: 0x14142A)
                RadialGradient(colors: [track.palette.accent.opacity(0.3), .clear], center: .topLeading, startRadius: 0, endRadius: 260)
            }
        case .black:
            ZStack {
                Color.black
                RadialGradient(colors: [track.palette.accent.opacity(0.18), .clear], center: .topLeading, startRadius: 0, endRadius: 240)
            }
        }
    }

    /// The same options as the widget's "Изменить виджет", to try them here.
    private var customizeCard: some View {
        Card(title: "Настройка виджета", symbol: "slider.horizontal.3", tint: Color(hex: 0x38BDF8)) {
            Text("Попробуй здесь, а потом выставь то же самое у виджета: зажми его → «Изменить виджет».")
                .cardText()
            OptionPicker(title: "Волна", selection: $custom.wave, options: WaveStyle.allCases) {
                WaveStyle.caseDisplayRepresentations[$0]?.title
            }
            OptionPicker(title: "Цвет", selection: $custom.accent, options: AccentChoice.allCases) {
                AccentChoice.caseDisplayRepresentations[$0]?.title
            }
            OptionPicker(title: "Фон", selection: $custom.background, options: BackgroundChoice.allCases) {
                BackgroundChoice.caseDisplayRepresentations[$0]?.title
            }
            OptionPicker(title: "Обложка", selection: $custom.cover, options: CoverShape.allCases) {
                CoverShape.caseDisplayRepresentations[$0]?.title
            }
            OptionPicker(title: "Шрифт", selection: $custom.font, options: FontChoice.allCases) {
                FontChoice.caseDisplayRepresentations[$0]?.title
            }
            Toggle("Кнопки управления", isOn: $custom.showControls.animation())
            Toggle("Время трека", isOn: $custom.showTime.animation())
            Toggle("Бейдж «Сейчас играет»", isOn: $custom.showBadge.animation())
            Toggle("Метка Spotify", isOn: $custom.showSource.animation())
            TextField("Свой текст бейджа", text: Binding(
                get: { custom.badgeText ?? "" },
                set: { custom.badgeText = $0.isEmpty ? nil : $0 }
            ))
            .textInputAutocapitalization(.characters)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.3)))
        }
        .tint(Color(hex: 0x38BDF8))
    }

    private var applyCard: some View {
        Card(title: "Стиль настоящего виджета", symbol: "rectangle.3.group.fill", tint: Color(hex: 0xF472B6)) {
            Picker("Стиль", selection: $design) {
                ForEach(WidgetDesign.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: design) { _, newValue in
                WidgetSettings.design = newValue
                WidgetCenter.shared.reloadAllTimelines()
            }
            if SpotifySessionStore.usesSharedContainer {
                Text("Виджеты со стилем «Как в приложении» сразу переключатся. Любому виджету можно задать стиль отдельно: зажми его → «Изменить виджет» → «Стиль».")
                    .cardText()
            } else {
                Text("У твоей установки нет общей папки приложения и виджета, поэтому стиль выбирается в самом виджете: зажми виджет → «Изменить виджет» → «Стиль» → «Pulse».")
                    .cardText()
            }
        }
    }
}

private struct SwatchButton: View {
    let fill: AnyShapeStyle
    let selected: Bool
    var symbol: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(fill)
                .frame(width: 32, height: 32)
                .overlay {
                    if let symbol {
                        Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? Color.white : .clear, lineWidth: 2))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Demo tracks (same as the HTML mockup)

struct DemoTrack {
    enum Art { case drive, ocean, sun }

    let title: String
    let artist: String
    let from: UInt32
    let to: UInt32
    let accent: UInt32
    let duration: Double
    let art: Art

    static let all: [DemoTrack] = [
        DemoTrack(title: "Midnight Drive", artist: "Neon Coast", from: 0x6D28D9, to: 0xEC4899, accent: 0xF472B6, duration: 227, art: .drive),
        DemoTrack(title: "Ocean Eyes", artist: "Blue Hour", from: 0x06B6D4, to: 0x3B82F6, accent: 0x38BDF8, duration: 201, art: .ocean),
        DemoTrack(title: "Golden Hour", artist: "Sunset Club", from: 0xF97316, to: 0xFACC15, accent: 0xFB923C, duration: 214, art: .sun),
    ]

    private static var imageCache: [String: UIImage] = [:]

    var palette: Palette {
        Palette(top: UIColor(hex: from).tuned(saturation: 1, brightness: 0.42),
                bottom: UIColor(hex: 0x0B0B1A), accent: UIColor(hex: accent), accent2: UIColor(hex: to))
    }

    var image: UIImage {
        if let cached = Self.imageCache[title] { return cached }
        let made = DemoArt.render(self)
        Self.imageCache[title] = made
        return made
    }

    func track(elapsed: Double, playing: Bool, now: Date, source: TrackSource = .appleMusic) -> TrackInfo {
        TrackInfo(
            source: source,
            title: title,
            artist: artist,
            album: "",
            genre: nil,
            year: nil,
            playCount: 0,
            popularity: nil,
            deviceName: nil,
            deviceType: nil,
            duration: duration,
            startDate: now.addingTimeInterval(-elapsed),
            elapsedAtSnapshot: elapsed,
            isPlaying: playing,
            shuffleOn: false,
            repeatState: .off,
            artwork: image,
            palette: palette,
            seed: StableHash.of("\(title)|\(artist)")
        )
    }
}

/// Draws the demo covers (no image files needed).
enum DemoArt {
    static func render(_ demo: DemoTrack) -> UIImage {
        let size = CGSize(width: 300, height: 300)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let colors = [UIColor(hex: demo.from).cgColor, UIColor(hex: demo.to).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 300, y: 300), options: [])
            }
            switch demo.art {
            case .drive:
                UIColor(hex: 0xFDE68A).setFill()
                UIBezierPath(ovalIn: CGRect(x: 75, y: 70, width: 150, height: 150)).fill()
                UIColor(hex: demo.from).setFill()
                for (y, h) in [(153.0, 5.0), (168.0, 6.0), (184.0, 8.0)] {
                    UIBezierPath(rect: CGRect(x: 60, y: y, width: 180, height: h)).fill()
                }
                let mountains = UIBezierPath()
                mountains.move(to: CGPoint(x: 0, y: 207))
                for (x, y) in [(51.0, 162.0), (87.0, 186.0), (126.0, 144.0), (168.0, 189.0), (207.0, 156.0), (249.0, 183.0), (300.0, 150.0)] {
                    mountains.addLine(to: CGPoint(x: x, y: y))
                }
                mountains.addLine(to: CGPoint(x: 300, y: 210))
                mountains.addLine(to: CGPoint(x: 0, y: 210))
                UIColor(hex: 0x2E1065).withAlphaComponent(0.92).setFill()
                mountains.fill()
                UIColor(hex: 0x14062E).setFill()
                UIBezierPath(rect: CGRect(x: 0, y: 207, width: 300, height: 93)).fill()
                UIColor(hex: 0xF9A8D4).withAlphaComponent(0.55).setStroke()
                for i in -5...5 {
                    let line = UIBezierPath()
                    line.move(to: CGPoint(x: 150, y: 207))
                    line.addLine(to: CGPoint(x: 150 + Double(i) * 51, y: 300))
                    line.lineWidth = 1.5
                    line.stroke()
                }
                for y in [219.0, 234.0, 255.0, 282.0] {
                    let line = UIBezierPath()
                    line.move(to: CGPoint(x: 0, y: y))
                    line.addLine(to: CGPoint(x: 300, y: y))
                    line.lineWidth = 1.5
                    line.stroke()
                }
            case .ocean:
                UIColor.white.withAlphaComponent(0.18).setFill()
                UIBezierPath(ovalIn: CGRect(x: 160, y: 30, width: 120, height: 120)).fill()
                UIColor(hex: 0xF0F9FF).setFill()
                UIBezierPath(ovalIn: CGRect(x: 194, y: 58, width: 52, height: 52)).fill()
                let waves: [(Double, UIColor)] = [
                    (168, UIColor.white.withAlphaComponent(0.16)),
                    (198, UIColor.white.withAlphaComponent(0.22)),
                    (231, UIColor(hex: 0x0C4A6E).withAlphaComponent(0.5)),
                    (264, UIColor(hex: 0x082F49).withAlphaComponent(0.65)),
                ]
                for (y, color) in waves {
                    let wave = UIBezierPath()
                    wave.move(to: CGPoint(x: 0, y: y))
                    wave.addCurve(to: CGPoint(x: 150, y: y - 3), controlPoint1: CGPoint(x: 45, y: y - 24), controlPoint2: CGPoint(x: 90, y: y + 18))
                    wave.addCurve(to: CGPoint(x: 300, y: y), controlPoint1: CGPoint(x: 210, y: y - 24), controlPoint2: CGPoint(x: 255, y: y + 12))
                    wave.addLine(to: CGPoint(x: 300, y: 300))
                    wave.addLine(to: CGPoint(x: 0, y: 300))
                    color.setFill()
                    wave.fill()
                }
            case .sun:
                UIColor(hex: 0xFDE047).withAlphaComponent(0.45).setFill()
                UIBezierPath(ovalIn: CGRect(x: 60, y: 87, width: 180, height: 180)).fill()
                UIColor(hex: 0xFFF7D6).setFill()
                UIBezierPath(ovalIn: CGRect(x: 105, y: 132, width: 90, height: 90)).fill()
                UIColor(hex: 0x9A3412).withAlphaComponent(0.55).setFill()
                UIBezierPath(rect: CGRect(x: 0, y: 210, width: 300, height: 90)).fill()
                UIColor(hex: 0xFFF7ED).withAlphaComponent(0.5).setFill()
                UIBezierPath(roundedRect: CGRect(x: 84, y: 225, width: 132, height: 5), cornerRadius: 2.5).fill()
                UIBezierPath(roundedRect: CGRect(x: 108, y: 240, width: 84, height: 5), cornerRadius: 2.5).fill()
                UIBezierPath(roundedRect: CGRect(x: 129, y: 255, width: 42, height: 5), cornerRadius: 2.5).fill()
            }
        }
    }
}

/// A labelled menu picker for one widget option.
private struct OptionPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> LocalizedStringResource?

    var body: some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            Picker(title, selection: $selection.animation(.easeInOut(duration: 0.3))) {
                ForEach(options, id: \.self) { option in
                    Text(label(option) ?? "—").tag(option)
                }
            }
            .pickerStyle(.menu)
        }
    }
}
