import AppIntents
import SwiftUI

// MARK: - Widget customization
//
// Chosen per widget in "Изменить виджет" (works without an App Group) and
// handed to the views through the environment.

enum WaveStyle: String, AppEnum, CaseIterable {
    case bars, mirrored, dots, hidden

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Волна"
    static let caseDisplayRepresentations: [WaveStyle: DisplayRepresentation] = [
        .bars: "Столбики",
        .mirrored: "Зеркальная",
        .dots: "Точки",
        .hidden: "Без волны",
    ]
}

enum AccentChoice: String, AppEnum, CaseIterable {
    case cover, white, pink, mint, sky, orange, violet, red

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Цвет"
    static let caseDisplayRepresentations: [AccentChoice: DisplayRepresentation] = [
        .cover: "Из обложки",
        .white: "Белый",
        .pink: "Розовый",
        .mint: "Мятный",
        .sky: "Голубой",
        .orange: "Оранжевый",
        .violet: "Фиолетовый",
        .red: "Красный",
    ]

    /// Two ends of the accent gradient.
    var colors: (UInt32, UInt32)? {
        switch self {
        case .cover: return nil
        case .white: return (0xF8FAFC, 0xCBD5E1)
        case .pink: return (0xF472B6, 0xA78BFA)
        case .mint: return (0x34D399, 0x38BDF8)
        case .sky: return (0x38BDF8, 0x6366F1)
        case .orange: return (0xFB923C, 0xFACC15)
        case .violet: return (0xA78BFA, 0xF472B6)
        case .red: return (0xF87171, 0xFB923C)
        }
    }
}

enum BackgroundChoice: String, AppEnum, CaseIterable {
    case cover, gradient, dark, black

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Фон"
    static let caseDisplayRepresentations: [BackgroundChoice: DisplayRepresentation] = [
        .cover: "Размытая обложка",
        .gradient: "Градиент",
        .dark: "Тёмный",
        .black: "Чёрный (OLED)",
    ]
}

enum CoverShape: String, AppEnum, CaseIterable {
    case rounded, circle

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Обложка"
    static let caseDisplayRepresentations: [CoverShape: DisplayRepresentation] = [
        .rounded: "Квадрат",
        .circle: "Круг",
    ]
}

enum FontChoice: String, AppEnum, CaseIterable {
    case auto, standard, rounded, serif, mono

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Шрифт"
    static let caseDisplayRepresentations: [FontChoice: DisplayRepresentation] = [
        .auto: "Как в стиле",
        .standard: "Обычный",
        .rounded: "Округлый",
        .serif: "С засечками",
        .mono: "Моноширинный",
    ]
}

struct WidgetCustomization {
    var wave: WaveStyle = .bars
    var accent: AccentChoice = .cover
    var background: BackgroundChoice = .cover
    var cover: CoverShape = .rounded
    var font: FontChoice = .auto
    var showControls = true
    var showTime = true
    var showBadge = true
    var showSource = true
    var badgeText: String? = nil

    /// Text of the "now playing" badge: your own, or the default one.
    func badgeLabel(isPlaying: Bool) -> String {
        if let custom = badgeText?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return String(custom.uppercased().prefix(22))
        }
        return isPlaying ? "СЕЙЧАС ИГРАЕТ" : "НА ПАУЗЕ"
    }

    func fontDesign(for design: WidgetDesign) -> Font.Design {
        switch font {
        case .auto: return design == .pulse ? .default : .rounded
        case .standard: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        }
    }

    /// The palette with the chosen accent instead of the cover's.
    func apply(to palette: Palette) -> Palette {
        guard let pair = accent.colors else { return palette }
        return Palette(colors: palette.top, bottom: palette.bottom, accent: Color(hex: pair.0), accent2: Color(hex: pair.1))
    }
}

private struct WidgetCustomizationKey: EnvironmentKey {
    static let defaultValue = WidgetCustomization()
}

extension EnvironmentValues {
    var widgetCustom: WidgetCustomization {
        get { self[WidgetCustomizationKey.self] }
        set { self[WidgetCustomizationKey.self] = newValue }
    }
}
