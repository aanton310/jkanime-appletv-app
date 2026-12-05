import SwiftUI

struct JKHomeScreen: View {
    let onOpenSeries: (URL) -> Void
    let onPlayEpisode: (URL) -> Void

    @ObservedObject private var history = JKHistoryStore.shared

    @State private var heroes: [JKHeroHighlight] = []
    @State private var latestEpisodes: [JKEpisodeCard] = []
    @State private var topAnimes: [JKAnimeSummary] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 40) {
                if isLoading && latestEpisodes.isEmpty {
                    VStack(spacing: 22) {
                        Image("JKAnimeLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(height: 92)
                        ProgressView().scaleEffect(1.4)
                        Text("Cargando JKAnime sin publicidad…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 140)
                } else if let errorMessage, latestEpisodes.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 54))
                            .foregroundStyle(Color.accentColor)
                        Text(errorMessage)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                        Button("Reintentar") {
                            Task { await load() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 120)
                } else {
                    if !heroes.isEmpty {
                        heroShelf
                    }

                    if !history.entries.isEmpty {
                        continueWatchingShelf
                    }

                    if !latestEpisodes.isEmpty {
                        episodesShelf
                    }

                    if !topAnimes.isEmpty {
                        topShelf
                    }
                }
            }
            .padding(.top, 56)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        .task {
            if latestEpisodes.isEmpty {
                await load()
            }
        }
    }

    private var heroShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Destacados")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 40)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 32) {
                    ForEach(heroes) { hero in
                        Button {
                            onOpenSeries(hero.seriesURL)
                        } label: {
                            heroCard(hero)
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 22)
            }
            .scrollClipDisabled()
        }
    }

    private func heroCard(_ hero: JKHeroHighlight) -> some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: hero.backdropURL) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFill()
                default:
                    Color.white.opacity(0.08)
                }
            }
            .frame(width: 760, height: 340)
            .clipped()

            LinearGradient(
                colors: [.clear, .black.opacity(0.92)],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 8) {
                if !hero.badge.isEmpty {
                    Text(hero.badge)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Color.accentColor, in: Capsule())
                }

                Text(hero.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                if !hero.synopsis.isEmpty {
                    Text(hero.synopsis)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(2)
                }
            }
            .padding(28)
        }
        .frame(width: 760, height: 340)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var continueWatchingShelf: some View {
        let cards = history.entries.prefix(12).map { item in
            JKEpisodeCard(
                id: "continue-\(item.id)",
                title: item.seriesTitle,
                episodeNumber: item.episodeNumber,
                episodeURL: item.episodeURL,
                seriesURL: item.seriesURL,
                thumbnailURL: item.thumbnailURL,
                timeLabel: item.episodeTitle
            )
        }
        return VStack(alignment: .leading, spacing: 14) {
            Text("Continuar viendo")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 40)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 28) {
                    ForEach(cards) { card in
                        Button {
                            onPlayEpisode(card.episodeURL)
                        } label: {
                            JKEpisodeTile(episode: card, watched: true)
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 22)
            }
            .scrollClipDisabled()
        }
    }

    private var episodesShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Últimos episodios")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 40)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 28) {
                    ForEach(latestEpisodes) { ep in
                        Button {
                            onPlayEpisode(ep.episodeURL)
                        } label: {
                            JKEpisodeTile(episode: ep, watched: history.isWatched(ep.episodeURL))
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 22)
            }
            .scrollClipDisabled()
        }
    }

    private var topShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Top animes")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 40)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 28) {
                    ForEach(topAnimes) { anime in
                        Button {
                            onOpenSeries(anime.seriesURL)
                        } label: {
                            JKPosterTile(
                                title: anime.title,
                                subtitle: anime.statusLabel,
                                imageURL: anime.posterURL,
                                topBadge: anime.badgeLabel,
                                secondaryBadge: anime.isLatino ? "LAT" : ""
                            )
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 22)
            }
            .scrollClipDisabled()
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let payload = try await JKNetworkClient.shared.fetchHome()
            heroes = payload.heroes
            latestEpisodes = payload.latestEpisodes
            topAnimes = payload.topAnimes
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
