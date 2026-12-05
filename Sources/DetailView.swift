import SwiftUI

struct AnimeDetailView: View {
    let seriesURL: URL
    let onPlayEpisode: (URL) -> Void

    @ObservedObject private var history = WatchHistoryStore.shared
    @ObservedObject private var likedStore = LikedAnimesStore.shared
    @ObservedObject private var authStore = AuthSessionStore.shared

    @State private var detail: AnimeDetail?
    @State private var isLoading = true
    @State private var isUpdatingLike = false
    @State private var likeNotice: String?
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            if let detail {
                AsyncImage(url: detail.imageURL) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .scaledToFill()
                            .ignoresSafeArea()
                            .blur(radius: 48)
                            .opacity(0.28)
                    }
                }
            }

            if isLoading {
                ProgressView("Cargando ficha…")
                    .scaleEffect(1.3)
            } else if let errorMessage {
                VStack(spacing: 18) {
                    Text(errorMessage)
                        .font(.headline)
                    Button("Reintentar") {
                        Task { await loadDetail() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if let detail {
                ScrollView {
                    VStack(alignment: .leading, spacing: 40) {
                        headerSection(detail)
                        episodesSection(detail)
                    }
                    .padding(.horizontal, 60)
                    .padding(.vertical, 40)
                }
            }
        }
        .task {
            if detail == nil {
                await loadDetail()
            }
        }
    }

    private func headerSection(_ detail: AnimeDetail) -> some View {
        let isLiked = detail.reaction.isLiked || likedStore.isLiked(seriesURL: detail.seriesURL)

        return HStack(alignment: .top, spacing: 44) {
            AsyncImage(url: detail.imageURL) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    Color.white.opacity(0.1)
                }
            }
            .frame(width: 320, height: 450)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(radius: 20)

            VStack(alignment: .leading, spacing: 18) {
                Text(detail.title)
                    .font(.largeTitle.weight(.bold))

                HStack(spacing: 14) {
                    if !detail.status.isEmpty { metaChip(detail.status) }
                    if !detail.type.isEmpty { metaChip(detail.type) }
                    if !detail.episodeCount.isEmpty { metaChip("\(detail.episodeCount) eps") }
                    if !detail.studio.isEmpty { metaChip(detail.studio) }
                    if !detail.season.isEmpty { metaChip(detail.season) }
                }

                if !detail.genres.isEmpty {
                    Text(detail.genres.joined(separator: " · "))
                        .font(.callout.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                }

                Text(detail.synopsis)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(6)

                HStack(spacing: 20) {
                    if let first = detail.episodes.last {
                        Button {
                            onPlayEpisode(first.url)
                        } label: {
                            Label("Empezar Ep. \(first.number)", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if let latest = detail.episodes.first, detail.episodes.count > 1 {
                        Button {
                            onPlayEpisode(latest.url)
                        } label: {
                            Label("Último Ep. \(latest.number)", systemImage: "bolt.fill")
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        Task { await toggleLike(detail) }
                    } label: {
                        if isUpdatingLike {
                            ProgressView()
                        } else {
                            let countLabel = detail.reaction.likeCount > 0 ? " (\(detail.reaction.likeCount))" : ""
                            Label(
                                (isLiked ? "Me gusta" : "Dar Me gusta") + countLabel,
                                systemImage: isLiked ? "heart.fill" : "heart"
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(isLiked ? .pink : .white)
                    .disabled(isUpdatingLike)
                }
                .padding(.top, 8)

                if let likeNotice {
                    Text(likeNotice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func episodesSection(_ detail: AnimeDetail) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Episodios (\(detail.episodes.count))")
                .font(.title2.weight(.bold))

            LazyVStack(spacing: 16) {
                ForEach(detail.episodes) { episode in
                    let watched = history.isWatched(episode.url)
                    Button {
                        onPlayEpisode(episode.url)
                    } label: {
                        HStack(spacing: 20) {
                            Text("EP \(episode.number)")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 110, alignment: .leading)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(episode.title)
                                    .font(.headline)
                                    .lineLimit(1)
                                if !episode.date.isEmpty {
                                    Text(episode.date)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            if !episode.audioBadge.isEmpty {
                                Text(episode.audioBadge)
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(.white.opacity(0.14), in: Capsule())
                            }

                            Image(systemName: watched ? "checkmark.circle.fill" : "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(watched ? .green : .white)
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 18)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func metaChip(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(.white.opacity(0.14), in: Capsule())
    }

    private func loadDetail() async {
        isLoading = true
        errorMessage = nil
        do {
            var fetched = try await JKAnimeService.shared.fetchAnimeDetail(url: seriesURL)
            if let user = authStore.currentUser, let animeID = fetched.animeNumericID {
                let serverLiked = await JKAnimeService.shared.checkIsFavorite(animeID: animeID, token: user.apiToken)
                if serverLiked {
                    fetched.reaction.isLiked = true
                    likedStore.setLiked(true, detail: fetched)
                }
            }
            detail = fetched
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func toggleLike(_ currentDetail: AnimeDetail) async {
        isUpdatingLike = true
        likeNotice = nil

        let currentLiked = currentDetail.reaction.isLiked || likedStore.isLiked(seriesURL: currentDetail.seriesURL)
        let targetLiked = !currentLiked

        if let user = authStore.currentUser, let animeID = currentDetail.animeNumericID {
            do {
                try await JKAnimeService.shared.setFavorite(
                    liked: targetLiked,
                    detail: currentDetail,
                    animeID: animeID,
                    token: user.apiToken
                )
                detail?.reaction.isLiked = targetLiked
                likedStore.setLiked(targetLiked, detail: currentDetail)
                likeNotice = targetLiked ? "Añadido a Favoritos / Me gusta y sincronizado con jkanime.net." : "Quitado de Me gusta en jkanime.net."
            } catch {
                detail?.reaction.isLiked = targetLiked
                likedStore.setLiked(targetLiked, detail: currentDetail)
                likeNotice = error.localizedDescription
            }
        } else {
            detail?.reaction.isLiked = targetLiked
            likedStore.setLiked(targetLiked, detail: currentDetail)
            likeNotice = targetLiked
                ? "Guardado en Me gusta (inicia sesión en Cuenta para sincronizar con jkanime.net)."
                : "Quitado de Me gusta."
        }

        isUpdatingLike = false
    }
}

struct EpisodeResolverSheet: View {
    let episodeURL: URL
    let onOpenSeries: (URL) -> Void
    let onPlayEpisode: (URL) -> Void
    let onPlayStream: (ResolvedStream) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var info: EpisodeInfo?
    @State private var isLoading = true
    @State private var resolvingMirrorID: String?
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            if isLoading {
                VStack(spacing: 18) {
                    ProgressView().scaleEffect(1.4)
                    Text("Extrayendo servidores sin publicidad…")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let info {
                Text(info.episodeTitle)
                    .font(.title2.weight(.bold))

                if let seriesTitle = info.seriesTitle {
                    Text(seriesTitle)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 20) {
                    let playable = info.mirrors.filter { $0.provider.isNativelyPlayable }
                    if !playable.isEmpty {
                        Button {
                            Task { await autoPlay(info) }
                        } label: {
                            Label("Reproducir en 4K (Sin anuncios)", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(resolvingMirrorID != nil)
                    }

                    if let prevURL = info.prevEpisodeURL {
                        Button {
                            dismiss()
                            onPlayEpisode(prevURL)
                        } label: {
                            Label("Anterior", systemImage: "backward.fill")
                        }
                        .buttonStyle(.bordered)
                    }

                    if let nextURL = info.nextEpisodeURL {
                        Button {
                            dismiss()
                            onPlayEpisode(nextURL)
                        } label: {
                            Label("Siguiente", systemImage: "forward.fill")
                        }
                        .buttonStyle(.bordered)
                    }

                    if let seriesURL = info.seriesURL {
                        Button {
                            dismiss()
                            onOpenSeries(seriesURL)
                        } label: {
                            Label("Ficha", systemImage: "list.bullet")
                        }
                        .buttonStyle(.bordered)
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                }

                Text("Servidores compatibles (Apple TV)")
                    .font(.headline)
                    .padding(.top, 8)

                ScrollView {
                    VStack(spacing: 14) {
                        ForEach(info.mirrors.filter { $0.provider.isNativelyPlayable }) { mirror in
                            Button {
                                Task { await playMirror(mirror, info: info) }
                            } label: {
                                HStack {
                                    Label(mirror.label, systemImage: "play.tv")
                                    Spacer()
                                    if resolvingMirrorID == mirror.id {
                                        ProgressView()
                                    } else {
                                        Text(mirror.language)
                                            .font(.caption.weight(.bold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 4)
                                            .background(.white.opacity(0.15), in: Capsule())
                                    }
                                }
                                .padding(.horizontal, 24)
                                .padding(.vertical, 16)
                                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(resolvingMirrorID != nil)
                        }

                        if info.mirrors.filter({ $0.provider.isNativelyPlayable }).isEmpty {
                            Text("Este episodio no tiene espejos compatibles (Desu, Magi, VOE o MediaFire) disponibles.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else if let errorMessage {
                VStack(spacing: 18) {
                    Text(errorMessage)
                    Button("Reintentar") {
                        Task { await loadInfo() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(60)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task {
            await loadInfo()
        }
    }

    private func loadInfo() async {
        isLoading = true
        errorMessage = nil
        do {
            let fetched = try await JKAnimeService.shared.fetchEpisodeInfo(url: episodeURL)
            info = fetched
            isLoading = false
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    private func autoPlay(_ info: EpisodeInfo) async {
        resolvingMirrorID = "auto"
        errorMessage = nil
        do {
            let stream = try await JKAnimeService.shared.resolveBestPlayableStream(for: info, episodeURL: episodeURL)
            dismiss()
            onPlayStream(stream)
        } catch {
            errorMessage = error.localizedDescription
        }
        resolvingMirrorID = nil
    }

    private func playMirror(_ mirror: VideoMirror, info: EpisodeInfo) async {
        resolvingMirrorID = mirror.id
        errorMessage = nil
        do {
            let stream = try await JKAnimeService.shared.resolveStream(
                for: mirror,
                info: info,
                episodeURL: episodeURL
            )
            dismiss()
            onPlayStream(stream)
        } catch {
            errorMessage = "Error en \(mirror.provider.rawValue): \(error.localizedDescription)"
        }
        resolvingMirrorID = nil
    }
}
