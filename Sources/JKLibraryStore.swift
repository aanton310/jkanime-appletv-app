import Combine
import Foundation

@MainActor
final class JKHistoryStore: ObservableObject {
    static let shared = JKHistoryStore()

    @Published private(set) var entries: [JKHistoryEntry] = []
    @Published private(set) var watchedIDs: Set<String> = []

    private let entriesStorageKey = "jk_clean_history_entries_v1"
    private let watchedStorageKey = "jk_clean_watched_ids_v1"

    private init() {
        if let saved = UserDefaults.standard.stringArray(forKey: watchedStorageKey) {
            watchedIDs = Set(saved)
        }
        if let data = UserDefaults.standard.data(forKey: entriesStorageKey),
           let decoded = try? JSONDecoder().decode([JKHistoryEntry].self, from: data) {
            entries = decoded
        }
    }

    func isWatched(_ url: URL) -> Bool {
        let key = Self.normalize(url)
        return watchedIDs.contains(key) || watchedIDs.contains(url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
    }

    func recordPlayback(_ video: JKPlayableVideo) {
        let key = Self.normalize(video.episodeURL)
        watchedIDs.insert(key)
        UserDefaults.standard.set(Array(watchedIDs), forKey: watchedStorageKey)

        let existing = entries.first { Self.normalize($0.episodeURL) == key || $0.id == key }
        let entry = JKHistoryEntry(
            id: key,
            episodeTitle: video.episodeTitle,
            seriesTitle: video.seriesTitle.isEmpty ? (existing?.seriesTitle ?? "Anime") : video.seriesTitle,
            episodeNumber: video.episodeNumber,
            slug: video.slug,
            episodeURL: video.episodeURL,
            seriesURL: video.seriesURL ?? existing?.seriesURL,
            thumbnailURL: video.thumbnailURL ?? existing?.thumbnailURL,
            watchedAt: Date()
        )
        entries.removeAll { Self.normalize($0.episodeURL) == key || $0.id == key }
        entries.insert(entry, at: 0)
        if entries.count > 150 {
            entries = Array(entries.prefix(150))
        }
        persist()

        if !video.slug.isEmpty, !video.episodeNumber.isEmpty, JKSessionStore.shared.isSignedIn {
            let thumbFile = video.thumbnailURL?.lastPathComponent ?? ""
            Task {
                await JKNetworkClient.shared.syncWatchedEpisode(
                    slug: video.slug,
                    seriesTitle: video.seriesTitle,
                    episodeNumber: video.episodeNumber,
                    thumbFilename: thumbFile
                )
            }
        }
    }

    func mergeRemote(_ remoteEntries: [JKHistoryEntry]) {
        guard !remoteEntries.isEmpty else { return }
        var changed = false
        for item in remoteEntries.reversed() {
            watchedIDs.insert(item.id)
            if !entries.contains(where: { $0.id == item.id }) {
                entries.append(item)
                changed = true
            }
        }
        UserDefaults.standard.set(Array(watchedIDs), forKey: watchedStorageKey)
        if changed {
            entries.sort { $0.watchedAt > $1.watchedAt }
            if entries.count > 150 {
                entries = Array(entries.prefix(150))
            }
            persist()
        }
    }

    func delete(_ entry: JKHistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        persist()
    }

    func clearAll() {
        entries = []
        watchedIDs = []
        UserDefaults.standard.removeObject(forKey: entriesStorageKey)
        UserDefaults.standard.removeObject(forKey: watchedStorageKey)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: entriesStorageKey)
        }
    }

    nonisolated static func normalize(_ url: URL) -> String {
        let cleanPath = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        if !cleanPath.isEmpty {
            return cleanPath
        }
        return url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
    }
}

@MainActor
final class JKFavoritesStore: ObservableObject {
    static let shared = JKFavoritesStore()

    @Published private(set) var items: [JKFavoriteAnime] = []

    private let storageKey = "jk_clean_favorites_v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([JKFavoriteAnime].self, from: data) {
            items = decoded
        }
    }

    func isFavorite(_ seriesURL: URL) -> Bool {
        let key = JKHistoryStore.normalize(seriesURL)
        return items.contains { JKHistoryStore.normalize($0.seriesURL) == key || $0.id == key }
    }

    func setFavorite(_ liked: Bool, detail: JKAnimeSeriesDetail) {
        let key = JKHistoryStore.normalize(detail.seriesURL)
        if liked {
            let existing = items.first { JKHistoryStore.normalize($0.seriesURL) == key || $0.id == key }
            let item = JKFavoriteAnime(
                id: key,
                title: detail.title,
                seriesURL: detail.seriesURL,
                posterURL: detail.posterURL ?? existing?.posterURL,
                typeLabel: detail.type.isEmpty ? "Serie" : detail.type,
                savedAt: existing?.savedAt ?? Date()
            )
            items.removeAll { JKHistoryStore.normalize($0.seriesURL) == key || $0.id == key }
            items.insert(item, at: 0)
        } else {
            items.removeAll { JKHistoryStore.normalize($0.seriesURL) == key || $0.id == key }
        }
        persist()
    }

    func remove(_ item: JKFavoriteAnime) {
        items.removeAll { $0.id == item.id }
        persist()
    }

    func mergeRemote(_ cards: [JKAnimeSummary]) {
        guard !cards.isEmpty else { return }
        var changed = false
        for card in cards.reversed() {
            let key = JKHistoryStore.normalize(card.seriesURL)
            if !items.contains(where: { $0.id == key }) {
                items.insert(
                    JKFavoriteAnime(
                        id: key,
                        title: card.title,
                        seriesURL: card.seriesURL,
                        posterURL: card.posterURL,
                        typeLabel: card.typeLabel.isEmpty ? "Serie" : card.typeLabel,
                        savedAt: Date()
                    ),
                    at: 0
                )
                changed = true
            }
        }
        if changed { persist() }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}

@MainActor
final class JKSavedStore: ObservableObject {
    static let shared = JKSavedStore()

    @Published private(set) var items: [JKSavedAnimeItem] = []

    private let storageKey = "jk_clean_saved_animes_v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([JKSavedAnimeItem].self, from: data) {
            items = decoded
        }
    }

    func status(for seriesURL: URL) -> JKSaveStatus? {
        let key = JKHistoryStore.normalize(seriesURL)
        return items.first(where: { JKHistoryStore.normalize($0.seriesURL) == key || $0.id == key })?.status
    }

    func setStatus(_ status: JKSaveStatus?, detail: JKAnimeSeriesDetail) {
        let key = JKHistoryStore.normalize(detail.seriesURL)
        if let status {
            let entry = JKSavedAnimeItem(
                id: key,
                animeID: detail.animeID,
                title: detail.title,
                seriesURL: detail.seriesURL,
                posterURL: detail.posterURL,
                typeLabel: detail.type.isEmpty ? "Serie" : detail.type,
                status: status,
                savedAt: Date()
            )
            items.removeAll { JKHistoryStore.normalize($0.seriesURL) == key || $0.id == key }
            items.insert(entry, at: 0)
        } else {
            items.removeAll { JKHistoryStore.normalize($0.seriesURL) == key || $0.id == key }
        }
        persist()
    }

    func mergeRemote(_ remoteItems: [JKSavedAnimeItem]) {
        guard !remoteItems.isEmpty else { return }
        var changed = false
        for remote in remoteItems.reversed() {
            if let existingIndex = items.firstIndex(where: { $0.id == remote.id }) {
                if items[existingIndex].status != remote.status {
                    items[existingIndex].status = remote.status
                    changed = true
                }
            } else {
                items.insert(remote, at: 0)
                changed = true
            }
        }
        if changed { persist() }
    }

    func remove(_ item: JKSavedAnimeItem) {
        items.removeAll { $0.id == item.id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}

@MainActor
final class JKSessionStore: ObservableObject {
    static let shared = JKSessionStore()

    @Published private(set) var profile: JKAccountProfile?
    @Published var isSyncing = false

    private let storageKey = "jk_clean_account_profile_v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(JKAccountProfile.self, from: data) {
            profile = decoded
        }
    }

    var isSignedIn: Bool {
        profile != nil
    }

    func signIn(identifier: String, password: String) async throws {
        let signedInProfile = try await JKNetworkClient.shared.login(identifier: identifier, password: password)
        profile = signedInProfile
        persist(signedInProfile)
        await syncAccount()
    }

    func register(username: String, email: String, password: String, confirmation: String) async throws {
        let createdProfile = try await JKNetworkClient.shared.register(
            username: username,
            email: email,
            password: password,
            confirmation: confirmation
        )
        profile = createdProfile
        persist(createdProfile)
        await syncAccount()
    }

    func syncAccount() async {
        guard let current = profile else { return }
        isSyncing = true
        defer { isSyncing = false }

        do {
            let remote = try await JKNetworkClient.shared.fetchSessionAndLibrary(
                fallbackIdentifier: current.identifier,
                cachedToken: current.token
            )
            if let remoteProfile = remote.profile {
                profile = remoteProfile
                persist(remoteProfile)
                JKFavoritesStore.shared.mergeRemote(remote.favorites)
                JKSavedStore.shared.mergeRemote(remote.savedItems)
                JKHistoryStore.shared.mergeRemote(remote.history)
            } else {
                // Only clear if the server explicitly answered Unauthenticated (session expired)
                profile = nil
                UserDefaults.standard.removeObject(forKey: storageKey)
            }
        } catch {
            // Keep existing profile on temporary network issues
        }
    }

    func signOut() async {
        await JKNetworkClient.shared.logout()
        profile = nil
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    private func persist(_ account: JKAccountProfile) {
        if let data = try? JSONEncoder().encode(account) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
