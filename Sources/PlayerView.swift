import AVFoundation
import AVKit
import SwiftUI

struct NativePlayerView: UIViewControllerRepresentable {
    let stream: ResolvedStream

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        let options: [String: Any] = stream.headers.isEmpty
            ? [:]
            : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
        let asset = AVURLAsset(url: stream.streamURL, options: options)
        let item = AVPlayerItem(asset: asset)

        let titleMeta = AVMutableMetadataItem()
        titleMeta.identifier = .commonIdentifierTitle
        titleMeta.value = stream.title as NSString
        titleMeta.extendedLanguageTag = "es"

        let subtitleMeta = AVMutableMetadataItem()
        subtitleMeta.identifier = .commonIdentifierDescription
        subtitleMeta.value = stream.subtitle as NSString
        subtitleMeta.extendedLanguageTag = "es"

        item.externalMetadata = [titleMeta, subtitleMeta]

        let player = AVPlayer(playerItem: item)
        controller.player = player
        controller.showsPlaybackControls = true
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: ()) {
        uiViewController.player?.pause()
        uiViewController.player = nil
    }
}

struct FullScreenPlayerContainer: View {
    let stream: ResolvedStream

    var body: some View {
        NativePlayerView(stream: stream)
            .ignoresSafeArea()
            .onAppear {
                WatchHistoryStore.shared.recordWatch(stream: stream)
            }
    }
}
