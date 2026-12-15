import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var spotify: SpotifyConnection
    @ObservedObject private var log = ListeningLog.shared
    @ObservedObject private var notes = NotesStore.shared
    @State private var confirmClear = false
    @State private var search = ""
    /// Years of history are tens of thousands of rows: show it a month at a time.
    @State private var daysShown = 30
    @Environment(\.openURL) private var openURL

    private var filtered: [Play] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return log.allPlays }
        return log.allPlays.filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.artist.localizedCaseInsensitiveContains(query)
                || notes.note(title: $0.title, artist: $0.artist)?.matches(query) == true
        }
    }

    private var days: [(day: Date, plays: [Play])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: filtered) { calendar.startOfDay(for: $0.startedAt) }
        return groups.keys.sorted(by: >).map { day in
            (day, (groups[day] ?? []).sorted { $0.startedAt > $1.startedAt })
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if spotify.isConnected && !spotify.hasStatsAccess {
                    SpotifyAccessCard(reason: "истории прослушиваний Spotify")
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
                if log.allPlays.isEmpty {
                    Card(title: "История пуста", symbol: "clock.arrow.circlepath", tint: .white) {
                        Text("Здесь появятся треки, которые ты слушаешь. Включи музыку, пока SkyTify открыт, или включи «Мгновенное обновление», чтобы история писалась и в фоне.")
                            .cardText()
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
                let allDays = days
                ForEach(allDays.prefix(daysShown), id: \.day) { group in
                    Section {
                        ForEach(group.plays) { play in
                            HistoryRow(play: play, isLive: play.id == log.livePlay?.id)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if let url = URL.spotify(play.uri) { openURL(url) }
                                }
                                .listRowBackground(Color.white.opacity(0.06))
                                .swipeActions {
                                    Button(role: .destructive) { log.delete(play) } label: {
                                        Label("Удалить", systemImage: "trash")
                                    }
                                }
                        }
                    } header: {
                        HStack {
                            Text(dayTitle(group.day))
                            Spacer()
                            Text(RussianPlural.minutes(Int((group.plays.reduce(0) { $0 + $1.listened } / 60).rounded())))
                        }
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.white.opacity(0.6))
                        .textCase(nil)
                    }
                }
                if allDays.count > daysShown {
                    Button {
                        daysShown += 60
                    } label: {
                        Label("Показать ещё (\(allDays.count - daysShown) дн.)", systemImage: "chevron.down")
                            .frame(maxWidth: .infinity)
                    }
                    .listRowBackground(Color.white.opacity(0.06))
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("История")
            .searchable(text: $search, prompt: "Трек, артист или заметка")
            .refreshable { await importSpotify() }
            .toolbar {
                if !log.allPlays.isEmpty {
                    Menu {
                        Button("Очистить историю", systemImage: "trash", role: .destructive) { confirmClear = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .confirmationDialog("Удалить всю историю и статистику SkyTify?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Удалить всё", role: .destructive) { log.clear() }
            }
        }
        .foregroundStyle(.white)
        .task { await importSpotify() }
    }

    private func importSpotify() async {
        guard spotify.hasStatsAccess, let recent = try? await SpotifyAPI.recentlyPlayed() else { return }
        log.importSpotify(recent)
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Сегодня" }
        if calendar.isDateInYesterday(day) { return "Вчера" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ru_RU")))
    }
}

private struct HistoryRow: View {
    let play: Play
    var isLive = false

    var body: some View {
        HStack(spacing: 12) {
            ArtworkThumb(url: play.artworkURL, seedText: play.title, size: 46)
                .overlay(alignment: .bottomTrailing) {
                    Circle()
                        .fill(play.isSpotify ? SpotifyTag.green : Color(red: 0.98, green: 0.24, blue: 0.35))
                        .frame(width: 12, height: 12)
                        .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 2))
                        .offset(x: 3, y: 3)
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(play.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(play.artist).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                if let note = NotesStore.shared.note(title: play.title, artist: play.artist) {
                    Text(([note.tags.joined(separator: " ")] + (note.text.isEmpty ? [] : ["📝 " + note.text])).joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                if isLive {
                    Label("сейчас", systemImage: "waveform")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(SpotifyTag.green)
                        .symbolEffect(.variableColor.iterative)
                } else {
                    Text(play.startedAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption.weight(.semibold))
                }
                Text(TimeFormat.clock(play.listened))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.5))
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 2)
    }
}
