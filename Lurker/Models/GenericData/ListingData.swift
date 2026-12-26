//
//  ListingResponse.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 17/06/2025.
//

import Foundation

// Generic Listing structures for Reddit API responses
nonisolated struct Listing<T: Codable>: Codable {
    let kind: String
    let data: ListingData<T>
}

nonisolated struct ListingData<T: Codable>: Codable {
    let after: String?
    let before: String?
    let children: [ListingChild<T>]
}

nonisolated struct ListingChild<T: Codable>: Codable {
    let kind: String
    let data: T
}

// Specific types for convenience
typealias PostListing = Listing<PostData>
typealias PostListingResponse = PostListing
typealias CommentListing = Listing<CommentData>
typealias SubredditListing = Listing<SubredditData>
typealias UserListing = Listing<UserData>
typealias MessageListing = Listing<Message>

extension Listing: Sendable where T: Sendable {}
extension ListingData: Sendable where T: Sendable {}
extension ListingChild: Sendable where T: Sendable {}
