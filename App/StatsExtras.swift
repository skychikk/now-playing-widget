import SwiftUI

// MARK: - Daily goal

struct DailyGoalCard: View {
    let plays: [Play]
    @AppStorage("dailyGoalMinutes") private var goal = 60

    private var todayMinutes: Double {
        let start = Calendar.current.startOfDay(for: Date())
        return plays.filter { $0.startedAt >= start }.reduce(0) { $0 + $1.listened } / 60
    }

    var body: some View {
        let minutes = todayMinutes
        let progress = min(1, minutes / Double(max(goal, 1)))
        Card(title: "Цель на сегодня", symbol: "target", tint: Color(hex: 0x34D399)) {
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(.white.opacity(0.12), lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(AngularGradient(colors: [Color(hex: 0x34D399), Color(hex: 0x22D3EE), Color(hex: 0x34D399)], center: .center),
                                style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(duration: 0.8), value: progress)
                    VStack(spacing: 0) {
                        Text("\(Int(minutes.rounded()))")
                            .font(.system(size: 26, weight: .heavy, design: .rounded))
                        Text("из \(goal)").font(.caption2).foregroundStyle(.white.opacity(0.6))
                    }
                }
                .frame(width: 104, height: 104)

                VStack(alignment: .leading, spacing: 8) {
                    Text(progress >= 1 ? "Цель выполнена 🎉" : "Ещё \(RussianPlural.minutes(max(0, goal - Int(minutes.rounded()))))")
                        .font(.headline)
                    Stepper(value: $goal, in: 10...600, step: 10) {
                        Text("Цель: \(goal) мин").font(.subheadline).foregroundStyle(.white.opacity(0.75))
                    }
                }
            }
        }
    }
}

// MARK: - Achievements

struct Achievement: Identifiable {
    let id: String
    let emoji: String
    let title: String
    let detail: String
    let unlocked: Bool
    let progress: Double
}

enum Achievements {
    static func compute(_ plays: [Play]) -> [Achievement] {
        let calendar = Calendar.current
        let minutes = plays.reduce(0) { $0 + $1.listened } / 60
        let days = Set(plays.map { calendar.startOfDay(for: $0.startedAt) })
        let artists = Set(plays.map(\.mainArtist)).count
        var perDay: [Date: Double] = [:]
        for play in plays { perDay[calendar.startOfDay(for: play.startedAt), default: 0] += play.listened / 60 }
        let bestDay = perDay.values.max() ?? 0
        var perTrack: [String: Int] = [:]
        for play in plays { perTrack[play.key, default: 0] += 1 }
        let bestTrack = perTrack.values.max() ?? 0
        let hours = plays.map { calendar.component(.hour, from: $0.startedAt) }
        let night = hours.contains { $0 < 5 }
        let morning = hours.contains { (5..<8).contains($0) }
        let bothSources = plays.contains(where: \.isSpotify) && plays.contains { !$0.isSpotify }

        // Longest run of days in a row
        var longest = 0
        var run = 0
        var previous: Date?
        for day in days.sorted() {
            if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == day {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
            previous = day
        }

        func item(_ id: String, _ emoji: String, _ title: String, _ detail: String, value: Double, goal: Double) -> Achievement {
            Achievement(id: id, emoji: emoji, title: title, detail: detail, unlocked: value >= goal, progress: min(1, value / goal))
        }

        return [
            item("first", "🎵", "Первый трек", "Послушай любой трек", value: Double(plays.count), goal: 1),
            item("m100", "⏱️", "100 минут", "100 минут музыки", value: minutes, goal: 100),
            item("m1000", "🎧", "Тысячник", "1 000 минут музыки", value: minutes, goal: 1000),
            item("m10000", "🏆", "Меломан", "10 000 минут музыки", value: minutes, goal: 10_000),
            item("s3", "🔥", "Разогрев", "3 дня подряд", value: Double(longest), goal: 3),
            item("s7", "📅", "Неделя музыки", "7 дней подряд", value: Double(longest), goal: 7),
            item("s30", "💎", "Месяц без пауз", "30 дней подряд", value: Double(longest), goal: 30),
            item("marathon", "🏃", "Марафон", "3 часа музыки за день", value: bestDay, goal: 180),
            item("explorer", "🧭", "Исследователь", "50 разных артистов", value: Double(artists), goal: 50),
            item("loyal", "💞", "Верный фанат", "Один трек 10 раз", value: Double(bestTrack), goal: 10),
            item("owl", "🦉", "Ночная сова", "Музыка между 0:00 и 5:00", value: night ? 1 : 0, goal: 1),
            item("bird", "🌅", "Ранняя пташка", "Музыка между 5:00 и 8:00", value: morning ? 1 : 0, goal: 1),
            item("both", "🔀", "Два мира", "Слушать и Spotify, и «Музыку»", value: bothSources ? 1 : 0, goal: 1),
        ]
    }
}

struct AchievementsCard: View {
    let plays: [Play]

    var body: some View {
        let items = Achievements.compute(plays)
        let unlocked = items.filter(\.unlocked).count
        Card(title: "Достижения · \(unlocked) из \(items.count)", symbol: "rosette", tint: .yellow) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                ForEach(items) { achievement in
                    VStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .fill(achievement.unlocked ? Color.yellow.opacity(0.22) : .white.opacity(0.06))
                            Circle()
                                .trim(from: 0, to: achievement.progress)
                                .stroke(achievement.unlocked ? Color.yellow : .white.opacity(0.35),
                                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text(achievement.emoji)
                                .font(.system(size: 26))
                                .grayscale(achievement.unlocked ? 0 : 1)
                                .opacity(achievement.unlocked ? 1 : 0.45)
                        }
                        .frame(width: 58, height: 58)
                        Text(achievement.title)
                            .font(.caption.weight(.bold))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        Text(achievement.detail)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.55))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: - Discoveries

struct DiscoveriesCard: View {
    let allPlays: [Play]
    let interval: DateInterval

    private struct Discovery {
        let newArtists: [(name: String, minutes: Double, art: String?)]
        let newTracks: Int
        let trackOfWeek: Play?
        let weekCount: Int
    }

    private var discovery: Discovery {
        // First time each artist and track was heard
        var firstArtist: [String: Date] = [:]
        var firstTrack: [String: Date] = [:]
        for play in allPlays {
            firstArtist[play.mainArtist] = min(firstArtist[play.mainArtist] ?? .distantFuture, play.startedAt)
            firstTrack[play.key] = min(firstTrack[play.key] ?? .distantFuture, play.startedAt)
        }
        let inPeriod = allPlays.filter { interval.contains($0.startedAt) }
        var artistMinutes: [String: (Double, String?)] = [:]
        for play in inPeriod where interval.contains(firstArtist[play.mainArtist] ?? .distantPast) {
            let entry = artistMinutes[play.mainArtist] ?? (0, nil)
            artistMinutes[play.mainArtist] = (entry.0 + play.listened / 60, entry.1 ?? play.artworkURL)
        }
        let newArtists = artistMinutes
            .sorted { $0.value.0 > $1.value.0 }
            .prefix(5)
            .map { (name: $0.key, minutes: $0.value.0, art: $0.value.1) }
        let newTracks = firstTrack.values.filter { interval.contains($0) }.count

        let weekStart = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        var weekCounts: [String: (Int, Play)] = [:]
        for play in allPlays where play.startedAt >= weekStart {
            let entry = weekCounts[play.key]
            weekCounts[play.key] = ((entry?.0 ?? 0) + 1, entry?.1 ?? play)
        }
        let best = weekCounts.values.max { $0.0 < $1.0 }
        return Discovery(newArtists: Array(newArtists), newTracks: newTracks, trackOfWeek: best?.1, weekCount: best?.0 ?? 0)
    }

    var body: some View {
        let found = discovery
        Card(title: "Открытия", symbol: "sparkles", tint: Color(hex: 0x38BDF8)) {
            if let track = found.trackOfWeek {
                HStack(spacing: 12) {
                    ArtworkThumb(url: track.artworkURL, seedText: track.title, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Трек недели").font(.caption.weight(.heavy)).foregroundStyle(Color(hex: 0x38BDF8))
                        Text(track.title).font(.subheadline.weight(.bold)).lineLimit(1)
                        Text("\(track.artist) · \(found.weekCount) ×").font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                }
            }
            Text("Новых треков за период: \(found.newTracks)")
                .font(.subheadline.weight(.semibold))
            if found.newArtists.isEmpty {
                Text("Новых артистов за этот период пока нет. Самое время включить что-то незнакомое ✨").cardText()
            } else {
                Text("Новые артисты").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                ScrollView(.horizontal) {
                    HStack(spacing: 14) {
                        ForEach(found.newArtists, id: \.name) { artist in
                            VStack(spacing: 6) {
                                ArtworkThumb(url: artist.art, seedText: artist.name, size: 64, circle: true)
                                Text(artist.name).font(.caption.weight(.semibold)).lineLimit(1).frame(width: 76)
                                Text("\(Int(artist.minutes.rounded())) мин").font(.caption2).foregroundStyle(.white.opacity(0.55))
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}
