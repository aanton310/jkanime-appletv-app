import SwiftUI

struct AnimePosterCard: View {
    let card: AnimeCard
    var isLandscape: Bool = false
    var watched: Bool = false

    private var cardWidth: CGFloat { isLandscape ? 380 : 250 }
    private var cardHeight: CGFloat { isLandscape ? 214 : 350 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topLeading) {
                AsyncImage(url: card.imageURL) { phase in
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
                .frame(width: cardWidth, height: cardHeight)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.82)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                HStack {
                    if !card.badge.isEmpty {
                        badgePill(card.badge, color: Color.accentColor)
                    }
                    Spacer()
                    if !card.audioBadge.isEmpty {
                        badgePill(card.audioBadge, color: card.audioBadge.contains("LAT") ? .orange : .black.opacity(0.75))
                    }
                }
                .padding(12)

                VStack {
                    Spacer()
                    HStack {
                        if !card.episodeLabel.isEmpty {
                            Text(card.episodeLabel)
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        Spacer()
                        if watched {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.green)
                        }
                    }
                    .padding(12)
                }
            }
            .frame(width: cardWidth, height: cardHeight)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(card.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(2)
                    .foregroundStyle(.primary)

                if !card.timeAgo.isEmpty {
                    Text(card.timeAgo)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: cardWidth, alignment: .leading)
        }
    }

    private func badgePill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color, in: Capsule())
    }
}

struct LoadingOverlayView: View {
    let message: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.72)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                ProgressView()
                    .scaleEffect(1.5)
                Text(message)
                    .font(.headline)
                    .foregroundStyle(.white)
            }
            .padding(44)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}
