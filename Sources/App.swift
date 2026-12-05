import SwiftUI

struct EpisodeSheetTarget: Identifiable {
    let id = UUID()
    let url: URL
}

struct SeriesRoute: Identifiable, Hashable {
    let id: String
    let url: URL

    init(url: URL) {
        self.id = url.absoluteString
        self.url = url
    }
}

@main
struct JKAnimeAppleTVApp: App {
    var body: some Scene {
        WindowGroup {
            RootTVView()
        }
    }
}

struct RootTVView: View {
    @ObservedObject private var authStore = AuthSessionStore.shared

    @State private var navigationPath: [SeriesRoute] = []
    @State private var episodeSheetTarget: EpisodeSheetTarget?
    @State private var activeStream: ResolvedStream?
    @State private var isQuickResolving = false
    @State private var quickResolveError: String?

    var body: some View {
        NavigationStack(path: $navigationPath) {
            TabView {
                HomeView(
                    onSelectSeries: openSeries,
                    onPlayEpisode: playEpisodeDirectlyOrChoose
                )
                .tabItem {
                    Label("Inicio", systemImage: "house.fill")
                }

                CatalogView(
                    fixedFilter: nil,
                    onSelectSeries: openSeries,
                    onPlayEpisode: playEpisodeDirectlyOrChoose
                )
                .tabItem {
                    Label("Directorio", systemImage: "square.grid.2x2.fill")
                }

                LikedAnimesView(onSelectSeries: openSeries)
                    .tabItem {
                        Label("Me gusta", systemImage: "heart.fill")
                    }

                HistoryView(
                    onSelectSeries: openSeries,
                    onPlayEpisode: playEpisodeDirectlyOrChoose
                )
                .tabItem {
                    Label("Historial", systemImage: "clock.arrow.circlepath")
                }

                SearchView(
                    onSelectSeries: openSeries,
                    onPlayEpisode: playEpisodeDirectlyOrChoose
                )
                .tabItem {
                    Label("Buscar", systemImage: "magnifyingglass")
                }

                AccountView()
                    .tabItem {
                        Label(
                            authStore.isLoggedIn ? "Cuenta" : "Iniciar sesión",
                            systemImage: authStore.isLoggedIn ? "person.crop.circle.fill" : "person.crop.circle"
                        )
                    }
            }
            .navigationDestination(for: SeriesRoute.self) { route in
                AnimeDetailView(seriesURL: route.url, onPlayEpisode: playEpisodeDirectlyOrChoose)
            }
        }
        .overlay {
            if isQuickResolving {
                LoadingOverlayView(message: "Conectando reproductor sin publicidad…")
            }
        }
        .sheet(item: $episodeSheetTarget) { target in
            EpisodeResolverSheet(
                episodeURL: target.url,
                onOpenSeries: openSeries,
                onPlayEpisode: playEpisodeDirectlyOrChoose,
                onPlayStream: { stream in
                    activeStream = stream
                }
            )
        }
        .fullScreenCover(item: $activeStream) { stream in
            FullScreenPlayerContainer(stream: stream)
        }
        .alert("No se pudo reproducir", isPresented: Binding(
            get: { quickResolveError != nil },
            set: { if !$0 { quickResolveError = nil } }
        )) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(quickResolveError ?? "")
        }
        .task {
            if authStore.isLoggedIn {
                await authStore.refreshSession()
            }
        }
    }

    private func openSeries(_ url: URL) {
        navigationPath.append(SeriesRoute(url: url))
    }

    private func playEpisodeDirectlyOrChoose(_ episodeURL: URL) {
        isQuickResolving = true
        Task {
            do {
                let info = try await JKAnimeService.shared.fetchEpisodeInfo(url: episodeURL)
                let stream = try await JKAnimeService.shared.resolveBestPlayableStream(for: info, episodeURL: episodeURL)
                isQuickResolving = false
                activeStream = stream
            } catch {
                isQuickResolving = false
                episodeSheetTarget = EpisodeSheetTarget(url: episodeURL)
            }
        }
    }
}
