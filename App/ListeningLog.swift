import Foundation
import SwiftUI

/// One listened track.
struct Play: Codable, Identifiable, Hashable {
    var id = UUID()
    let source: String // TrackSource.rawValue
    let title: String
    let artist: String
    let album: String
    let duration: Double
    var startedAt: Date
    /// Seconds actually listened.
    var listened: Double
    var artworkURL: String?
    var uri: String?

    var key: String { PlayKey.make(source: source, title: title, artist: artist) }
    var mainArtist: String {
        artist.components(separatedBy: ", ").first ?? artist
    }
    var isSpotify: Bool { source == TrackSource.spotify.rawValue }
}

/// What is playing right now, as seen by the app.
struct PlaybackObservation {
    let source: TrackSource
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let isPlaying: Bool
    var artworkURL: String?
    var uri: String?

    init(source: TrackSource, title: String, artist: String, album: String, duration: Double,
         isPlaying: Bool, artworkURL: String? = nil, uri: String? = nil) {
        self.source = source
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.isPlaying = isPlaying
        self.artworkURL = artworkURL
        self.uri = uri
    }

    init(_ track: TrackInfo) {
        self.init(source: track.source, title: track.title, artist: track.artist, album: track.album,
                  duration: track.duration, isPlaying: track.isPlaying,
                  artworkURL: track.artworkURL, uri: track.uri)
    }

    var key: String { PlayKey.make(source: source.rawValue, title: title, artist: artist) }
}

/// One identity for a track however it was read (spaces, letter case,
/// featured artists), so the diary never splits a play in two.
enum PlayKey {
    static func make(source: String, title: String, artist: String) -> String {
        let mainArtist = artist.components(separatedBy: ", ").first ?? artist
        return [source, title, mainArtist]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .joined(separator: "|")
    }
}

/// SkyTify's own listening diary. It is filled while the app is open, in the
/// background with "Instant update" on, and from Spotify's recently played list.
/// Everything stays on the phone.
@MainActor
final class ListeningLog: ObservableObject {
    static let shared = ListeningLog()

    @Published private(set) var plays: [Play] = []
    /// The track playing right now, once it counts as listened.
    @Published private(set) var livePlay: Play?

    /// Saved plays plus the one in progress: what every tab shows.
    var allPlays: [Play] {
        guard let livePlay, !plays.contains(where: { isSamePlay($0, livePlay) }) else { return plays }
        return [livePlay] + plays
    }

    /// A track counts once it was listened to for this long (Spotify uses 30 s).
    private let minimumListen: Double = 30
    private var current: Play? {
        didSet {
            if let current, current.listened >= min(minimumListen, current.duration * 0.5) {
                livePlay = current
            } else if livePlay != nil {
                livePlay = nil
            }
        }
    }
    private var currentIsPlaying = false
    private var lastTick: Date?

    private let fileURL: URL = {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("listening-log.json")
    }()

    private init() {
        if ScreenshotMode.isDemo {
            plays = ScreenshotMode.demoPlays()
            return
        }
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Play].self, from: data) {
            plays = saved
        }
    }

    // MARK: Recording

    func observe(_ observation: PlaybackObservation?) {
        let now = Date()

        // Count time since the last look, if the current track was playing.
        // Capped so a long gap (app suspended) doesn't add phantom listening.
        if var play = current, currentIsPlaying, let lastTick {
            play.listened += min(max(0, now.timeIntervalSince(lastTick)), 20)
            current = play
        }
        lastTick = now

        guard let observation else {
            currentIsPlaying = false
            // Long silence: close the track.
            if let play = current, now.timeIntervalSince(play.startedAt) > play.duration + 30 * 60 {
                finish()
            }
            return
        }

        if current?.key != observation.key {
            finish()
            current = Play(
                source: observation.source.rawValue,
                title: observation.title,
                artist: observation.artist,
                album: observation.album,
                duration: observation.duration,
                startedAt: now,
                listened: 0,
                artworkURL: observation.artworkURL,
                uri: observation.uri
            )
        }
        currentIsPlaying = observation.isPlaying
    }

    /// Picks what to log when both sources report something.
    static func pick(spotify: PlaybackObservation?, apple: PlaybackObservation?) -> PlaybackObservation? {
        if let spotify, spotify.isPlaying { return spotify }
        if let apple, apple.isPlaying { return apple }
        return nil
    }

    private func finish() {
        guard let play = current else { return }
        current = nil
        guard play.listened >= min(minimumListen, play.duration * 0.5) else { return }
        // Spotify's history may already have it: keep the longer listening time.
        if let index = plays.firstIndex(where: { isSamePlay($0, play) }) {
            plays[index].listened = max(plays[index].listened, play.listened)
            save()
            return
        }
        plays.append(play)
        plays.sort { $0.startedAt > $1.startedAt }
        save()
    }

    /// Merges Spotify's "recently played" (last 50 tracks).
    func importSpotify(_ recent: [SpotifyAPI.RecentPlay]) {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()

        var added = false
        for item in recent {
            guard let endedAt = iso.date(from: item.played_at) ?? isoPlain.date(from: item.played_at) else { continue }
            let track = item.track
            let duration = Double(track.duration_ms) / 1000
            let images = (track.album?.images ?? []).sorted { ($0.width ?? 0) < ($1.width ?? 0) }
            let play = Play(
                source: TrackSource.spotify.rawValue,
                title: track.name,
                artist: track.artists?.map(\.name).joined(separator: ", ") ?? "Spotify",
                album: track.album?.name ?? "",
                duration: duration,
                startedAt: endedAt.addingTimeInterval(-duration),
                listened: duration,
                artworkURL: (images.first { ($0.width ?? 0) >= 250 } ?? images.last)?.url,
                uri: track.uri
            )
            if let index = plays.firstIndex(where: { isSamePlay($0, play) }) {
                if play.listened > plays[index].listened {
                    plays[index].listened = play.listened
                    added = true
                }
            } else {
                plays.append(play)
                added = true
            }
        }
        if added {
            plays.sort { $0.startedAt > $1.startedAt }
            save()
        }
    }

    private func isSamePlay(_ a: Play, _ b: Play) -> Bool {
        a.key == b.key && abs(a.startedAt.timeIntervalSince(b.startedAt)) < max(a.duration, 120)
    }

    func delete(_ play: Play) {
        if play.id == livePlay?.id {
            current = nil
            return
        }
        plays.removeAll { $0.id == play.id }
        save()
    }

    func clear() {
        plays.removeAll()
        current = nil
        livePlay = nil
        save()
    }

    /// Saves off the main thread, in order (years of history can be many MB).
    private static let saveQueue = DispatchQueue(label: "skytify.listening-log.save", qos: .utility)

    private func save() {
        guard !ScreenshotMode.isDemo else { return }
        let snapshot = plays
        let url = fileURL
        Self.saveQueue.async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    // MARK: Spotify data export

    struct ImportSummary {
        let files: Int
        let added: Int
        let duplicates: Int
        let skipped: Int
        let unreadable: [String]
        let earliest: Date?
    }

    /// Imports the files from Spotify's "Download your data": the lifetime
    /// "Extended streaming history" (Streaming_History_Audio_*.json) or the
    /// one-year "Account data" (StreamingHistory_music_*.json).
    func importSpotifyExport(_ urls: [URL]) async -> ImportSummary {
        let parsed = await Task.detached(priority: .userInitiated) {
            SpotifyExportParser.parse(urls)
        }.value

        // Match by track + the minute it ended (±1), fast even for years of plays.
        var seen = Set<String>()
        for play in plays { seen.insert(Self.endKey(play, offset: 0)) }
        var added = 0
        var duplicates = 0
        for play in parsed.plays {
            if (-1...1).contains(where: { seen.contains(Self.endKey(play, offset: $0)) }) {
                duplicates += 1
                continue
            }
            seen.insert(Self.endKey(play, offset: 0))
            plays.append(play)
            added += 1
        }
        if added > 0 {
            plays.sort { $0.startedAt > $1.startedAt }
            save()
        }
        return ImportSummary(files: parsed.files, added: added, duplicates: duplicates, skipped: parsed.skipped,
                             unreadable: parsed.unreadable, earliest: parsed.plays.map(\.startedAt).min())
    }

    /// Adds plays from a backup, skipping the ones already here.
    func merge(_ incoming: [Play]) -> (added: Int, duplicates: Int) {
        var seen = Set<String>()
        for play in plays { seen.insert(Self.endKey(play, offset: 0)) }
        var added = 0
        var duplicates = 0
        for play in incoming {
            if (-1...1).contains(where: { seen.contains(Self.endKey(play, offset: $0)) }) {
                duplicates += 1
                continue
            }
            seen.insert(Self.endKey(play, offset: 0))
            plays.append(play)
            added += 1
        }
        if added > 0 {
            plays.sort { $0.startedAt > $1.startedAt }
            save()
        }
        return (added, duplicates)
    }

    private static func endKey(_ play: Play, offset: Int) -> String {
        let minute = Int((play.startedAt.timeIntervalSince1970 + play.listened) / 60) + offset
        return "\(play.key)|\(minute)"
    }
}

/// Reads Spotify's personal data export.
enum SpotifyExportParser {
    struct Result {
        var plays: [Play] = []
        var files = 0
        var skipped = 0
        var unreadable: [String] = []
    }

    static func parse(_ urls: [URL]) -> Result {
        var result = Result()
        let iso = ISO8601DateFormatter()
        let legacy = DateFormatter()
        legacy.locale = Locale(identifier: "en_US_POSIX")
        legacy.timeZone = TimeZone(identifier: "UTC")
        legacy.dateFormat = "yyyy-MM-dd HH:mm"

        for url in urls {
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }

            guard let data = try? Data(contentsOf: url),
                  let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                result.unreadable.append(url.lastPathComponent)
                continue
            }
            result.files += 1

            for entry in entries {
                let title: String?
                let artist: String?
                let album: String?
                let ended: Date?
                let milliseconds: Double
                var uri: String?

                if let ts = entry["ts"] as? String {
                    // Extended streaming history (podcasts have no track name and are skipped)
                    title = entry["master_metadata_track_name"] as? String
                    artist = entry["master_metadata_album_artist_name"] as? String
                    album = entry["master_metadata_album_album_name"] as? String
                    ended = iso.date(from: ts)
                    milliseconds = (entry["ms_played"] as? NSNumber)?.doubleValue ?? 0
                    uri = entry["spotify_track_uri"] as? String
                } else if let endTime = entry["endTime"] as? String {
                    // Account data (last year)
                    title = entry["trackName"] as? String
                    artist = entry["artistName"] as? String
                    album = nil
                    ended = legacy.date(from: endTime)
                    milliseconds = (entry["msPlayed"] as? NSNumber)?.doubleValue ?? 0
                } else {
                    result.skipped += 1
                    continue
                }

                // Spotify itself counts a stream after 30 seconds.
                guard let title, let artist, let ended, !title.isEmpty, milliseconds >= 30_000 else {
                    result.skipped += 1
                    continue
                }
                let listened = milliseconds / 1000
                result.plays.append(Play(
                    source: TrackSource.spotify.rawValue,
                    title: title,
                    artist: artist,
                    album: album ?? "",
                    duration: listened,
                    startedAt: ended.addingTimeInterval(-listened),
                    listened: listened,
                    artworkURL: nil,
                    uri: uri
                ))
            }
        }
        return result
    }
}

// MARK: - Periods

enum StatsPeriod: String, CaseIterable, Identifiable {
    case today = "Сегодня"
    case week = "Неделя"
    case month = "Месяц"
    case year = "Год"
    case all = "Всё время"
    case custom = "Свой"

    var id: String { rawValue }

    func interval(customStart: Date, customEnd: Date, now: Date = Date()) -> DateInterval {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let start: Date
        switch self {
        case .today: start = today
        case .week: start = calendar.date(byAdding: .day, value: -6, to: today)!
        case .month: start = calendar.date(byAdding: .day, value: -29, to: today)!
        case .year: start = calendar.date(byAdding: .day, value: -364, to: today)!
        case .all: start = .distantPast
        case .custom:
            let from = calendar.startOfDay(for: min(customStart, customEnd))
            let to = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: max(customStart, customEnd)))!
            return DateInterval(start: from, end: to)
        }
        return DateInterval(start: start, end: now.addingTimeInterval(1))
    }
}

/// Numbers for one period.
struct ListeningStats {
    struct Ranked: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let value: Double // minutes or plays
        let artworkURL: String?
        let uri: String?
    }

    struct DayMinutes: Identifiable {
        var id: Date { day }
        let day: Date
        let minutes: Double
    }

    struct HourMinutes: Identifiable {
        var id: Int { hour }
        let hour: Int
        let minutes: Double
    }

    let plays: [Play]
    let minutes: Double
    let trackCount: Int
    let artistCount: Int
    let streak: Int
    let topArtists: [Ranked]
    let topTracks: [Ranked]
    let days: [DayMinutes]
    /// .day, .weekOfYear or .month: what one bar in `days` stands for.
    let bucketUnit: Calendar.Component
    let hours: [HourMinutes]
    let spotifyMinutes: Double
    let appleMinutes: Double

    var peakHour: Int? {
        guard let best = hours.max(by: { $0.minutes < $1.minutes }), best.minutes > 0 else { return nil }
        return best.hour
    }

    var persona: (title: String, emoji: String)? {
        guard let hour = peakHour else { return nil }
        switch hour {
        case 5..<11: return ("Ранняя пташка", "🌅")
        case 11..<17: return ("Дневной слушатель", "☀️")
        case 17..<23: return ("Вечерний вайб", "🌆")
        default: return ("Ночная сова", "🦉")
        }
    }

    init(plays allPlays: [Play], interval: DateInterval, now: Date = Date()) {
        let calendar = Calendar.current
        let plays = allPlays.filter { interval.contains($0.startedAt) }
        self.plays = plays
        minutes = plays.reduce(0) { $0 + $1.listened } / 60
        trackCount = plays.count
        artistCount = Set(plays.map(\.mainArtist)).count
        spotifyMinutes = plays.filter(\.isSpotify).reduce(0) { $0 + $1.listened } / 60
        appleMinutes = minutes - spotifyMinutes

        // Top artists by minutes
        var byArtist: [String: (minutes: Double, art: String?)] = [:]
        for play in plays {
            let entry = byArtist[play.mainArtist] ?? (0, nil)
            byArtist[play.mainArtist] = (entry.minutes + play.listened / 60, entry.art ?? play.artworkURL)
        }
        topArtists = byArtist
            .sorted { $0.value.minutes > $1.value.minutes }
            .prefix(5)
            .map { Ranked(id: $0.key, title: $0.key, subtitle: "\(Int($0.value.minutes.rounded())) мин",
                          value: $0.value.minutes, artworkURL: $0.value.art, uri: nil) }

        // Top tracks by plays
        var byTrack: [String: (count: Int, play: Play)] = [:]
        for play in plays {
            let entry = byTrack[play.key]
            byTrack[play.key] = ((entry?.count ?? 0) + 1, entry?.play ?? play)
        }
        topTracks = byTrack
            .sorted { $0.value.count > $1.value.count || ($0.value.count == $1.value.count && $0.key < $1.key) }
            .prefix(5)
            .map { Ranked(id: $0.key, title: $0.value.play.title, subtitle: $0.value.play.artist,
                          value: Double($0.value.count), artworkURL: $0.value.play.artworkURL, uri: $0.value.play.uri) }

        // Minutes per day, week or month, depending on how long the period is
        let firstDay = calendar.startOfDay(for: max(interval.start, allPlays.last?.startedAt ?? now))
        let lastDay = calendar.startOfDay(for: min(interval.end.addingTimeInterval(-1), now))
        let spanDays = (calendar.dateComponents([.day], from: firstDay, to: lastDay).day ?? 0) + 1
        let unit: Calendar.Component = spanDays <= 62 ? .day : (spanDays <= 400 ? .weekOfYear : .month)
        bucketUnit = unit
        func bucket(_ date: Date) -> Date {
            calendar.dateInterval(of: unit, for: date)?.start ?? calendar.startOfDay(for: date)
        }
        var perBucket: [Date: Double] = [:]
        for play in plays {
            perBucket[bucket(play.startedAt), default: 0] += play.listened / 60
        }
        var days: [DayMinutes] = []
        var cursor = bucket(firstDay)
        let lastBucket = bucket(lastDay)
        while cursor <= lastBucket {
            days.append(DayMinutes(day: cursor, minutes: perBucket[cursor] ?? 0))
            guard let next = calendar.date(byAdding: unit, value: 1, to: cursor) else { break }
            cursor = next
        }
        self.days = days

        var perHour = Array(repeating: 0.0, count: 24)
        for play in plays {
            perHour[calendar.component(.hour, from: play.startedAt)] += play.listened / 60
        }
        hours = perHour.enumerated().map { HourMinutes(hour: $0.offset, minutes: $0.element) }

        // Days in a row with music, up to today (or yesterday)
        let activeDays = Set(allPlays.map { calendar.startOfDay(for: $0.startedAt) })
        var streak = 0
        var streakDay = calendar.startOfDay(for: now)
        if !activeDays.contains(streakDay) {
            streakDay = calendar.date(byAdding: .day, value: -1, to: streakDay)!
        }
        while activeDays.contains(streakDay) {
            streak += 1
            streakDay = calendar.date(byAdding: .day, value: -1, to: streakDay)!
        }
        self.streak = streak
    }
}
