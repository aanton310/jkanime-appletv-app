import Foundation

struct AnimeCard: Identifiable, Hashable {
    let id: String
    let title: String
    let seriesTitle: String
    let episodeLabel: String
    let imageURL: URL?
    let url: URL
    let badge: String
    let audioBadge: String
    let timeAgo: String
    let isEpisode: Bool
}

struct HeroBanner: Identifiable, Hashable {
    let id: String
    let title: String
    let seriesURL: URL
    let imageURL: URL?
    let rating: String
    let synopsis: String
    let badge: String
    let audioBadge: String
}

struct EpisodeItem: Identifiable, Hashable {
    let id: String
    let number: String
    let title: String
    let url: URL
    let date: String
    let audioBadge: String
    let imageURL: URL?
}

struct ReactionState: Hashable {
    var animeNumericID: String?
    var isLiked: Bool
    var likeCount: Int
}

struct AnimeDetail: Identifiable, Hashable {
    let id: String
    let animeNumericID: String?
    let slug: String
    let title: String
    let seriesURL: URL
    let imageURL: URL?
    let synopsis: String
    let status: String
    let type: String
    let releaseDate: String
    let duration: String
    let episodeCount: String
    let studio: String
    let season: String
    let genres: [String]
    let episodes: [EpisodeItem]
    var reaction: ReactionState
}

struct LikedAnimeItem: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let seriesURL: URL
    let imageURL: URL?
    let type: String
    let addedAt: Date
}

struct WatchHistoryEntry: Identifiable, Codable, Hashable {
    let id: String
    let episodeTitle: String
    let seriesTitle: String?
    let episodeURL: URL
    let seriesURL: URL?
    let imageURL: URL?
    let watchedAt: Date
}

struct AuthUser: Identifiable, Codable, Hashable {
    let id: String
    let displayName: String
    let loginIdentifier: String
    let apiToken: String
}

enum MirrorProvider: String, Hashable {
    case desu = "Desu"
    case magi = "Magi"
    case jkplayer = "JKPlayer"
    case voe = "VOE"
    case mediafire = "MediaFire"
    case other = "Servidor"

    var isNativelyPlayable: Bool {
        switch self {
        case .desu, .magi, .jkplayer, .voe, .mediafire:
            return true
        case .other:
            return false
        }
    }
}

struct VideoMirror: Identifiable, Hashable {
    let id: String
    let label: String
    let language: String
    let provider: MirrorProvider
    let url: URL
}

struct EpisodeInfo: Hashable {
    let episodeTitle: String
    let episodeNumber: String
    let seriesTitle: String?
    let seriesSlug: String?
    let seriesURL: URL?
    let imageURL: URL?
    let prevEpisodeURL: URL?
    let nextEpisodeURL: URL?
    let mirrors: [VideoMirror]
}

struct ResolvedStream: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let subtitle: String
    let seriesTitle: String?
    let seriesSlug: String?
    let episodeNumber: String
    let seriesURL: URL?
    let imageURL: URL?
    let streamURL: URL
    let headers: [String: String]
    let providerName: String
    let episodeURL: URL
    let nextEpisodeURL: URL?
}

struct ScheduleItem: Identifiable, Hashable {
    let id: String
    let title: String
    let episodeLabel: String
    let time: String
    let state: String
    let audioBadge: String
    let imageURL: URL?
    let url: URL
    let isEpisode: Bool
}

struct ScheduleDay: Identifiable {
    let id: String
    let dayTitle: String
    let items: [ScheduleItem]
}

enum JKDirectoryFilter: String, CaseIterable, Identifiable {
    case recent = "Recientes"
    case popular = "Populares"
    case ongoing = "En emisión"
    case latino = "Audio Latino"
    case movies = "Películas"
    case schedule = "Horario"

    var id: String { rawValue }

    func urlString(page: Int) -> String {
        switch self {
        case .recent:
            return "https://jkanime.net/directorio?p=\(page)"
        case .popular:
            return "https://jkanime.net/directorio?filtro=popularidad&p=\(page)"
        case .ongoing:
            return "https://jkanime.net/directorio?estado=emision&p=\(page)"
        case .latino:
            return "https://jkanime.net/directorio?categoria=latino&p=\(page)"
        case .movies:
            return "https://jkanime.net/directorio?tipo=peliculas&p=\(page)"
        case .schedule:
            return "https://jkanime.net/horario"
        }
    }
}
