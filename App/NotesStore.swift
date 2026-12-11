import Foundation
import SwiftUI

/// A note on a track: quick tags plus your own text.
struct TrackNote: Codable, Equatable {
    var tags: [String] = []
    var text: String = ""

    var isEmpty: Bool { tags.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func matches(_ query: String) -> Bool {
        text.localizedCaseInsensitiveContains(query) || tags.contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

/// Notes on tracks, kept on the iPhone.
@MainActor
final class NotesStore: ObservableObject {
    static let shared = NotesStore()

    static let quickTags = ["🚗 В машину", "🏋️ Тренировка", "😴 Для сна", "🎉 Вечеринка", "💔 Грустное", "📚 Для учёбы", "☀️ Лето", "⭐️ Любимое"]

    @Published private(set) var notes: [String: TrackNote] = [:]

    private let fileURL: URL = {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("track-notes.json")
    }()

    private init() {
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([String: TrackNote].self, from: data) {
            notes = saved
        }
    }

    static func key(source: String, title: String, artist: String) -> String {
        // Notes follow the song, whichever app plays it
        PlayKey.make(source: "any", title: title, artist: artist)
    }

    func note(title: String, artist: String) -> TrackNote? {
        notes[Self.key(source: "any", title: title, artist: artist)]
    }

    /// Adds notes from a backup; notes you already have stay as they are.
    func merge(_ incoming: [String: TrackNote]) -> Int {
        var added = 0
        for (key, note) in incoming where notes[key] == nil && !note.isEmpty {
            notes[key] = note
            added += 1
        }
        if added > 0, let data = try? JSONEncoder().encode(notes) {
            try? data.write(to: fileURL, options: .atomic)
        }
        return added
    }

    func set(_ note: TrackNote, title: String, artist: String) {
        let key = Self.key(source: "any", title: title, artist: artist)
        if note.isEmpty {
            notes[key] = nil
        } else {
            notes[key] = note
        }
        if let data = try? JSONEncoder().encode(notes) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
