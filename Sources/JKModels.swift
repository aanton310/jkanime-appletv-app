import Foundation

struct JKAnimeSummary: Identifiable, Hashable {
    let id: String
    let slug: String
    let title: String
    let seriesURL: URL
    let posterURL: URL?
    let typeLabel: String
    let statusLabel: String
    let badgeLabel: String

    var isLatino: Bool {
        title.localizedCaseInsensitiveContains("latino")
    }
}

struct JKEpisodeCard: Identifiable, Hashable {
    let id: String
    let title: String
    let episodeNumber: String
    let episodeURL: URL
    let seriesURL: URL?
    let thumbnailURL: URL?
    let timeLabel: String
}

struct JKHeroHighlight: Identifiable, Hashable {
    let id: String
    let title: String
    let synopsis: String
    let badge: String
    let seriesURL: URL
    let backdropURL: URL?
}

struct JKEpisodeEntry: Identifiable, Hashable {
    let id: String
    let number: String
    let title: String
    let episodeURL: URL
    let thumbnailURL: URL?
}

enum JKSaveStatus: Int, CaseIterable, Codable, Hashable, Identifiable {
    case guardado = 0
    case mirando = 1
    case visto = 2
    case porVer = 3
    case favorito = 4

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .guardado: return "Guardado"
        case .mirando: return "Mirando"
        case .visto: return "Visto"
        case .porVer: return "Por ver"
        case .favorito: return "Favorito"
        }
    }

    var systemImage: String {
        switch self {
        case .guardado: return "bookmark.fill"
        case .mirando: return "eye.fill"
        case .visto: return "checkmark.circle.fill"
        case .porVer: return "pause.circle.fill"
        case .favorito: return "heart.fill"
        }
    }
}

struct JKSavedAnimeItem: Identifiable, Codable, Hashable {
    let id: String
    let animeID: String?
    let title: String
    let seriesURL: URL
    let posterURL: URL?
    let typeLabel: String
    var status: JKSaveStatus
    let savedAt: Date
}

struct JKAnimeSeriesDetail: Identifiable, Hashable {
    let id: String
    let animeID: String?
    let slug: String
    let title: String
    let seriesURL: URL
    let posterURL: URL?
    let synopsis: String
    let type: String
    let status: String
    let episodeCount: String
    let duration: String
    let releaseDate: String
    let studio: String
    let quality: String
    let score: String
    let genres: [String]
    var episodes: [JKEpisodeEntry]
    let totalEpisodePages: Int
    var loadedEpisodePages: Set<Int>
    var isLikedOnServer: Bool
    var savedStatusOnServer: JKSaveStatus?

    var remainingEpisodePages: [Int] {
        guard totalEpisodePages > 1 else { return [] }
        return (1...totalEpisodePages).reversed().filter { !loadedEpisodePages.contains($0) }
    }
}

struct JKFavoriteAnime: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let seriesURL: URL
    let posterURL: URL?
    let typeLabel: String
    let savedAt: Date
}

struct JKHistoryEntry: Identifiable, Codable, Hashable {
    let id: String
    let episodeTitle: String
    let seriesTitle: String
    let episodeNumber: String
    let slug: String
    let episodeURL: URL
    let seriesURL: URL?
    let thumbnailURL: URL?
    let watchedAt: Date
}

struct JKAccountProfile: Identifiable, Codable, Hashable {
    let id: String
    let username: String
    let identifier: String
    let token: String
}

enum JKServerKind: String, Hashable {
    case desu = "Desu"
    case magi = "Magi"
    case jkplayer = "JKPlayer"
    case savefiles = "SaveFiles"
    case mediafire = "MediaFire"
    case voe = "VOE"
    case unsupported = "Otro"

    var supportsNativeTVPlayback: Bool {
        self != .unsupported
    }
}

struct JKStreamSource: Identifiable, Hashable {
    let id: String
    let displayName: String
    let kind: JKServerKind
    let sourceURL: URL
    let sizeLabel: String
}

struct JKEpisodePlaybackInfo: Hashable {
    let episodeTitle: String
    let seriesTitle: String
    let episodeNumber: String
    let slug: String
    let episodeURL: URL
    let seriesURL: URL?
    let thumbnailURL: URL?
    let prevEpisodeURL: URL?
    let nextEpisodeURL: URL?
    let sources: [JKStreamSource]
}

struct JKPlayableVideo: Identifiable, Hashable {
    let id = UUID()
    let episodeTitle: String
    let seriesTitle: String
    let episodeNumber: String
    let slug: String
    let episodeURL: URL
    let seriesURL: URL?
    let thumbnailURL: URL?
    let streamURL: URL
    let headers: [String: String]
    let serverLabel: String
    let prevEpisodeURL: URL?
    let nextEpisodeURL: URL?
}

struct JKScheduleDay: Identifiable {
    let id: String
    let dayName: String
    let items: [JKAnimeSummary]
}

enum JKCatalogCategory: String, CaseIterable, Identifiable {
    case recientes = "Recientes"
    case populares = "Populares"
    case emision = "En emisión"
    case latino = "Audio Latino"
    case peliculas = "Películas"

    var id: String { rawValue }

    func pageURL(page: Int) -> URL? {
        let base = "https://jkanime.net/directorio"
        switch self {
        case .recientes:
            return URL(string: "\(base)?p=\(page)")
        case .populares:
            return URL(string: "\(base)?filtro=popularidad&p=\(page)")
        case .emision:
            return URL(string: "\(base)?estado=emision&p=\(page)")
        case .latino:
            return URL(string: "\(base)?categoria=latino&p=\(page)")
        case .peliculas:
            return URL(string: "\(base)?tipo=peliculas&p=\(page)")
        }
    }
}

struct JKNavigationTarget: Identifiable, Hashable {
    let id: String
    let url: URL

    init(url: URL) {
        self.id = url.absoluteString
        self.url = url
    }
}
