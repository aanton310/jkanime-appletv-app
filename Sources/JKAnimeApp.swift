import SwiftUI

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

    @State private var navigationPath: [JKNavigationTarget] = []
    @State private var sheetEpisodeTarget: JKSheetEpisodeTarget?
    @State private var activeVideo: JKPlayableVideo?
    @State private var isResolvingVideo = false
    @State private var resolveError: String?

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                JKAmbientBackground()

                TabView {
                    JKHomeScreen(
                        onOpenSeries: openSeries,
                        onPlayEpisode: playOrChooseSource
                    )
                    .tabItem {
                        Label("Inicio", systemImage: "house.fill")
                    }

                    JKDirectoryScreen(
                        onOpenSeries: openSeries
                    )
                    .tabItem {
                        Label("Directorio", systemImage: "square.grid.2x2.fill")
                    }

                    JKSavedScreen(
                        onOpenSeries: openSeries
                    )
                    .tabItem {
                        Label("Guardado", systemImage: "bookmark.fill")
                    }

                    JKFavoritesScreen(
                        onOpenSeries: openSeries
                    )
                    .tabItem {
                        Label("Me gusta", systemImage: "heart.fill")
                    }

                    JKHistoryScreen(
                        onOpenSeries: openSeries,
                        onPlayEpisode: playOrChooseSource
                    )
                    .tabItem {
                        Label("Historial", systemImage: "clock.arrow.circlepath")
                    }

                    JKSearchScreen(
                        onOpenSeries: openSeries
                    )
                    .tabItem {
                        Label("Buscar", systemImage: "magnifyingglass")
                    }

                    JKAccountScreen()
                        .tabItem {
                            Label("Cuenta", systemImage: sessionStore.isSignedIn ? "person.crop.circle.fill" : "person.crop.circle")
                        }
                }
                .tabViewStyle(.sidebarAdaptable)
            }
            .navigationDestination(for: JKNavigationTarget.self) { target in
                JKSeriesDetailScreen(seriesURL: target.url, onPlayEpisode: playOrChooseSource)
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
                onPlayEpisode: playOrChooseSource,
                onPlayVideo: { video in activeVideo = video }
            )
        }
        .fullScreenCover(item: $activeVideo) { video in
            JKFullScreenPlayerView(video: video) { failedMessage in
                activeVideo = nil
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
        navigationPath.append(JKNavigationTarget(url: url))
    }

    private func playOrChooseSource(_ episodeURL: URL) {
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
