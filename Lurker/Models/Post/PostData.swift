//
//  PostData.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 16/06/2025.
//

import Foundation

/// The fields of a Reddit post (`t3`) that the app reads.
///
/// Reddit sends over a hundred keys per post. Only the ones the app uses are
/// declared, because one missing or retyped key in a declared non-optional
/// field fails the whole page. Identity and display fields stay required.
nonisolated struct PostData: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let author: String
    let subreddit: String
    let ups: Int
    let num_comments: Int
    let created: Double
    let permalink: String
    let name: String
    let url: String
    let domain: String
    let is_self: Bool
    let selftext: String
    let saved: Bool

    // Optional properties
    let thumbnail: String?
    let link_flair_text: String?
    let link_flair_text_color: String?
    let link_flair_background_color: String?
    let likes: Bool?
    let over_18: Bool?
    let is_gallery: Bool?

    // Crosspost/Repost support
    let crosspost_parent_list: [PostData]?

    // Subreddit details (when sr_detail=1)
    let sr_detail: SubredditDetail?
    
    // Media-related fields for high-quality images
    let preview: Preview?
    let media: Media?
    let gallery_data: GalleryData?
    let media_metadata: [String: MediaMetadataItem?]?
}

// MARK: - Preview Support for High-Quality Images

nonisolated struct PreviewImg: Codable, Hashable {
    let url: String?
    let width: Int?
    let height: Int?
}

nonisolated struct PreviewImgCollection: Codable, Hashable {
    let source: PreviewImg?
    let resolutions: [PreviewImg]?
    let variants: PreviewVariants?
}

/// Other encodings of an animated preview. A GIF post carries an `mp4` transcode.
nonisolated struct PreviewVariants: Codable, Hashable {
    let mp4: PreviewRenditions?
}

nonisolated struct PreviewRenditions: Codable, Hashable {
    let source: PreviewImg?
    let resolutions: [PreviewImg]?
}

nonisolated struct RedditVideoPreview: Codable, Hashable {
    let height: Double?
    let width: Double?
    let hls_url: String?
}

nonisolated struct Preview: Codable, Hashable {
    let images: [PreviewImgCollection]?
    let reddit_video_preview: RedditVideoPreview?
}

nonisolated struct Media: Codable, Hashable {
    let oembed: Oembed?
    let reddit_video: RedditVideo?
}

nonisolated struct Oembed: Codable, Hashable {
    let height: Int?
    let width: Int?
    let html: String?
    let thumbnail_url: String?
}

nonisolated struct RedditVideo: Codable, Hashable {
    let height: Double?
    let width: Double?
    let hls_url: String?
}

nonisolated struct GalleryData: Codable, Hashable {
    let items: [GalleryDataItem]?
}

nonisolated struct GalleryDataItem: Codable, Hashable {
    let media_id: String
}

nonisolated struct MediaMetadataItem: Codable, Hashable {
    let m: String?
    let p: [MediaMetadataItemSize]?
    let s: MediaMetadataItemSize?
}

nonisolated struct MediaMetadataItemSize: Codable, Hashable {
    let x: Int
    let y: Int
    let u: String?
}

// MARK: - Subreddit Detail Support

nonisolated struct SubredditDetail: Codable, Hashable {
    let name: String // Full name like "t5_12hozx"
    let display_name: String?
    let display_name_prefixed: String?
    let community_icon: String?
    let icon_img: String?
    let public_description: String?
    let subscribers: Int?
    let user_is_subscriber: Bool?
    let key_color: String?
    
    /// Extract the actual ID from the full name (e.g., "12hozx" from "t5_12hozx")
    var id: String {
        if name.hasPrefix("t5_") {
            return String(name.dropFirst(3)) // Remove "t5_" prefix
        }
        return name
    }
}
