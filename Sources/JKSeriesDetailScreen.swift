import SwiftUI

struct JKSeriesDetailScreen: View {
    private enum JKDetailFocusTarget: Hashable {
        case resume
        case start
        case latest
        case save
        case like
        case synopsisToggle
    }

    let seriesURL: URL
    var isPlayerPresented: Bool = false
    let onPlayEpisode: (URL, [JKEpisodeEntry], Int?) -> Void

    @ObservedObject private var history = JKHistoryStore.shared
    @ObservedObject private var favorites = JKFavoritesStore.shared
    @ObservedObject private var savedStore = JKSavedStore.shared
    @ObservedObject private var session = JKSessionStore.shared

    @State private var detail: JKAnimeSeriesDetail?
    @State private var isLoading = true
    @State private var isLoadingMoreEpisodes = false
    @State private var isUpdatingLike = false
    @State private var showSaveDialog = false
    @State private var showFullSynopsis = false
    @State private var likeBanner: String?
    @State private var errorMessage: String?
    @FocusState private var focusedAction: JKDetailFocusTarget?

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
            } else if let errorMessage, detail == nil {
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
                    VStack(alignment: .leading, spacing: 42) {
                        headerSection(detail)
                        episodesSection(detail)
                    }
                    .padding(.horizontal, 60)
                    .padding(.top, 52)
                    .padding(.bottom, 72)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                JKAmbientBackground()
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
                                    .opacity(0.30)
                            }
                        }
                    }
                    LinearGradient(
                        colors: [.black.opacity(0.25), .black.opacity(0.75)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .ignoresSafeArea()
        }
        .task(id: seriesURL.absoluteString) {
            await load()
        }
        .onChange(of: isPlayerPresented) { _, presented in
            if !presented {
                restoreDefaultFocus()
            }
        }
        .onAppear {
            if detail != nil && !isPlayerPresented && focusedAction == nil {
                restoreDefaultFocus()
            }
        }
    }

    private func restoreDefaultFocus() {
        guard let detail else { return }
        let target: JKDetailFocusTarget = resumeEpisodeMatch(in: detail) != nil
            ? .resume
            : (detail.episodes.isEmpty ? .save : .start)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            if focusedAction == nil {
                focusedAction = target
            }
        }
    }

    private func resumeEpisodeMatch(in detail: JKAnimeSeriesDetail) -> (index: Int, episode: JKEpisodeEntry)? {
        let seriesKey = JKHistoryStore.normalize(detail.seriesURL)
        if let entry = history.entries.first(where: { $0.seriesURL.map { JKHistoryStore.normalize($0) == seriesKey } ?? false }) {
            let epKey = JKHistoryStore.normalize(entry.episodeURL)
            if let idx = detail.episodes.firstIndex(where: { JKHistoryStore.normalize($0.episodeURL) == epKey }) {
                return (idx, detail.episodes[idx])
            }
        }
        if let idx = detail.episodes.firstIndex(where: { history.isWatched($0.episodeURL) }) {
            return (idx, detail.episodes[idx])
        }
        return nil
    }

    private func headerSection(_ detail: JKAnimeSeriesDetail) -> some View {
        let isLiked = detail.isLikedOnServer || favorites.isFavorite(detail.seriesURL)
        let currentSaveStatus = detail.savedStatusOnServer ?? savedStore.status(for: detail.seriesURL)

        return HStack(alignment: .top, spacing: 46) {
            AsyncImage(url: detail.posterURL) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFill()
                default:
                    Color.white.opacity(0.1)
                }
            }
            .frame(width: 310, height: 446)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(.white.opacity(0.2), lineWidth: 1)
            )
            .shadow(radius: 24)

            VStack(alignment: .leading, spacing: 18) {
                Text(detail.title)
                    .font(.largeTitle.weight(.bold))

                HStack(spacing: 10) {
                    if !detail.status.isEmpty { chip(detail.status, highlight: true) }
                    if !detail.type.isEmpty { chip(detail.type) }
                    if !detail.episodeCount.isEmpty {
                        let epLabel = !detail.remainingEpisodePages.isEmpty ? "\(detail.episodes.count)+ eps" : "\(detail.episodeCount) eps"
                        chip(epLabel)
                    }
                    if !detail.quality.isEmpty { chip(detail.quality) }
                    if !detail.score.isEmpty { chip("★ \(detail.score)", starGold: true) }
                    if !detail.studio.isEmpty { chip(detail.studio) }
                }
                .lineLimit(1)

                if !detail.genres.isEmpty {
                    Text(detail.genres.joined(separator: " · "))
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(detail.synopsis)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(showFullSynopsis ? nil : 7)
                        .fixedSize(horizontal: false, vertical: true)

                    if detail.synopsis.count > 260 {
                        Button(showFullSynopsis ? "Mostrar menos" : "Leer sinopsis completa") {
                            showFullSynopsis.toggle()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.white.opacity(0.16))
                        .focused($focusedAction, equals: .synopsisToggle)
                    }
                }

                HStack(spacing: 18) {
                    if let resume = resumeEpisodeMatch(in: detail) {
                        Button {
                            onPlayEpisode(resume.episode.episodeURL, detail.episodes, resume.index)
                        } label: {
                            Label("Continuar Ep. \(resume.episode.number)", systemImage: "play.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .focused($focusedAction, equals: .resume)
                    }

                    if let first = detail.episodes.last {
                        Button {
                            onPlayEpisode(first.episodeURL, detail.episodes, detail.episodes.count - 1)
                        } label: {
                            Label("Empezar Ep. \(first.number)", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(resumeEpisodeMatch(in: detail) == nil ? Color.accentColor : Color.white.opacity(0.18))
                        .focused($focusedAction, equals: .start)
                    }

                    if let latest = detail.episodes.first, detail.episodes.count > 1 {
                        Button {
                            onPlayEpisode(latest.episodeURL, detail.episodes, 0)
                        } label: {
                            Label("Último Ep. \(latest.number)", systemImage: "bolt.fill")
                        }
                        .buttonStyle(.bordered)
                        .focused($focusedAction, equals: .latest)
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
                    .focused($focusedAction, equals: .save)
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
                    .focused($focusedAction, equals: .like)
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
        .focusSection()
    }

    private func episodesSection(_ detail: JKAnimeSeriesDetail) -> some View {
        let remainingPages = detail.remainingEpisodePages

        return VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Episodios (\(detail.episodes.count))")
                    .font(.title2.weight(.bold))

                Spacer()

                if !remainingPages.isEmpty {
                    Button {
                        Task { await loadMoreEpisodes(detail) }
                    } label: {
                        if isLoadingMoreEpisodes {
                            ProgressView()
                        } else {
                            Label("Cargar episodios anteriores (\(remainingPages.count) pág.)", systemImage: "arrow.down.circle.fill")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoadingMoreEpisodes)
                }
            }
            .focusSection()

            LazyVStack(spacing: 14) {
                ForEach(Array(detail.episodes.enumerated()), id: \.element.id) { index, ep in
                    let watched = history.isWatched(ep.episodeURL)
                    Button {
                        onPlayEpisode(ep.episodeURL, detail.episodes, index)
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

                            if watched {
                                Text("Visto")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.green)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(.green.opacity(0.16), in: Capsule())
                            }

                            Text("HD")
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

    private func chip(_ text: String, highlight: Bool = false, starGold: Bool = false) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .foregroundStyle(starGold ? .yellow : .white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(
                highlight ? Color.accentColor.opacity(0.85) : Color.white.opacity(0.14),
                in: Capsule()
            )
    }

    private func load() async {
        isLoading = true
        showFullSynopsis = false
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
            isLoading = false
            focusedAction = fetched.episodes.isEmpty ? .save : .start
        } catch {
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    private func loadMoreEpisodes(_ current: JKAnimeSeriesDetail) async {
        guard !isLoadingMoreEpisodes,
              let animeID = current.animeID else { return }
        let pagesToFetch = Array(current.remainingEpisodePages.prefix(8))
        guard !pagesToFetch.isEmpty else { return }

        isLoadingMoreEpisodes = true
        let batch = await JKNetworkClient.shared.fetchEpisodeBatch(
            animeID: animeID,
            slug: current.slug,
            pages: pagesToFetch,
            refererURL: current.seriesURL
        )
        detail?.episodes = JKNetworkClient.shared.mergeEpisodes(detail?.episodes ?? current.episodes, with: batch.episodes)
        detail?.loadedEpisodePages.formUnion(batch.loadedPages)
        // Mark attempted pages so missing empty pages do not loop endlessly
        detail?.loadedEpisodePages.formUnion(pagesToFetch)
        isLoadingMoreEpisodes = false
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
        let newLiked = !currentLiked
        // Preserve any existing Guardado status (Mirando/Visto/Por ver/Guardado) instead of overwriting/deleting it
        let existingSaved = savedStore.status(for: current.seriesURL)
        let serverTargetStatus: JKSaveStatus? = newLiked
            ? (existingSaved ?? .favorito)
            : (existingSaved == .favorito ? nil : existingSaved)

        favorites.setFavorite(newLiked, detail: current)
        detail?.isLikedOnServer = newLiked

        if existingSaved == nil && newLiked {
            savedStore.setStatus(.favorito, detail: current)
            detail?.savedStatusOnServer = .favorito
        } else if !newLiked && existingSaved == .favorito {
            savedStore.setStatus(nil, detail: current)
            detail?.savedStatusOnServer = nil
        }

        if session.isSignedIn, let animeID = current.animeID {
            do {
                try await JKNetworkClient.shared.saveAnimeStatus(status: serverTargetStatus, detail: current, animeID: animeID)
                likeBanner = newLiked
                    ? "Guardado en Me gusta y sincronizado con jkanime.net."
                    : "Quitado de Me gusta."
            } catch {
                likeBanner = "Me gusta actualizado localmente (\(error.localizedDescription))."
            }
        } else {
            likeBanner = newLiked
                ? "Guardado en Me gusta (inicia sesión en Cuenta para sincronizar)."
                : "Quitado de Me gusta."
        }

        isUpdatingLike = false
    }
}

struct JKSourcePickerSheet: View {
    let episodeURL: URL
    let initialError: String?
    let onOpenSeries: (URL) -> Void
    let onPlayEpisode: (URL) -> Void
    let onPlayVideo: (JKPlayableVideo) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var info: JKEpisodePlaybackInfo?
    @State private var isLoading = true
    @State private var resolvingID: String?
    @State private var errorMessage: String?

    init(
        episodeURL: URL,
        initialError: String? = nil,
        onOpenSeries: @escaping (URL) -> Void,
        onPlayEpisode: @escaping (URL) -> Void,
        onPlayVideo: @escaping (JKPlayableVideo) -> Void
    ) {
        self.episodeURL = episodeURL
        self.initialError = initialError
        self.onOpenSeries = onOpenSeries
        self.onPlayEpisode = onPlayEpisode
        self.onPlayVideo = onPlayVideo
        _errorMessage = State(initialValue: initialError)
    }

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
                    HStack(spacing: 22) {
                        AsyncImage(url: info.thumbnailURL) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            } else {
                                Color.white.opacity(0.08)
                            }
                        }
                        .frame(width: 176, height: 100)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        VStack(alignment: .leading, spacing: 6) {
                            Text(info.episodeTitle)
                                .font(.title2.weight(.bold))
                            Text(info.seriesTitle)
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 18) {
                        let nativeSources = info.sources.filter { $0.kind.supportsNativeTVPlayback }
                        if !nativeSources.isEmpty {
                            Button {
                                Task { await playAuto(info) }
                            } label: {
                                if resolvingID == "auto" {
                                    ProgressView()
                                } else {
                                    Label("Reproducir HD (Sin anuncios)", systemImage: "play.fill")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(resolvingID != nil)
                        }

                        if let prev = info.prevEpisodeURL {
                            Button {
                                dismissAndRun { onPlayEpisode(prev) }
                            } label: {
                                Label("Anterior", systemImage: "backward.fill")
                            }
                            .buttonStyle(.bordered)
                            .disabled(resolvingID != nil)
                        }

                        if let next = info.nextEpisodeURL {
                            Button {
                                dismissAndRun { onPlayEpisode(next) }
                            } label: {
                                Label("Siguiente", systemImage: "forward.fill")
                            }
                            .buttonStyle(.bordered)
                            .disabled(resolvingID != nil)
                        }

                        if let seriesURL = info.seriesURL {
                            Button {
                                dismissAndRun { onOpenSeries(seriesURL) }
                            } label: {
                                Label("Ver serie", systemImage: "list.bullet")
                            }
                            .buttonStyle(.bordered)
                            .disabled(resolvingID != nil)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.callout)
                            .foregroundStyle(.red)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                                    if source.kind == .desu || source.kind == .magi || source.kind == .savefiles {
                                        Text("Recomendado")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.green)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(.green.opacity(0.18), in: Capsule())
                                    }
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
                            Text("No hay servidores compatibles (Desu, Magi, SaveFiles, MediaFire o VOE) para este episodio.")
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

    private func dismissAndRun(_ action: @escaping @MainActor () -> Void) {
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            action()
        }
    }

    private func load() async {
        isLoading = true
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
