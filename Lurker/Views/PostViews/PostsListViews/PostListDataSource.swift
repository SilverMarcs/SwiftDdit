//
//  PostListDataSource.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 12/07/2025.
//

import SwiftUI

@Observable class PostListDataSource {
    private(set) var posts: [Post] = []
    private(set) var isLoading = false
    /// The last full load got nothing back (offline, signed out feed returning 403, decode failure).
    private(set) var loadFailed = false
    @ObservationIgnored private(set) var after: String?
    var currentSort: SubListingSortOption
    var searchText = ""

    @ObservationIgnored private let feedType: PostFeedType
    /// Bumped by every load that replaces the list, so results from older loads are dropped.
    @ObservationIgnored private var loadGeneration = 0

    init(feedType: PostFeedType) {
        self.feedType = feedType
        self.currentSort = feedType.resolvedInitialSort()
    }
    
    func loadInitialPosts() async {
        posts = []
        searchText = ""  // Clear search when loading initial posts
        
        await reloadPosts()
    }
    
    func loadMorePosts() async {
        guard !isLoading && after != nil else { return }
        
        isLoading = true
        let generation = loadGeneration
        await fetchPosts(isRefresh: false, generation: generation)
        if generation == loadGeneration { isLoading = false }
    }
    
    func refreshPosts() async {
        await reloadPosts()
    }
    
    func searchPosts(_ query: String) async {
        guard feedType.supportsSearch else { return }
        
        searchText = query.trimmingCharacters(in: .whitespacesAndNewlines)
        posts = []
        after = nil
        
        await reloadPosts()
    }
    
    /// Starts a load that supersedes any in-flight one, even if a load is already running.
    private func reloadPosts() async {
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        let loaded = await fetchPosts(isRefresh: true, generation: generation)
        if generation == loadGeneration {
            isLoading = false
            loadFailed = !loaded
        }
    }
    
    /// Returns false when the request itself failed.
    @discardableResult
    private func fetchPosts(isRefresh: Bool, generation: Int) async -> Bool {
        let afterParam = isRefresh ? nil : after
        
        if !searchText.isEmpty {
            let subredditName = feedType.subreddit?.displayName
            let searchResults = await RedditAPI.searchPosts(searchText, subreddit: subredditName, limit: 20)
            guard let searchResults, generation == loadGeneration else { return searchResults != nil }
            
            withAnimation {
                posts = searchResults
            }
            // Search doesn't support pagination in the same way, so we reset after
            after = nil
        } else {
            // Regular mode: use normal post fetching
            let sortParam = feedType.canSort ? currentSort : .best
            
            let result = await RedditAPI.fetchPosts(
                for: feedType,
                sort: sortParam,
                after: afterParam,
                limit: 20
            )
            
            guard let (newPosts, newAfter) = result, generation == loadGeneration else { return result != nil }
            if isRefresh {
                withAnimation {
                    posts = newPosts
                }
            } else {
                let existingIDs = Set(posts.map { $0.id })
                let uniqueNewPosts = newPosts.filter { !existingIDs.contains($0.id) }
                withAnimation {
                    posts.append(contentsOf: uniqueNewPosts)
                }
            }
            after = newAfter
        }
        return true
    }
}
