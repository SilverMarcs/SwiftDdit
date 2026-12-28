//
//  PostDetailDataSource.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 12/07/2025.
//

import Foundation
import SwiftUI

/// Manages data loading for post detail and comments
@Observable class PostDetailDataSource {
    private(set) var post: Post?
    private(set) var allComments: [Comment] = []
    private(set) var visibleComments: [Comment] = []
    private(set) var collapsedCommentIds: Set<String> = []
    private(set) var isLoading = true
    /// Set when Reddit rejects a reply; the view shows an alert and clears it.
    var replyFailed = false
    /// Reddit held back part of the thread; the view offers to open the rest on reddit.com.
    private(set) var hasUnloadedComments = false
    var sortOption: CommentSortOption = .confidence
    /// Comment to scroll to once comments load. The view scrolls to it and clears it.
    /// Not a bound ScrollPosition: scrolling writes that every frame and re-runs the whole view body.
    var pendingScrollTarget: Comment.ID?
    
    @ObservationIgnored private let postNavigation: PostNavigation
    @ObservationIgnored private var hadInitialPost: Bool
    /// Bumped by every comment load, so a slower older load (e.g. a previous sort) can't overwrite a newer one.
    @ObservationIgnored private var loadGeneration = 0
    
    init(post: Post) {
        self.postNavigation = PostNavigation(from: post)
        self.post = post
        self.hadInitialPost = true
    }
    
    init(postNavigation: PostNavigation) {
        self.postNavigation = postNavigation
        self.hadInitialPost = false
    }
    
    func loadComments(resetPost: Bool = false) async {
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        
        defer {
            if generation == loadGeneration { isLoading = false }
        }
        
        // Determine which subreddit and post ID to use
        let subredditName: String
        let postId: String
        
        if let post = post {
            // Use existing post data
            subredditName = post.subreddit.displayName
            postId = post.id
        } else if let navSubreddit = postNavigation.subreddit {
            // Use navigation data
            subredditName = navSubreddit
            postId = postNavigation.postId
        } else {
            // Can't proceed without subreddit info
            return
        }
        
        if let result = await RedditAPI.fetchPostWithComments(
            subreddit: subredditName,
            postID: postId,
            sort: sortOption
        ) {
            guard generation == loadGeneration else { return }
            
            let (fetchedPost, fetchedComments, hasMore) = result
            hasUnloadedComments = hasMore
            
            // Only update post if we didn't have one initially
            if let fetchedPost = fetchedPost {
                if resetPost || !hadInitialPost {
                    post = fetchedPost
                }
            }
            withAnimation {
                allComments = fetchedComments
                updateVisibleComments()
            } completion: {
                if let commentId = self.postNavigation.commentId {
                    Task {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        self.pendingScrollTarget = commentId
                    }
                }
            }
        }
    }
    
    func toggleCommentCollapse(_ commentId: String) {
        if collapsedCommentIds.contains(commentId) {
            collapsedCommentIds.remove(commentId)
        } else {
            collapsedCommentIds.insert(commentId)
        }
        
        updateVisibleComments()
    }
    
    func addOptimisticComment(text: String, parentId: String) {
        let fakeId = "temp_\(UUID().uuidString)"
        
        // Find the parent comment in visibleComments to get its depth
        guard let parentIndex = visibleComments.firstIndex(where: { $0.id == parentId }) else { return }
        
        let parentComment = visibleComments[parentIndex]
        
        // Create optimistic flat comment
        let optimisticComment = Comment(
            id: fakeId,
            author: CredentialsManager.shared.credential?.userName ?? "You",
            body: text,
            depth: parentComment.depth + 1,
            parentID: "t1_\(parentId)"
        )
        
        // Insert the new comment right after the parent comment
        visibleComments.insert(optimisticComment, at: parentIndex + 1)
        allComments.insert(optimisticComment, at: allComments.firstIndex(where: { $0.id == parentId })! + 1)
        
        sendReply(optimisticComment, text: text, parentFullname: "t1_\(parentId)")
    }
    
    func addOptimisticTopLevelComment(text: String, postId: String) {
        let fakeId = "temp_\(UUID().uuidString)"
        
        // Create optimistic top-level comment
        let optimisticComment = Comment(
            id: fakeId,
            author: CredentialsManager.shared.credential?.userName ?? "You",
            body: text,
            depth: 0,
            parentID: "t3_\(postId)"
        )
        
        // Insert the new comment at the top of the list
        visibleComments.insert(optimisticComment, at: 0)
        allComments.insert(optimisticComment, at: 0)
        
        sendReply(optimisticComment, text: text, parentFullname: "t3_\(postId)")
    }

    /// Posts the reply in the background. On success the placeholder takes the real id, so it can be
    /// replied to; on failure it's removed and `replyFailed` tells the view to say so.
    private func sendReply(_ placeholder: Comment, text: String, parentFullname: String) {
        Task {
            let realId = await RedditAPI.replyToComment(text: text, parentFullname: parentFullname)
            if let realId {
                let posted = Comment(id: realId, author: placeholder.author, body: text, depth: placeholder.depth, parentID: parentFullname, created: placeholder.created)
                if let i = allComments.firstIndex(where: { $0.id == placeholder.id }) { allComments[i] = posted }
                if let i = visibleComments.firstIndex(where: { $0.id == placeholder.id }) { visibleComments[i] = posted }
            } else {
                withAnimation {
                    allComments.removeAll { $0.id == placeholder.id }
                    visibleComments.removeAll { $0.id == placeholder.id }
                }
                replyFailed = true
            }
        }
    }
    
    private func updateVisibleComments() {
        visibleComments = Comment.applyCollapseState(to: allComments, collapsedIds: collapsedCommentIds)
    }
}
