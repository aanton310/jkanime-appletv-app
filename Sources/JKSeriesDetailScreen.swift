import SwiftUI

struct JKSeriesDetailScreen: View {
    let seriesURL: URL
    let onPlayEpisode: (URL) -> Void

    @ObservedObject private var history = JKHistoryStore.shared
    @ObservedObject private var favorites = JKFavoritesStore.shared
    @ObservedObject private var savedStore = JKSavedStore.shared
    @ObservedObject private var session = JKSessionStore.shared

    @State private var detail: JKAnimeSeriesDetail?
    @State private var isLoading = true
    @State private var isUpdatingLike = false
    @State private var showSaveDialog = false
    @State private var likeBanner: String?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading {
                VStack(spacing: 16) {
                    ProgressView().scaleEffect(1.4)
                    Text("Cargando ficha del anime…")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                VStack(spacing: 18) {
                    Text(errorMessage)
                        .font(.headline)
                    Button("Reintentar") {
                        Task { await load() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let detail {
                ScrollView {
                    VStack(alignment: .leading, spacing: 40) {
                        headerSection(detail)
                        episodesSection(detail)
                    }
                    .padding(.horizontal, 60)
                    .padding(.vertical, 44)
                }
                .scrollClipDisabled()
            }
        }
        .background {
            ZStack {
                Color(red: 0.05, green: 0.07, blue: 0.12)
                if let posterURL = detail?.posterURL {
                    GeometryReader { geo in
                        AsyncImage(url: posterURL) { phase in
                            if case .success(let img) = phase {
                                img
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .clipped()
                                    .blur(radius: 56)
                                    .opacity(0.32)
                            }
                        }
                    }
                }
            }
            .ignoresSafeArea()
        }
        .task {
            if detail == nil {
                await load()
            }
        }
    }

    private func headerSection(_ detail: JKAnimeSeriesDetail) -> some View {
        let isLiked = detail.isLikedOnServer || favorites.isFavorite(detail.seriesURL)
        let currentSaveStatus = detail.savedStatusOnServer ?? savedStore.status(for: detail.seriesURL)

        return HStack(alignment: .top, spacing: 44) {
            AsyncImage(url: detail.posterURL) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFill()
                default:
                    Color.white.opacity(0.1)
                }
            }
            .frame(width: 300, height: 430)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(radius: 20)

            VStack(alignment: .leading, spacing: 16) {
                Text(detail.title)
                    .font(.largeTitle.weight(.bold))

                HStack(spacing: 12) {
                    if !detail.status.isEmpty { chip(detail.status) }
                    if !detail.type.isEmpty { chip(detail.type) }
                    if !detail.episodeCount.isEmpty { chip("\(detail.episodeCount) eps") }
                    if !detail.quality.isEmpty { chip(detail.quality) }
                    if !detail.score.isEmpty { chip("★ \(detail.score)") }
                    if !detail.studio.isEmpty { chip(detail.studio) }
                }
                .lineLimit(1)

                if !detail.genres.isEmpty {
                    Text(detail.genres.joined(separator: " · "))
                        .font(.callout.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(detail.synopsis)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(5)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 20) {
                    if let first = detail.episodes.last {
                        Button {
                            onPlayEpisode(first.episodeURL)
                        } label: {
                            Label("Empezar Ep. \(first.number)", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if let latest = detail.episodes.first, detail.episodes.count > 1 {
                        Button {
                            onPlayEpisode(latest.episodeURL)
                        } label: {
                            Label("Último Ep. \(latest.number)", systemImage: "bolt.fill")
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        showSaveDialog = true
                    } label: {
                        Label(
                            currentSaveStatus?.title ?? "Guardar",
                            systemImage: currentSaveStatus?.systemImage ?? "bookmark"
                        )
                    }
                    .buttonStyle(.bordered)
                    .tint(currentSaveStatus != nil ? Color.accentColor : .white)
                    .disabled(isUpdatingLike)

                    Button {
                        Task { await toggleFavorite(detail) }
                    } label: {
                        if isUpdatingLike {
                            ProgressView()
                        } else {
                            Label(
                                isLiked ? "Me gusta" : "Dar Me gusta",
                                systemImage: isLiked ? "heart.fill" : "heart"
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(isLiked ? .pink : .white)
                    .disabled(isUpdatingLike)
                }
                .padding(.top, 8)
                .confirmationDialog("Guardar en jkanime.net", isPresented: $showSaveDialog, titleVisibility: .visible) {
                    ForEach(JKSaveStatus.allCases) { status in
                        Button(status.title) {
                            Task { await updateSaveStatus(detail, status: status) }
                        }
                    }
                    if currentSaveStatus != nil {
                        Button("Quitar de Guardado", role: .destructive) {
                            Task { await updateSaveStatus(detail, status: nil) }
                        }
                    }
                    Button("Cancelar", role: .cancel) {}
                }

                if let likeBanner {
                    Text(likeBanner)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func episodesSection(_ detail: JKAnimeSeriesDetail) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Episodios (\(detail.episodes.count))")
                .font(.title2.weight(.bold))

            LazyVStack(spacing: 14) {
                ForEach(detail.episodes) { ep in
                    let watched = history.isWatched(ep.episodeURL)
                    Button {
                        onPlayEpisode(ep.episodeURL)
                    } label: {
                        HStack(spacing: 22) {
                            Text("EP \(ep.number)")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 110, alignment: .leading)

                            Text(ep.title)
                                .font(.headline)
                                .lineLimit(1)

                            Spacer()

                            Text("SUB")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(.white.opacity(0.14), in: Capsule())

                            Image(systemName: watched ? "checkmark.circle.fill" : "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(watched ? .green : .white)
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.card)
                }
            }
        }
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(.white.opacity(0.14), in: Capsule())
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            var fetched = try await JKNetworkClient.shared.fetchSeriesDetail(seriesURL: seriesURL)
            if session.isSignedIn, let animeID = fetched.animeID {
                if let remoteStatus = await JKNetworkClient.shared.checkSavedStatus(animeID: animeID) {
                    fetched.savedStatusOnServer = remoteStatus
                    savedStore.setStatus(remoteStatus, detail: fetched)
                    if remoteStatus == .favorito {
                        fetched.isLikedOnServer = true
                        favorites.setFavorite(true, detail: fetched)
                    }
                }
            }
            detail = fetched
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func updateSaveStatus(_ current: JKAnimeSeriesDetail, status: JKSaveStatus?) async {
        isUpdatingLike = true
        likeBanner = nil

        if session.isSignedIn, let animeID = current.animeID {
            do {
                try await JKNetworkClient.shared.saveAnimeStatus(status: status, detail: current, animeID: animeID)
                detail?.savedStatusOnServer = status
                savedStore.setStatus(status, detail: current)
                if status == .favorito {
                    detail?.isLikedOnServer = true
                    favorites.setFavorite(true, detail: current)
                } else if status == nil {
                    detail?.isLikedOnServer = false
                    favorites.setFavorite(false, detail: current)
                }
                likeBanner = status.map { "Guardado en «\($0.title)» y sincronizado con jkanime.net." }
                    ?? "Quitado de Guardado en jkanime.net."
            } catch {
                detail?.savedStatusOnServer = status
                savedStore.setStatus(status, detail: current)
                likeBanner = "Guardado localmente (\(error.localizedDescription))."
            }
        } else {
            detail?.savedStatusOnServer = status
            savedStore.setStatus(status, detail: current)
            if status == .favorito {
                detail?.isLikedOnServer = true
                favorites.setFavorite(true, detail: current)
            }
            likeBanner = status.map { "Guardado localmente en «\($0.title)» (inicia sesión en Cuenta para sincronizar)." }
                ?? "Quitado de Guardado."
        }

        isUpdatingLike = false
    }

    private func toggleFavorite(_ current: JKAnimeSeriesDetail) async {
        isUpdatingLike = true
        likeBanner = nil

        let currentLiked = current.isLikedOnServer || favorites.isFavorite(current.seriesURL)
        let targetStatus: JKSaveStatus? = currentLiked ? nil : .favorito

        if session.isSignedIn, let animeID = current.animeID {
            do {
                try await JKNetworkClient.shared.saveAnimeStatus(status: targetStatus, detail: current, animeID: animeID)
                detail?.isLikedOnServer = !currentLiked
                detail?.savedStatusOnServer = targetStatus
                favorites.setFavorite(!currentLiked, detail: current)
                savedStore.setStatus(targetStatus, detail: current)
                likeBanner = !currentLiked
                    ? "Guardado en Me gusta y sincronizado con jkanime.net."
                    : "Quitado de Me gusta en jkanime.net."
            } catch {
                detail?.isLikedOnServer = !currentLiked
                favorites.setFavorite(!currentLiked, detail: current)
                savedStore.setStatus(targetStatus, detail: current)
                likeBanner = "Guardado localmente (\(error.localizedDescription))."
            }
        } else {
            detail?.isLikedOnServer = !currentLiked
            favorites.setFavorite(!currentLiked, detail: current)
            savedStore.setStatus(targetStatus, detail: current)
            likeBanner = !currentLiked
                ? "Guardado en Me gusta (inicia sesión en Cuenta para sincronizar)."
                : "Quitado de Me gusta."
        }

        isUpdatingLike = false
    }
}

struct JKSourcePickerSheet: View {
    let episodeURL: URL
    let onOpenSeries: (URL) -> Void
    let onPlayEpisode: (URL) -> Void
    let onPlayVideo: (JKPlayableVideo) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var info: JKEpisodePlaybackInfo?
    @State private var isLoading = true
    @State private var resolvingID: String?
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if isLoading {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Extrayendo servidores sin publicidad…")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 140)
                } else if let info {
                    Text(info.episodeTitle)
                        .font(.title2.weight(.bold))

                    Text(info.seriesTitle)
                        .font(.headline)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 18) {
                        let nativeSources = info.sources.filter { $0.kind.supportsNativeTVPlayback }
                        if !nativeSources.isEmpty {
                            Button {
                                Task { await playAuto(info) }
                            } label: {
                                Label("Reproducir HD (Sin anuncios)", systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(resolvingID != nil)
                        }

                        if let prev = info.prevEpisodeURL {
                            Button {
                                dismiss()
                                onPlayEpisode(prev)
                            } label: {
                                Label("Anterior", systemImage: "backward.fill")
                            }
                            .buttonStyle(.bordered)
                        }

                        if let next = info.nextEpisodeURL {
                            Button {
                                dismiss()
                                onPlayEpisode(next)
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
                                Label("Ver serie", systemImage: "list.bullet")
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.callout)
                            .foregroundStyle(.red)
                    }

                    Text("Servidores compatibles con Apple TV")
                        .font(.headline)
                        .padding(.top, 10)

                    VStack(spacing: 14) {
                        ForEach(info.sources.filter { $0.kind.supportsNativeTVPlayback }) { source in
                            Button {
                                Task { await playSource(source, info: info) }
                            } label: {
                                HStack {
                                    Label(source.displayName, systemImage: "play.tv")
                                    Spacer()
                                    if resolvingID == source.id {
                                        ProgressView()
                                    } else {
                                        Text(source.sizeLabel.isEmpty ? source.kind.rawValue : source.sizeLabel)
                                            .font(.caption.weight(.bold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 4)
                                            .background(.white.opacity(0.15), in: Capsule())
                                    }
                                }
                                .padding(.horizontal, 24)
                                .padding(.vertical, 16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.card)
                            .disabled(resolvingID != nil)
                        }

                        if info.sources.filter({ $0.kind.supportsNativeTVPlayback }).isEmpty {
                            Text("No hay servidores compatibles (Desu, Magi, VOE o MediaFire) para este episodio.")
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if let errorMessage {
                    VStack(spacing: 16) {
                        Text(errorMessage)
                        Button("Reintentar") {
                            Task { await load() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 120)
                }
            }
            .padding(60)
        }
        .task {
            await load()
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            info = try await JKNetworkClient.shared.resolveEpisodeSources(episodeURL: episodeURL)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func playAuto(_ info: JKEpisodePlaybackInfo) async {
        resolvingID = "auto"
        errorMessage = nil
        do {
            let video = try await JKNetworkClient.shared.resolveBestPlayableVideo(info: info)
            dismiss()
            onPlayVideo(video)
        } catch {
            errorMessage = error.localizedDescription
        }
        resolvingID = nil
    }

    private func playSource(_ source: JKStreamSource, info: JKEpisodePlaybackInfo) async {
        resolvingID = source.id
        errorMessage = nil
        do {
            let video = try await JKNetworkClient.shared.extractPlayableVideo(source: source, info: info)
            dismiss()
            onPlayVideo(video)
        } catch {
            errorMessage = "Error en \(source.kind.rawValue): \(error.localizedDescription)"
        }
        resolvingID = nil
    }
}
