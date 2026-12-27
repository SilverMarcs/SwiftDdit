//
//  APIMeFetcher.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 16/06/2025.
//

import Foundation

extension RedditAPI {
    static func fetchInbox(after: String = "", limit: Int = 25) async -> ([Message]?, String?)? {
        var components = URLComponents(string: "\(Self.baseURL)/message/inbox.json")
        components?.queryItems = [
            URLQueryItem(name: "mark", value: "true"),
            URLQueryItem(name: "count", value: "0"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "show", value: "all"),
            URLQueryItem(name: "raw_json", value: "1")
        ]

        if !after.isEmpty {
            components?.queryItems?.append(URLQueryItem(name: "after", value: after))
        }

        guard let url = components?.url,
              let listing = await performAuthenticatedRequest(url: url, responseType: MessageListing.self) else { return nil }

        return (listing.data.children.map { $0.data }, listing.data.after)
    }

    /// Fetches every page of the user's subscriptions, decoding each page off the main actor.
    /// `onPage` receives each page as it arrives. Returns nil if any page fails.
    static func fetchUserSubreddits(onPage: ([Subreddit]) -> Void = { _ in }) async -> [Subreddit]? {
        var allSubreddits: [Subreddit] = []
        var after: String? = nil

        repeat {
            var urlString = "\(Self.baseURL)/subreddits/mine/subscriber.json?limit=100"
            if let afterToken = after {
                urlString += "&after=\(afterToken)"
            }

            guard let url = URL(string: urlString),
                  let page = await performAuthenticatedRequest(url: url, responseType: Listing<SubredditData>.self, transform: { response in
                      (subreddits: response.data.children.map { Subreddit(data: $0.data) }, after: response.data.after)
                  }) else {
                return nil
            }

            allSubreddits.append(contentsOf: page.subreddits)
            onPage(page.subreddits)

            after = page.after
        } while after != nil

        return allSubreddits
    }
}
