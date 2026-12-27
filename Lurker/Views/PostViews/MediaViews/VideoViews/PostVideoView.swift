import SwiftUI
import SwiftMediaViewer

struct PostVideoView: View {
    @AppStorage("autoplay") var autoplay: Bool = true
    @AppStorage("muteOnPlay") var muteOnPlay: Bool = true
    
    let videoURL: String
    let dimensions: CGSize?
    let thumbnailURL: String?
    /// Whether a tap on the playing video opens the fullscreen viewer.
    var opensViewer = true
    
    @State private var showVideo = false
    /// Whether most of the poster is on screen, which starts autoplay.
    @State private var isMostlyVisible = false
    /// Set once the poster has stayed mostly visible for `autoplayDelay`.
    /// SMVVideo creates its player, which starts buffering, as soon as it appears.
    @State private var loadsPlayer = false

    /// How long autoplay waits with the row on screen, so rows that are only
    /// prefetched or scrolled past never load the video.
    private static let autoplayDelay = Duration.milliseconds(300)

    private static func safeAspectRatio(from dimensions: CGSize?) -> CGFloat {
        guard let d = dimensions, d.width > 0, d.height > 0 else { return 16.0 / 9.0 }
        let ratio = d.width / d.height
        return ratio.isFinite && ratio > 0 ? ratio : 16.0 / 9.0
    }

    var body: some View {
        Group {
            if showVideo || (autoplay && loadsPlayer) {
                SMVVideo(
                    videoURL: videoURL,
                    autoplay: true,
                    // The wait already happened before the player was created.
                    autoplayDelay: .zero,
                    muteOnPlay: muteOnPlay,
                    viewer: .custom(itemID: videoURL)
                )
                .background { poster }
                .overlay {
                    if !opensViewer {
                        // Takes the tap before the video's viewer button can.
                        Color.clear
                            .contentShape(.rect)
                            .onTapGesture {}
                    }
                }
                .id(videoURL)
            } else if autoplay {
                Color.clear
                    .background { poster }
                    .contentShape(.rect)
                    .onTapGesture { showVideo = true }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Play video")
                    .onScrollVisibilityChange(threshold: 0.6) { isMostlyVisible = $0 }
                    .task(id: isMostlyVisible) {
                        guard isMostlyVisible else { return }
                        try? await Task.sleep(for: Self.autoplayDelay)
                        guard !Task.isCancelled else { return }
                        loadsPlayer = true
                    }
            } else {
                Button(action: {
                    showVideo = true
                }) {
                    CachedAsyncImage(url: URL(string: thumbnailURL ?? ""), targetSize: 1000)
                        .overlay(
                            Image(systemName: "play.fill")
                                .imageScale(.large)
                                .padding()
                                .background(.black.opacity(0.5), in: .circle)
                                .foregroundStyle(.white)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play video")
            }
        }
        .clipShape(.rect(cornerRadius: 12))
        .aspectRatio(Self.safeAspectRatio(from: dimensions), contentMode: .fit)
        // Portrait videos use their full height on iPhone; this only stops a
        // tall video from outgrowing a wide iPad column, and centers it there.
        .frame(maxHeight: 720)
        .frame(maxWidth: .infinity)
    }

    /// The poster is drawn here rather than by SMVVideo, to keep it at feed-image resolution.
    private var poster: some View {
        CachedAsyncImage(url: URL(string: thumbnailURL ?? ""), targetSize: 1000) {
            Color.black
        }
    }
}
