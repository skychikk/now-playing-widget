import SwiftUI
import UIKit

/// Color theme of the app's own screens.
enum AppTheme: String, CaseIterable, Identifiable {
    case neon, ocean, sunset, aurora, mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .neon: return "Неон"
        case .ocean: return "Океан"
        case .sunset: return "Закат"
        case .aurora: return "Аврора"
        case .mono: return "Графит"
        }
    }

    var palette: Palette {
        switch self {
        case .neon: return .idle
        case .ocean: return Palette(top: UIColor(hex: 0x0C3B66), bottom: UIColor(hex: 0x030A14), accent: UIColor(hex: 0x38BDF8), accent2: UIColor(hex: 0x3B82F6))
        case .sunset: return Palette(top: UIColor(hex: 0x5A1E1E), bottom: UIColor(hex: 0x120606), accent: UIColor(hex: 0xFB923C), accent2: UIColor(hex: 0xF472B6))
        case .aurora: return Palette(top: UIColor(hex: 0x123A2E), bottom: UIColor(hex: 0x040D0B), accent: UIColor(hex: 0x34D399), accent2: UIColor(hex: 0xA78BFA))
        case .mono: return Palette(top: UIColor(hex: 0x2A2D34), bottom: UIColor(hex: 0x08090B), accent: UIColor(hex: 0xE2E8F0), accent2: UIColor(hex: 0x94A3B8))
        }
    }

    static var current: AppTheme {
        AppTheme(rawValue: UserDefaults.standard.string(forKey: "appTheme") ?? "") ?? .neon
    }
}

/// Home Screen icon of SkyTify.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case standard = "Default"
    case sunset = "Sunset"
    case ocean = "Ocean"
    case aurora = "Aurora"
    case mono = "Mono"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Классика"
        case .sunset: return "Закат"
        case .ocean: return "Океан"
        case .aurora: return "Аврора"
        case .mono: return "Графит"
        }
    }

    /// nil = the main icon
    var iconName: String? { self == .standard ? nil : "AppIcon-\(rawValue)" }
    var preview: String { "IconPreview-\(rawValue)" }
}

struct AppearanceCard: View {
    @AppStorage("appTheme") private var themeRaw = AppTheme.neon.rawValue
    @State private var currentIcon = UIApplication.shared.alternateIconName
    @State private var iconError: String?

    var body: some View {
        Card(title: "Оформление", symbol: "paintpalette.fill", tint: Color(hex: 0xF472B6)) {
            Text("Тема приложения").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(AppTheme.allCases) { theme in
                        Button {
                            withAnimation(.easeInOut(duration: 0.4)) { themeRaw = theme.rawValue }
                        } label: {
                            VStack(spacing: 6) {
                                Circle()
                                    .fill(LinearGradient(colors: [theme.palette.accent, theme.palette.accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 40, height: 40)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: themeRaw == theme.rawValue ? 2.5 : 0))
                                Text(theme.title).font(.caption2.weight(.semibold))
                            }
                            .frame(minWidth: 56, minHeight: 60)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)

            Text("Иконка на экране «Домой»").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(AppIconChoice.allCases) { icon in
                        Button {
                            Task {
                                do {
                                    try await UIApplication.shared.setAlternateIconName(icon.iconName)
                                    currentIcon = icon.iconName
                                    iconError = nil
                                } catch {
                                    iconError = "Не получилось сменить иконку: \(error.localizedDescription)"
                                }
                            }
                        } label: {
                            VStack(spacing: 6) {
                                Image(icon.preview)
                                    .resizable()
                                    .frame(width: 58, height: 58)
                                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .strokeBorder(.white, lineWidth: currentIcon == icon.iconName ? 2.5 : 0))
                                Text(icon.title).font(.caption2.weight(.semibold))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            if let iconError {
                Text(iconError).font(.caption).foregroundStyle(.orange)
            }
        }
    }
}
