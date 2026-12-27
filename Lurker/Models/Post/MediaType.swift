//
//  MediaType.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 16/06/2025.
//

import Foundation

nonisolated struct GalleryImage: Hashable, Identifiable {
    let url: String
    let dimensions: CGSize?
    /// A smaller rendition for a gallery's square thumbnails, when Reddit offers one.
    var thumbnailURL: String? = nil

    /// Pixels a thumbnail's shorter side needs: 80pt at 3x.
    static let thumbnailPixelSize = 240
    
    var id: String {
        return url
    }
    
    var urlObject: URL? {
        URL(string: url)
    }
    
    var aspectRatio: CGFloat? {
        guard let dimensions = dimensions,
              dimensions.width > 0,
              dimensions.height > 0 else { return nil }
        let ratio = dimensions.width / dimensions.height
        guard ratio.isFinite, ratio > 0 else { return nil }
        return ratio
    }

    /// Decode size for a square, aspect-filled thumbnail: the longer side once the
    /// shorter side covers ``thumbnailPixelSize``.
    var thumbnailTargetSize: Int {
        guard let aspectRatio else { return 1000 }
        let longToShort = max(aspectRatio, 1 / aspectRatio)
        return min(1000, Int((Double(Self.thumbnailPixelSize) * longToShort).rounded(.up)))
    }
}

nonisolated struct LinkMetadata: Hashable {
    let url: String
    let domain: String
    let thumbnailURL: String?
    
    init(url: String, domain: String, thumbnailURL: String? = nil) {
        self.url = url
        self.domain = domain
        self.thumbnailURL = thumbnailURL
    }
}

nonisolated indirect enum MediaType: Hashable, Sendable {
    case none
    case image(galleryImage: GalleryImage)
    case gallery(galleryImages: [GalleryImage])
    case video(videoURL: String, dimensions: CGSize?, thumbnailURL: String?)
    case youtube(videoID: String, galleryImage: GalleryImage)
    case link(metadata: LinkMetadata)
    case gif(galleryImage: GalleryImage)
    /// A GIF post played from Reddit's MP4 rendition of it.
    case gifVideo(videoURL: String, dimensions: CGSize, posterURL: String)
    case repost(originalPost: Post)
    
    var hasMedia: Bool {
        switch self {
        case .none: return false
        default: return true
        }
    }
    
    var firstMediaURL: String? {
        switch self {
        case .image(let galleryImage):
            return galleryImage.url
        case .gallery(let images):
            return images.first?.url
        case .video(_, _, let thumbnailURL):
            return thumbnailURL
        case .youtube(_, let galleryImage):
            return galleryImage.url
        case .gif(let galleryImage):
            return galleryImage.url
        case .gifVideo(_, _, let posterURL):
            return posterURL
        case .link(let metadata):
            return metadata.thumbnailURL
        case .none, .repost:
            return nil
        }
    }
}
