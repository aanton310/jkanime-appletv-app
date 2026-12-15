import SwiftUI

enum JKRootTab: Hashable {
    case inicio
    case directorio
    case guardado
    case megusta
    case historial
    case buscar
    case cuenta
}

struct JKSheetEpisodeTarget: Identifiable {
    let id = UUID()
    let episodeURL: URL
    let initialError: String?

    init(episodeURL: URL, initialError: String? = nil) {
        self.episodeURL = episodeURL
        self.initialError = initialError
    }
}

@main
struct JKAnimeAppleTVApp: App {
    var body: some Scene {
        WindowGroup {
            JKRootTabContainer()
        }
    }
}

struct JKRootTabContainer: View {
    @ObservedObject private var sessionStore = JKSessionStore.shared

    @State private var selectedTab: JKRootTab = .inicio
    @State private var navigationPath: [JKNavigationTarget] = []
    @State private var sheetEpisodeTarget: JKSheetEpisodeTarget?
    @State private var activeVideo: JKPlayableVideo?
    @State private var activeEpisodes: [JKEpisodeEntry] = []
    @State private var activeEpisodeIndex: Int?
    @State private var isResolvingVideo = false
    @State private var resolveError: String?

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                JKAmbientBackground()

                TabView(selection: $selectedTab) {
                    JKHomeScreen(
                        onOpenSeries: openSeries,
                        onPlayEpisode: openSeriesFromEpisode
                    )
                    .tag(JKRootTab.inicio)
                    .tabItem {
                        Label("Inicio", systemImage: "house.fill")
                    }

                    JKDirectoryScreen(
                        onOpenSeries: openSeries
                    )
                    .tag(JKRootTab.directorio)
                    .tabItem {
                        Label("Directorio", systemImage: "square.grid.2x2.fill")
                    }

                    JKSavedScreen(
                        onOpenSeries: openSeries,
                        onBrowseDirectory: { selectedTab = .directorio }
                    )
                    .tag(JKRootTab.guardado)
                    .tabItem {
                        Label("Guardado", systemImage: "bookmark.fill")
                    }

                    JKFavoritesScreen(
                        onOpenSeries: openSeries,
                        onBrowseDirectory: { selectedTab = .directorio }
                    )
                    .tag(JKRootTab.megusta)
                    .tabItem {
                        Label("Me gusta", systemImage: "heart.fill")
                    }

                    JKHistoryScreen(
                        onOpenSeries: openSeries,
                        onPlayEpisode: { playOrChooseSource($0) },
                        onBrowseDirectory: { selectedTab = .directorio }
                    )
                    .tag(JKRootTab.historial)
                    .tabItem {
                        Label("Historial", systemImage: "clock.arrow.circlepath")
                    }

                    JKSearchScreen(
                        onOpenSeries: openSeries
                    )
                    .tag(JKRootTab.buscar)
                    .tabItem {
                        Label("Buscar", systemImage: "magnifyingglass")
                    }

                    JKAccountScreen()
                        .tag(JKRootTab.cuenta)
                        .tabItem {
                            Label("Cuenta", systemImage: sessionStore.isSignedIn ? "person.crop.circle.fill" : "person.crop.circle")
                        }
                }
            }
            .navigationDestination(for: JKNavigationTarget.self) { target in
                JKSeriesDetailScreen(seriesURL: target.url, isPlayerPresented: activeVideo != nil, onPlayEpisode: playOrChooseSource)
            }
        }
        .overlay {
            if isResolvingVideo {
                JKBusyOverlay(message: "Cargando video sin publicidad…")
            }
        }
        .sheet(item: $sheetEpisodeTarget) { target in
            JKSourcePickerSheet(
                episodeURL: target.episodeURL,
                initialError: target.initialError,
                onOpenSeries: openSeries,
                onPlayEpisode: { playOrChooseSource($0) },
                onPlayVideo: { video in activeVideo = video }
            )
        }
        .fullScreenCover(item: $activeVideo) { video in
            JKFullScreenPlayerView(
                video: video,
                episodes: activeEpisodes,
                currentIndex: activeEpisodeIndex
            ) { failedMessage in
                activeVideo = nil
                activeEpisodes = []
                activeEpisodeIndex = nil
                resolveError = failedMessage
            }
        }
        .alert("Error de reproducción", isPresented: Binding(
            get: { resolveError != nil },
            set: { if !$0 { resolveError = nil } }
        )) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(resolveError ?? "")
        }
        .task {
            if sessionStore.isSignedIn {
                await sessionStore.syncAccount()
            }
        }
    }

    private func openSeries(_ url: URL) {
        let incomingKey = JKHistoryStore.normalize(url)
        if let last = navigationPath.last, JKHistoryStore.normalize(last.url) == incomingKey {
            return
        }
        navigationPath.append(JKNavigationTarget(url: url))
    }

    private func openSeriesFromEpisode(_ episodeURL: URL) {
        if episodeURL.path.hasPrefix("/anime/") {
            openSeries(episodeURL)
            return
        }
        isResolvingVideo = true
        Task {
            do {
                let info = try await JKNetworkClient.shared.resolveEpisodeSources(episodeURL: episodeURL)
                isResolvingVideo = false
                if let seriesURL = info.seriesURL {
                    openSeries(seriesURL)
                } else {
                    sheetEpisodeTarget = JKSheetEpisodeTarget(episodeURL: episodeURL, initialError: nil)
                }
            } catch {
                isResolvingVideo = false
                sheetEpisodeTarget = JKSheetEpisodeTarget(
                    episodeURL: episodeURL,
                    initialError: error.localizedDescription
                )
            }
        }
    }

    private func playOrChooseSource(_ episodeURL: URL, episodes: [JKEpisodeEntry] = [], currentIndex: Int? = nil) {
        activeEpisodes = episodes
        activeEpisodeIndex = currentIndex
        isResolvingVideo = true
        Task {
            do {
                let info = try await JKNetworkClient.shared.resolveEpisodeSources(episodeURL: episodeURL)
                let video = try await JKNetworkClient.shared.resolveBestPlayableVideo(info: info)
                isResolvingVideo = false
                activeVideo = video
            } catch {
                isResolvingVideo = false
                sheetEpisodeTarget = JKSheetEpisodeTarget(
                    episodeURL: episodeURL,
                    initialError: error.localizedDescription
                )
            }
        }
    }
}
