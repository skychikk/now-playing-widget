import Foundation
import SwiftUI

/// One listened track.
struct Play: Codable, Identifiable, Hashable, Sendable {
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
    /// Worked out once: stats read these tens of thousands of times.
    let key: String
    let mainArtist: String

    init(id: UUID = UUID(), source: String, title: String, artist: String, album: String, duration: Double,
         startedAt: Date, listened: Double, artworkURL: String? = nil, uri: String? = nil) {
        self.id = id
        self.source = source
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.startedAt = startedAt
        self.listened = listened
        self.artworkURL = artworkURL
        self.uri = uri
        key = PlayKey.make(source: source, title: title, artist: artist)
        mainArtist = artist.components(separatedBy: ", ").first ?? artist
    }

    private enum CodingKeys: String, CodingKey {
        case id, source, title, artist, album, duration, startedAt, listened, artworkURL, uri
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
                  source: try c.decode(String.self, forKey: .source),
                  title: try c.decode(String.self, forKey: .title),
                  artist: try c.decode(String.self, forKey: .artist),
                  album: try c.decodeIfPresent(String.self, forKey: .album) ?? "",
                  duration: try c.decode(Double.self, forKey: .duration),
                  startedAt: try c.decode(Date.self, forKey: .startedAt),
                  listened: try c.decode(Double.self, forKey: .listened),
                  artworkURL: try c.decodeIfPresent(String.self, forKey: .artworkURL),
                  uri: try c.decodeIfPresent(String.self, forKey: .uri))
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
        // Plays are newest first, so a match can only be near the top
        guard let livePlay, !plays.prefix(30).contains(where: { isSamePlay($0, livePlay) }) else { return plays }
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
        // Years of history take a moment to read: do it off the main thread
        let url = fileURL
        Task {
            let saved = await Task.detached(priority: .userInitiated) { () -> [Play] in
                guard let data = try? Data(contentsOf: url) else { return [] }
                return (try? JSONDecoder().decode([Play].self, from: data)) ?? []
            }.value
            let recordedMeanwhile = plays
            plays = recordedMeanwhile.isEmpty ? saved : Self.merged(saved, with: recordedMeanwhile).plays
            isLoaded = true
            if !recordedMeanwhile.isEmpty { save() }
        }
    }

    /// Nothing is written before the saved diary has been read, so it can't be overwritten.
    private var isLoaded = false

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
        guard !ScreenshotMode.isDemo, isLoaded else { return }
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
        var noTrack = 0
        var noDate = 0
        var tooShort = 0
        var sampleKeys: [String] = []
        var technicalLog = false
        var unnamed = 0
    }

    /// Imports the files from Spotify's "Download your data": the lifetime
    /// "Extended streaming history" (Streaming_History_Audio_*.json) or the
    /// one-year "Account data" (StreamingHistory_music_*.json).
    func importSpotifyExport(_ urls: [URL]) async -> ImportSummary {
        var parsed = await Task.detached(priority: .userInitiated) {
            SpotifyExportParser.parse(urls)
        }.value

        // The technical log has only track ids: ask Spotify for names and covers
        var unnamed = 0
        if !parsed.streams.isEmpty {
            let ids = Array(Set(parsed.streams.map(\.trackID)))
            let items = (try? await SpotifyAPI.tracks(ids: ids)) ?? []
            var byID: [String: SpotifyAPI.PlayerState.Item] = [:]
            for item in items { if let id = item.id { byID[id] = item } }
            for stream in parsed.streams {
                guard let track = byID[stream.trackID] else { unnamed += 1; continue }
                let images = (track.album?.images ?? []).sorted { ($0.width ?? 0) < ($1.width ?? 0) }
                let listened = stream.milliseconds / 1000
                parsed.plays.append(Play(
                    source: TrackSource.spotify.rawValue,
                    title: track.name,
                    artist: track.artists?.map(\.name).joined(separator: ", ") ?? "Spotify",
                    album: track.album?.name ?? "",
                    duration: Double(track.duration_ms) / 1000,
                    startedAt: stream.ended.addingTimeInterval(-listened),
                    listened: listened,
                    artworkURL: (images.first { ($0.width ?? 0) >= 250 } ?? images.last)?.url,
                    uri: track.uri
                ))
            }
        }

        let (added, duplicates) = await mergeInBackground(parsed.plays)
        return ImportSummary(files: parsed.files, added: added, duplicates: duplicates, skipped: parsed.skipped,
                             unreadable: parsed.unreadable, earliest: parsed.plays.map(\.startedAt).min(),
                             noTrack: parsed.noTrack, noDate: parsed.noDate, tooShort: parsed.tooShort,
                             sampleKeys: parsed.sampleKeys, technicalLog: !parsed.streams.isEmpty,
                             unnamed: unnamed)
    }

    /// Adds plays from a backup, skipping the ones already here.
    func merge(_ incoming: [Play]) -> (added: Int, duplicates: Int) {
        let result = Self.merged(plays, with: incoming)
        if result.added > 0 {
            plays = result.plays
            save()
        }
        return (result.added, result.duplicates)
    }

    /// Same as merge, but the heavy work runs off the main thread so the app never freezes.
    func mergeInBackground(_ incoming: [Play]) async -> (added: Int, duplicates: Int) {
        let current = plays
        let result = await Task.detached(priority: .userInitiated) {
            Self.merged(current, with: incoming)
        }.value
        if result.added > 0 {
            // One change instead of one per play: SwiftUI redraws once
            plays = result.plays
            save()
        }
        return (result.added, result.duplicates)
    }

    /// Match by track + the minute it ended (±1), fast even for years of plays.
    nonisolated private static func merged(_ existing: [Play], with incoming: [Play])
        -> (plays: [Play], added: Int, duplicates: Int) {
        var seen = Set<String>(minimumCapacity: existing.count + incoming.count)
        for play in existing { seen.insert(endKey(play, offset: 0)) }
        var result = existing
        result.reserveCapacity(existing.count + incoming.count)
        var added = 0
        var duplicates = 0
        for play in incoming {
            if (-1...1).contains(where: { seen.contains(endKey(play, offset: $0)) }) {
                duplicates += 1
                continue
            }
            seen.insert(endKey(play, offset: 0))
            result.append(play)
            added += 1
        }
        if added > 0 { result.sort { $0.startedAt > $1.startedAt } }
        return (result, added, duplicates)
    }

    nonisolated private static func endKey(_ play: Play, offset: Int) -> String {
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
        /// Why entries were skipped, to explain it in the app
        var noTrack = 0
        var noDate = 0
        var tooShort = 0
        /// Field names of the first entry, shown when nothing could be read
        var sampleKeys: [String] = []
        /// Plays from Spotify's technical log: only a track id, names are looked up later
        var streams: [Stream] = []
    }

    struct Stream {
        let trackID: String
        let ended: Date
        let milliseconds: Double
    }

    /// Takes the first field that exists under any of these names.
    private static func string(_ entry: [String: Any], _ keys: [String]) -> String? {
        for key in keys {
            if let value = entry[key] as? String, !value.isEmpty { return value }
        }
        return nil
    }

    private static func number(_ entry: [String: Any], _ keys: [String]) -> Double? {
        for key in keys {
            if let value = entry[key] as? NSNumber { return value.doubleValue }
            if let value = entry[key] as? String, let parsed = Double(value) { return parsed }
        }
        return nil
    }

    /// Spotify has written dates in a few different ways over the years.
    private static func date(_ text: String) -> Date? {
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd HH:mm:ss.SSS"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        if let seconds = Double(text) { return Date(timeIntervalSince1970: seconds > 10_000_000_000 ? seconds / 1000 : seconds) }
        return nil
    }

    static func parse(_ urls: [URL]) -> Result {
        var result = Result()

        for url in urls {
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }

            guard let data = try? Data(contentsOf: url),
                  let json = try? JSONSerialization.jsonObject(with: data) else {
                result.unreadable.append(url.lastPathComponent)
                continue
            }
            // Usually a list; some exports wrap it in an object
            var entries = json as? [[String: Any]] ?? []
            if entries.isEmpty, let object = json as? [String: Any] {
                entries = object.values.compactMap { $0 as? [[String: Any]] }.max { $0.count < $1.count } ?? []
            }
            guard !entries.isEmpty else {
                // recipients.json and similar files are not history: just skip them
                if url.lastPathComponent != "recipients.json" {
                    result.unreadable.append(url.lastPathComponent)
                }
                continue
            }
            result.files += 1
            if result.sampleKeys.isEmpty, let first = entries.first {
                result.sampleKeys = first.keys.sorted()
            }

            for entry in entries {
                // "Spotify Technical Log Information" → RawCoreStream.json
                if let content = entry["message_content_uri"] as? String, entry["message_ms_played"] != nil {
                    guard (entry["message_media_type"] as? String ?? "audio") == "audio",
                          content.hasPrefix("spotify:track:") else {
                        result.noTrack += 1
                        result.skipped += 1
                        continue
                    }
                    let milliseconds = number(entry, ["message_ms_played"]) ?? 0
                    guard milliseconds >= 30_000 else {
                        result.tooShort += 1
                        result.skipped += 1
                        continue
                    }
                    guard let when = string(entry, ["timestamp_utc"]), let ended = date(when) else {
                        result.noDate += 1
                        result.skipped += 1
                        continue
                    }
                    result.streams.append(Stream(trackID: String(content.dropFirst("spotify:track:".count)),
                                                 ended: ended, milliseconds: milliseconds))
                    continue
                }
                // Other technical log files (ads, settings…) are not listening history
                if entry.keys.contains(where: { $0.hasPrefix("context_") || $0.hasPrefix("message_") }) {
                    result.skipped += 1
                    continue
                }
                let title = string(entry, ["master_metadata_track_name", "trackName", "track_name", "track", "name", "title"])
                let artist = string(entry, ["master_metadata_album_artist_name", "artistName", "artist_name", "artist"])
                let album = string(entry, ["master_metadata_album_album_name", "albumName", "album_name", "album"])
                let uri = string(entry, ["spotify_track_uri", "trackUri", "track_uri", "uri"])
                let when = string(entry, ["ts", "endTime", "end_time", "timestamp", "played_at", "date"])
                    ?? number(entry, ["ts", "timestamp", "endTime"]).map { String($0) }
                let milliseconds = number(entry, ["ms_played", "msPlayed", "ms_played_total", "duration_ms", "msPlayedTotal"]) ?? 0

                guard let title, let artist else {
                    result.noTrack += 1
                    result.skipped += 1
                    continue
                }
                guard let when, let ended = date(when) else {
                    result.noDate += 1
                    result.skipped += 1
                    continue
                }
                // Spotify itself counts a stream after 30 seconds.
                guard milliseconds >= 30_000 else {
                    result.tooShort += 1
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
    case halfYear = "Полгода"
    case year = "Год"
    case all = "Всё время"
    case custom = "Свой"

    var id: String { rawValue }

    /// The closest ranking Spotify itself keeps for this period.
    var spotifyRange: SpotifyAPI.TimeRange? {
        switch self {
        case .week, .month: return .short
        case .halfYear: return .medium
        case .year, .all: return .long
        case .today, .custom: return nil
        }
    }

    func interval(customStart: Date, customEnd: Date, now: Date = Date()) -> DateInterval {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let start: Date
        switch self {
        case .today: start = today
        case .week: start = calendar.date(byAdding: .day, value: -6, to: today)!
        case .month: start = calendar.date(byAdding: .day, value: -29, to: today)!
        case .halfYear: start = calendar.date(byAdding: .day, value: -181, to: today)!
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
