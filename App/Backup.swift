import SwiftUI
import UniformTypeIdentifiers

/// Everything SkyTify knows about your listening, in one file you can keep
/// in Files or iCloud Drive and load back after reinstalling.
struct SkyTifyBackup: Codable {
    var version = 1
    var exportedAt = Date()
    var plays: [Play]
    var notes: [String: TrackNote]
    var profileName: String?
    var avatarJPEG: Data?
    var dailyGoal: Int?
    var theme: String?
}

@MainActor
enum BackupService {
    /// Writes a backup file and returns its URL (for the share sheet).
    static func makeFile() throws -> URL {
        let backup = SkyTifyBackup(
            plays: ListeningLog.shared.plays,
            notes: NotesStore.shared.notes,
            profileName: ProfileStore.shared.trimmedName.isEmpty ? nil : ProfileStore.shared.trimmedName,
            avatarJPEG: ProfileStore.shared.avatarJPEG,
            dailyGoal: UserDefaults.standard.object(forKey: "dailyGoalMinutes") as? Int,
            theme: UserDefaults.standard.string(forKey: "appTheme")
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(backup)
        let day = Date().formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SkyTify-копия-\(day).json")
        try data.write(to: url, options: .atomic)
        return url
    }

    struct Result {
        let added: Int
        let duplicates: Int
        let notes: Int
        let restoredProfile: Bool
    }

    static func restore(from url: URL) throws -> Result {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup = try decoder.decode(SkyTifyBackup.self, from: data)

        let merged = ListeningLog.shared.merge(backup.plays)
        let notes = NotesStore.shared.merge(backup.notes)
        let hadProfile = ProfileStore.shared.hasProfile
        ProfileStore.shared.restore(name: backup.profileName, avatarJPEG: backup.avatarJPEG)
        if UserDefaults.standard.object(forKey: "dailyGoalMinutes") == nil, let goal = backup.dailyGoal {
            UserDefaults.standard.set(goal, forKey: "dailyGoalMinutes")
        }
        if UserDefaults.standard.string(forKey: "appTheme") == nil, let theme = backup.theme {
            UserDefaults.standard.set(theme, forKey: "appTheme")
        }
        return Result(added: merged.added, duplicates: merged.duplicates, notes: notes,
                      restoredProfile: !hadProfile && ProfileStore.shared.hasProfile)
    }
}

/// Made only when you actually share it (years of history can be big).
struct BackupFile: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { _ in
            let url = try await MainActor.run { try BackupService.makeFile() }
            return SentTransferredFile(url)
        }
    }
}

struct BackupCard: View {
    @ObservedObject private var log = ListeningLog.shared
    @State private var showImporter = false
    @State private var message: AppMessage?

    var body: some View {
        Card(title: "Резервная копия", symbol: "externaldrive.fill.badge.checkmark", tint: Color(hex: 0x60A5FA)) {
            Text("Сохрани всю статистику, историю, заметки и профиль в файл — например, в «Файлы» или iCloud Drive. После переустановки загрузи его обратно, и ничего не пропадёт.")
                .cardText()
            Text("\(log.plays.count.formatted()) \(RussianPlural.word(log.plays.count, "прослушивание", "прослушивания", "прослушиваний")) в дневнике")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.55))
            HStack(spacing: 10) {
                ShareLink(item: BackupFile(), preview: SharePreview("Резервная копия SkyTify")) {
                    Label("Сохранить копию", systemImage: "square.and.arrow.up")
                        .fontWeight(.bold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: 0x60A5FA))
                .foregroundStyle(.black)
                Button {
                    showImporter = true
                } label: {
                    Label("Загрузить", systemImage: "square.and.arrow.down")
                        .fontWeight(.bold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            do {
                let restored = try BackupService.restore(from: url)
                var lines = ["Добавлено прослушиваний: \(restored.added.formatted())"]
                if restored.duplicates > 0 { lines.append("Уже были: \(restored.duplicates.formatted())") }
                if restored.notes > 0 { lines.append("Заметок: \(restored.notes)") }
                if restored.restoredProfile { lines.append("Профиль восстановлен") }
                message = AppMessage(title: "Копия загружена ✅", text: lines.joined(separator: "\n"))
            } catch {
                message = AppMessage(title: "Не получилось загрузить", text: "Выбери файл «SkyTify-копия-….json», сохранённый из SkyTify.")
            }
        }
        .alert(item: $message) { message in
            Alert(title: Text(message.title), message: Text(message.text), dismissButton: .default(Text("OK")))
        }
    }
}
