import Combine
import Foundation

@MainActor
final class WatchHistoryStore: ObservableObject {
    static let shared = WatchHistoryStore()

    @Published private(set) var watchedEpisodeURLs: Set<String> = []
    @Published private(set) var entries: [WatchHistoryEntry] = []

    private let watchedKey = "jkanime_appletv_watched_urls_v1"
    private let entriesKey = "jkanime_appletv_watch_history_v1"

    private init() {
        if let saved = UserDefaults.standard.stringArray(forKey: watchedKey) {
            watchedEpisodeURLs = Set(saved)
        }
        if let data = UserDefaults.standard.data(forKey: entriesKey),
           let decoded = try? JSONDecoder().decode([WatchHistoryEntry].self, from: data) {
            entries = decoded
        }
    }

    func isWatched(_ url: URL) -> Bool {
        watchedEpisodeURLs.contains(normalize(url))
    }

    func recordWatch(stream: ResolvedStream) {
        let key = normalize(stream.episodeURL)
        watchedEpisodeURLs.insert(key)
        UserDefaults.standard.set(Array(watchedEpisodeURLs), forKey: watchedKey)

        let existing = entries.first { $0.id == key }
        let entry = WatchHistoryEntry(
            id: key,
            episodeTitle: stream.title,
            seriesTitle: stream.seriesTitle ?? existing?.seriesTitle,
            episodeURL: stream.episodeURL,
            seriesURL: stream.seriesURL ?? existing?.seriesURL,
            imageURL: stream.imageURL ?? existing?.imageURL,
            watchedAt: Date()
        )
        entries.removeAll { $0.id == key }
        entries.insert(entry, at: 0)
        if entries.count > 150 {
            entries = Array(entries.prefix(150))
        }
        saveEntries()

        if let user = AuthSessionStore.shared.currentUser,
           let slug = stream.seriesSlug,
           !stream.episodeNumber.isEmpty {
            let thumbName = stream.imageURL?.lastPathComponent ?? ""
            Task {
                await JKAnimeService.shared.syncWatchedToServer(
                    slug: slug,
                    seriesTitle: stream.seriesTitle ?? slug,
                    episodeNumber: stream.episodeNumber,
                    thumbName: thumbName,
                    token: user.apiToken
                )
            }
        }
    }

    func mergeFromServer(_ serverEntries: [WatchHistoryEntry]) {
        guard !serverEntries.isEmpty else { return }
        var changed = false
        for entry in serverEntries.reversed() {
            watchedEpisodeURLs.insert(entry.id)
            if !entries.contains(where: { $0.id == entry.id }) {
                entries.append(entry)
                changed = true
            }
        }
        UserDefaults.standard.set(Array(watchedEpisodeURLs), forKey: watchedKey)
        if changed {
            entries.sort { $0.watchedAt > $1.watchedAt }
            if entries.count > 150 {
                entries = Array(entries.prefix(150))
            }
            saveEntries()
        }
    }

    func removeEntry(_ entry: WatchHistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        saveEntries()
    }

    func clearHistory() {
        entries = []
        watchedEpisodeURLs = []
        UserDefaults.standard.removeObject(forKey: watchedKey)
        UserDefaults.standard.removeObject(forKey: entriesKey)
    }

    private func saveEntries() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: entriesKey)
        }
    }

    private func normalize(_ url: URL) -> String {
        url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}

@MainActor
final class LikedAnimesStore: ObservableObject {
    static let shared = LikedAnimesStore()

    @Published private(set) var items: [LikedAnimeItem] = []

    private let storageKey = "jkanime_appletv_liked_v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([LikedAnimeItem].self, from: data) {
            items = decoded
        }
    }

    func isLiked(seriesURL: URL) -> Bool {
        let key = normalize(seriesURL)
        return items.contains { $0.id == key }
    }

    func setLiked(_ liked: Bool, detail: AnimeDetail) {
        setLiked(
            liked,
            title: detail.title,
            seriesURL: detail.seriesURL,
            imageURL: detail.imageURL,
            type: detail.type
        )
    }

    func setLiked(_ liked: Bool, title: String, seriesURL: URL, imageURL: URL?, type: String) {
        let key = normalize(seriesURL)
        if liked {
            let existing = items.first { $0.id == key }
            let item = LikedAnimeItem(
                id: key,
                title: title,
                seriesURL: seriesURL,
                imageURL: imageURL ?? existing?.imageURL,
                type: type.isEmpty ? (existing?.type ?? "Serie") : type,
                addedAt: existing?.addedAt ?? Date()
            )
            items.removeAll { $0.id == key }
            items.insert(item, at: 0)
        } else {
            items.removeAll { $0.id == key }
        }
        save()
    }

    func mergeFromServer(_ cards: [AnimeCard]) {
        guard !cards.isEmpty else { return }
        var changed = false
        for card in cards.reversed() {
            let key = normalize(card.url)
            if !items.contains(where: { $0.id == key }) {
                items.insert(
                    LikedAnimeItem(
                        id: key,
                        title: card.title,
                        seriesURL: card.url,
                        imageURL: card.imageURL,
                        type: card.badge.isEmpty ? "Serie" : card.badge,
                        addedAt: Date()
                    ),
                    at: 0
                )
                changed = true
            }
        }
        if changed { save() }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private func normalize(_ url: URL) -> String {
        url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}

@MainActor
final class AuthSessionStore: ObservableObject {
    static let shared = AuthSessionStore()

    @Published private(set) var currentUser: AuthUser?
    @Published var isCheckingSession = false

    private let userKey = "jkanime_appletv_auth_user_v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: userKey),
           let saved = try? JSONDecoder().decode(AuthUser.self, from: data) {
            currentUser = saved
        }
    }

    var isLoggedIn: Bool {
        currentUser != nil
    }

    func refreshSession() async {
        guard let existing = currentUser else { return }
        isCheckingSession = true
        defer { isCheckingSession = false }

        do {
            let result = try await JKAnimeService.shared.fetchProfileSession(
                token: existing.apiToken,
                fallbackIdentifier: existing.loginIdentifier
            )
            if let user = result.user {
                currentUser = user
                saveUser(user)
                LikedAnimesStore.shared.mergeFromServer(result.likedAnimes)
                WatchHistoryStore.shared.mergeFromServer(result.historyEntries)
            } else {
                currentUser = nil
                UserDefaults.standard.removeObject(forKey: userKey)
            }
        } catch {
            // Preserve cached session if offline
        }
    }

    func login(identifier: String, password: String) async throws {
        let user = try await JKAnimeService.shared.login(identifier: identifier, password: password)
        currentUser = user
        saveUser(user)
        if let profile = try? await JKAnimeService.shared.fetchProfileSession(
            token: user.apiToken,
            fallbackIdentifier: identifier
        ) {
            if let fetchedUser = profile.user {
                currentUser = fetchedUser
                saveUser(fetchedUser)
            }
            LikedAnimesStore.shared.mergeFromServer(profile.likedAnimes)
            WatchHistoryStore.shared.mergeFromServer(profile.historyEntries)
        }
    }

    func logout() async {
        await JKAnimeService.shared.logout()
        currentUser = nil
        UserDefaults.standard.removeObject(forKey: userKey)
    }

    private func saveUser(_ user: AuthUser) {
        if let data = try? JSONEncoder().encode(user) {
            UserDefaults.standard.set(data, forKey: userKey)
        }
    }
}
