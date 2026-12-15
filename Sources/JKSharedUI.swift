import AVFoundation
import AVKit
import SwiftUI

struct JKAmbientBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.035, green: 0.050, blue: 0.105),
                    Color(red: 0.055, green: 0.085, blue: 0.175),
                    Color(red: 0.030, green: 0.042, blue: 0.088)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [
                    Color.accentColor.opacity(0.16),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 40,
                endRadius: 920
            )
        }
        .ignoresSafeArea()
    }
}

struct JKSectionHeader: View {
    let title: String
    let subtitle: String?
    let systemImage: String

    init(title: String, subtitle: String? = nil, systemImage: String) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.accentColor)

            Text(title)
                .font(.title3.weight(.bold))

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.08), in: Capsule())
            }

            Spacer()
        }
        .padding(.horizontal, 60)
    }
}

struct JKPosterTile: View {
    let title: String
    let subtitle: String
    let imageURL: URL?
    let topBadge: String
    var secondaryBadge: String = ""

    private let width: CGFloat = 220
    private let height: CGFloat = 314

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                AsyncImage(url: imageURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        ZStack {
                            LinearGradient(
                                colors: [Color.white.opacity(0.08), Color.white.opacity(0.03)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            Image(systemName: "play.tv")
                                .font(.title)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                LinearGradient(
                    colors: [
                        .black.opacity(0.28),
                        .clear,
                        .black.opacity(0.88)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                HStack(spacing: 6) {
                    if !topBadge.isEmpty {
                        pill(topBadge, color: Color.accentColor)
                    }
                    Spacer()
                    if !secondaryBadge.isEmpty {
                        pill(secondaryBadge, color: .orange)
                    }
                }
                .padding(10)

                if !subtitle.isEmpty {
                    VStack {
                        Spacer()
                        HStack {
                            Text(subtitle)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(.ultraThinMaterial, in: Capsule())
                            Spacer()
                        }
                        .padding(10)
                    }
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 1)
            )

            Text(title)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, height: 50, alignment: .topLeading)
                .foregroundStyle(.primary)
        }
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color, in: Capsule())
    }
}

struct JKEpisodeTile: View {
    let episode: JKEpisodeCard
    let watched: Bool

    private let width: CGFloat = 340
    private let height: CGFloat = 192

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                AsyncImage(url: episode.thumbnailURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        ZStack {
                            LinearGradient(
                                colors: [Color.white.opacity(0.08), Color.white.opacity(0.03)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            Image(systemName: "play.rectangle.fill")
                                .font(.title)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.86)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack {
                    HStack {
                        if !episode.episodeNumber.isEmpty {
                            Text("Ep. \(episode.episodeNumber)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.accentColor, in: Capsule())
                        }
                        Spacer()
                        if watched {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle.fill")
                                Text("Visto")
                            }
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(.green.opacity(0.85), in: Capsule())
                        }
                    }
                    Spacer()
                }
                .padding(12)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(episode.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(.primary)

                Text(episode.timeLabel.isEmpty ? "Episodio HD" : episode.timeLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: width, alignment: .leading)
        }
    }
}

struct JKBusyOverlay: View {
    let message: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.78)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                ProgressView()
                    .scaleEffect(1.4)
                Text(message)
                    .font(.headline)
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 34)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.white.opacity(0.16), lineWidth: 1)
            )
        }
    }
}

struct JKVideoPlayerController: UIViewControllerRepresentable {
    let video: JKPlayableVideo
    let episodes: [JKEpisodeEntry]
    let currentIndex: Int?
    let onPlaybackReady: () -> Void
    let onPlaybackFailed: (String) -> Void
    let onLoadingNextChanged: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            video: video,
            episodes: episodes,
            currentIndex: currentIndex,
            onPlaybackReady: onPlaybackReady,
            onPlaybackFailed: onPlaybackFailed,
            onLoadingNextChanged: onLoadingNextChanged
        )
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.showsPlaybackControls = true
        context.coordinator.attach(to: vc)
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        context.coordinator.updateTransportMenu(on: uiViewController)
    }

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.invalidate()
        uiViewController.player?.pause()
        uiViewController.player = nil
    }

    final class Coordinator {
        private var currentVideo: JKPlayableVideo
        private let episodes: [JKEpisodeEntry]
        private var currentIndex: Int?
        private let onPlaybackReady: () -> Void
        private let onPlaybackFailed: (String) -> Void
        private let onLoadingNextChanged: (Bool) -> Void

        private weak var playerViewController: AVPlayerViewController?
        private var player: AVPlayer?
        private var statusObserver: NSKeyValueObservation?
        private var failedObserver: NSObjectProtocol?
        private var endObserver: NSObjectProtocol?
        private var didReportReady = false
        private var didReportFailure = false
        private var isAdvancing = false

        init(
            video: JKPlayableVideo,
            episodes: [JKEpisodeEntry],
            currentIndex: Int?,
            onPlaybackReady: @escaping () -> Void,
            onPlaybackFailed: @escaping (String) -> Void,
            onLoadingNextChanged: @escaping (Bool) -> Void
        ) {
            self.currentVideo = video
            self.episodes = episodes
            self.currentIndex = currentIndex
            self.onPlaybackReady = onPlaybackReady
            self.onPlaybackFailed = onPlaybackFailed
            self.onLoadingNextChanged = onLoadingNextChanged
            if self.currentIndex == nil, !episodes.isEmpty {
                let targetKey = JKHistoryStore.normalize(video.episodeURL)
                self.currentIndex = episodes.firstIndex { JKHistoryStore.normalize($0.episodeURL) == targetKey }
            }
        }

        func attach(to controller: AVPlayerViewController) {
            self.playerViewController = controller
            let item = makePlayerItem(for: currentVideo)
            let avPlayer = AVPlayer(playerItem: item)
            self.player = avPlayer
            controller.player = avPlayer
            observe(item: item)
            updateTransportMenu(on: controller)
            avPlayer.play()
        }

        private func makePlayerItem(for video: JKPlayableVideo) -> AVPlayerItem {
            let options: [String: Any] = video.headers.isEmpty
                ? [:]
                : ["AVURLAssetHTTPHeaderFieldsKey": video.headers]
            let asset = AVURLAsset(url: video.streamURL, options: options)
            let item = AVPlayerItem(asset: asset)

            let titleMeta = AVMutableMetadataItem()
            titleMeta.identifier = .commonIdentifierTitle
            titleMeta.value = video.episodeTitle as NSString
            titleMeta.extendedLanguageTag = "es"

            let descMeta = AVMutableMetadataItem()
            descMeta.identifier = .commonIdentifierDescription
            descMeta.value = "\(video.seriesTitle) · \(video.serverLabel)" as NSString
            descMeta.extendedLanguageTag = "es"

            let subMeta = AVMutableMetadataItem()
            subMeta.identifier = .iTunesMetadataTrackSubTitle
            subMeta.value = video.seriesTitle as NSString
            subMeta.extendedLanguageTag = "es"

            item.externalMetadata = [titleMeta, descMeta, subMeta]
            return item
        }

        private func nextEpisodeTarget() -> (url: URL, subtitle: String, nextIndex: Int?)? {
            if let idx = currentIndex {
                let nextIdx = idx - 1
                if nextIdx >= 0, episodes.indices.contains(nextIdx) {
                    let ep = episodes[nextIdx]
                    return (ep.episodeURL, "Ep. \(ep.number)", nextIdx)
                }
            }
            if !episodes.isEmpty {
                let currentKey = JKHistoryStore.normalize(currentVideo.episodeURL)
                if let idx = episodes.firstIndex(where: { JKHistoryStore.normalize($0.episodeURL) == currentKey }) {
                    let nextIdx = idx - 1
                    if nextIdx >= 0, episodes.indices.contains(nextIdx) {
                        let ep = episodes[nextIdx]
                        return (ep.episodeURL, "Ep. \(ep.number)", nextIdx)
                    }
                }
            }
            if let fallbackURL = currentVideo.nextEpisodeURL {
                return (fallbackURL, "Siguiente capítulo", nil)
            }
            return nil
        }

        func updateTransportMenu(on controller: AVPlayerViewController) {
            if let next = nextEpisodeTarget() {
                let action = UIAction(
                    title: "Siguiente Episodio",
                    subtitle: next.subtitle,
                    image: UIImage(systemName: "forward.end.fill")
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        await self?.advanceToNextEpisode()
                    }
                }
                controller.transportBarCustomMenuItems = [action]
            } else {
                controller.transportBarCustomMenuItems = []
            }
        }

        @MainActor
        private func advanceToNextEpisode() async {
            guard !isAdvancing, let target = nextEpisodeTarget() else { return }
            isAdvancing = true
            onLoadingNextChanged(true)
            defer {
                isAdvancing = false
                onLoadingNextChanged(false)
            }

            do {
                let info = try await JKNetworkClient.shared.resolveEpisodeSources(episodeURL: target.url)
                let nextVideo = try await JKNetworkClient.shared.resolveBestPlayableVideo(info: info)

                currentVideo = nextVideo
                if let resolvedIdx = target.nextIndex {
                    currentIndex = resolvedIdx
                } else {
                    let key = JKHistoryStore.normalize(nextVideo.episodeURL)
                    currentIndex = episodes.firstIndex { JKHistoryStore.normalize($0.episodeURL) == key }
                }

                let nextItem = makePlayerItem(for: nextVideo)
                invalidateObservers()
                observe(item: nextItem)
                player?.replaceCurrentItem(with: nextItem)
                player?.play()

                if let vc = playerViewController {
                    updateTransportMenu(on: vc)
                }
                JKHistoryStore.shared.recordPlayback(nextVideo)
            } catch {
                onPlaybackFailed("No se pudo cargar el siguiente episodio: \(error.localizedDescription)")
            }
        }

        func observe(item: AVPlayerItem) {
            didReportReady = false
            didReportFailure = false
            statusObserver = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
                guard let self else { return }
                switch observedItem.status {
                case .readyToPlay:
                    guard !self.didReportReady else { return }
                    self.didReportReady = true
                    DispatchQueue.main.async {
                        self.onPlaybackReady()
                    }
                case .failed:
                    self.emitFailure(for: observedItem)
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }

            failedObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemFailedToPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self, weak item] notification in
                guard let self, let item else { return }
                let nsError = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
                self.emitFailure(for: item, fallbackError: nsError)
            }

            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.advanceToNextEpisode()
                }
            }
        }

        private func emitFailure(for item: AVPlayerItem, fallbackError: NSError? = nil) {
            guard !didReportFailure else { return }
            didReportFailure = true
            let rawError = (item.error as NSError?) ?? fallbackError
            let lastLog = item.errorLog()?.events.last
            let message: String
            if let lastLog {
                message = "El reproductor no pudo cargar el episodio (código \(lastLog.errorStatusCode): \(lastLog.errorComment ?? rawError?.localizedDescription ?? "error de flujo"))."
            } else if let rawError {
                message = "El reproductor no pudo cargar el episodio: \(rawError.localizedDescription)"
            } else {
                message = "El servidor devolvió un flujo que Apple TV no pudo reproducir."
            }
            DispatchQueue.main.async {
                self.onPlaybackFailed(message)
            }
        }

        private func invalidateObservers() {
            statusObserver?.invalidate()
            statusObserver = nil
            if let failedObserver {
                NotificationCenter.default.removeObserver(failedObserver)
                self.failedObserver = nil
            }
            if let endObserver {
                NotificationCenter.default.removeObserver(endObserver)
                self.endObserver = nil
            }
        }

        func invalidate() {
            invalidateObservers()
        }

        deinit {
            invalidate()
        }
    }
}

struct JKFullScreenPlayerView: View {
    let video: JKPlayableVideo
    var episodes: [JKEpisodeEntry] = []
    var currentIndex: Int? = nil
    let onPlaybackFailed: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isLoadingNext = false

    var body: some View {
        ZStack {
            JKVideoPlayerController(
                video: video,
                episodes: episodes,
                currentIndex: currentIndex,
                onPlaybackReady: {
                    JKHistoryStore.shared.recordPlayback(video)
                },
                onPlaybackFailed: { message in
                    onPlaybackFailed(message)
                },
                onLoadingNextChanged: { loading in
                    isLoadingNext = loading
                }
            )
            .ignoresSafeArea()

            if isLoadingNext {
                JKBusyOverlay(message: "Cargando siguiente episodio…")
            }
        }
        .onExitCommand {
            dismiss()
        }
    }
}
