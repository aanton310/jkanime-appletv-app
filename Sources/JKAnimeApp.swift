import SwiftUI

struct JKSheetEpisodeTarget: Identifiable {
    let id = UUID()
    let episodeURL: URL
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

    @State private var selectedTab = 0
    @State private var homePath: [JKNavigationTarget] = []
    @State private var directoryPath: [JKNavigationTarget] = []
    @State private var schedulePath: [JKNavigationTarget] = []
    @State private var favoritesPath: [JKNavigationTarget] = []
    @State private var historyPath: [JKNavigationTarget] = []
    @State private var searchPath: [JKNavigationTarget] = []

    @State private var sheetEpisodeTarget: JKSheetEpisodeTarget?
    @State private var activeVideo: JKPlayableVideo?
    @State private var isResolvingVideo = false
    @State private var resolveError: String?

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack(path: $homePath) {
                JKHomeScreen(
                    onOpenSeries: { url in homePath.append(JKNavigationTarget(url: url)) },
                    onPlayEpisode: playOrChooseSource
                )
                .navigationDestination(for: JKNavigationTarget.self) { target in
                    JKSeriesDetailScreen(seriesURL: target.url, onPlayEpisode: playOrChooseSource)
                }
            }
            .tabItem {
                Label("Inicio", systemImage: "house.fill")
            }
            .tag(0)

            NavigationStack(path: $directoryPath) {
                JKDirectoryScreen(
                    onOpenSeries: { url in directoryPath.append(JKNavigationTarget(url: url)) }
                )
                .navigationDestination(for: JKNavigationTarget.self) { target in
                    JKSeriesDetailScreen(seriesURL: target.url, onPlayEpisode: playOrChooseSource)
                }
            }
            .tabItem {
                Label("Directorio", systemImage: "square.grid.2x2.fill")
            }
            .tag(1)

            NavigationStack(path: $schedulePath) {
                JKScheduleScreen(
                    onOpenSeries: { url in schedulePath.append(JKNavigationTarget(url: url)) }
                )
                .navigationDestination(for: JKNavigationTarget.self) { target in
                    JKSeriesDetailScreen(seriesURL: target.url, onPlayEpisode: playOrChooseSource)
                }
            }
            .tabItem {
                Label("Horario", systemImage: "calendar")
            }
            .tag(2)

            NavigationStack(path: $favoritesPath) {
                JKFavoritesScreen(
                    onOpenSeries: { url in favoritesPath.append(JKNavigationTarget(url: url)) },
                    onGoToAccount: { selectedTab = 6 }
                )
                .navigationDestination(for: JKNavigationTarget.self) { target in
                    JKSeriesDetailScreen(seriesURL: target.url, onPlayEpisode: playOrChooseSource)
                }
            }
            .tabItem {
                Label("Me gusta", systemImage: "heart.fill")
            }
            .tag(3)

            NavigationStack(path: $historyPath) {
                JKHistoryScreen(
                    onOpenSeries: { url in historyPath.append(JKNavigationTarget(url: url)) },
                    onPlayEpisode: playOrChooseSource
                )
                .navigationDestination(for: JKNavigationTarget.self) { target in
                    JKSeriesDetailScreen(seriesURL: target.url, onPlayEpisode: playOrChooseSource)
                }
            }
            .tabItem {
                Label("Historial", systemImage: "clock.arrow.circlepath")
            }
            .tag(4)

            NavigationStack(path: $searchPath) {
                JKSearchScreen(
                    onOpenSeries: { url in searchPath.append(JKNavigationTarget(url: url)) }
                )
                .navigationDestination(for: JKNavigationTarget.self) { target in
                    JKSeriesDetailScreen(seriesURL: target.url, onPlayEpisode: playOrChooseSource)
                }
            }
            .tabItem {
                Label("Buscar", systemImage: "magnifyingglass")
            }
            .tag(5)

            NavigationStack {
                JKAccountScreen()
            }
            .tabItem {
                Label("Cuenta", systemImage: sessionStore.isSignedIn ? "person.crop.circle.fill" : "person.crop.circle")
            }
            .tag(6)
        }
        .overlay {
            if isResolvingVideo {
                JKBusyOverlay(message: "Cargando video sin publicidad…")
            }
        }
        .sheet(item: $sheetEpisodeTarget) { target in
            JKSourcePickerSheet(
                episodeURL: target.episodeURL,
                onOpenSeries: openSeriesFromActiveTab,
                onPlayEpisode: playOrChooseSource,
                onPlayVideo: { video in activeVideo = video }
            )
        }
        .fullScreenCover(item: $activeVideo) { video in
            JKFullScreenPlayerView(video: video)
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

    private func openSeriesFromActiveTab(_ url: URL) {
        let target = JKNavigationTarget(url: url)
        switch selectedTab {
        case 0: homePath.append(target)
        case 1: directoryPath.append(target)
        case 2: schedulePath.append(target)
        case 3: favoritesPath.append(target)
        case 4: historyPath.append(target)
        case 5: searchPath.append(target)
        default:
            selectedTab = 0
            homePath.append(target)
        }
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
                sheetEpisodeTarget = JKSheetEpisodeTarget(episodeURL: episodeURL)
            }
        }
    }
}
