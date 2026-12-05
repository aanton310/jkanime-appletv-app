import AVFoundation
import AVKit
import SwiftUI

struct JKPosterTile: View {
    let title: String
    let subtitle: String
    let imageURL: URL?
    let topBadge: String
    var secondaryBadge: String = ""

    private let width: CGFloat = 210
    private let height: CGFloat = 296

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
                            Color.white.opacity(0.08)
                            Image(systemName: "play.tv")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.84)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                HStack {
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
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text(title)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, alignment: .leading)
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

    private let width: CGFloat = 330
    private let height: CGFloat = 186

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
                            Color.white.opacity(0.08)
                            Image(systemName: "play.rectangle.fill")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.85)],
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
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.green)
                        }
                    }
                    Spacer()
                }
                .padding(12)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(episode.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(.primary)

                if !episode.timeLabel.isEmpty {
                    Text(episode.timeLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: width, alignment: .leading)
        }
    }
}

struct JKBusyOverlay: View {
    let message: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.76)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                ProgressView()
                    .scaleEffect(1.4)
                Text(message)
                    .font(.headline)
                    .foregroundStyle(.white)
            }
            .padding(40)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

struct JKVideoPlayerController: UIViewControllerRepresentable {
    let video: JKPlayableVideo

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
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

        item.externalMetadata = [titleMeta, descMeta]

        let player = AVPlayer(playerItem: item)
        vc.player = player
        vc.showsPlaybackControls = true
        player.play()
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: ()) {
        uiViewController.player?.pause()
        uiViewController.player = nil
    }
}

struct JKFullScreenPlayerView: View {
    let video: JKPlayableVideo

    var body: some View {
        JKVideoPlayerController(video: video)
            .ignoresSafeArea()
            .onAppear {
                JKHistoryStore.shared.recordPlayback(video)
            }
    }
}
