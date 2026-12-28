//
//  APICommentFetcher.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 17/06/2025.
//

import Foundation

extension RedditAPI {
    /// Fetch post with comments
    static func fetchPostWithComments(
        subreddit: String,
        postID: String,
        commentID: String? = nil,
        sort: CommentSortOption = .confidence,
        limit: Int = 500, // Reddit's maximum per request
        depth: Int = 8
    ) async -> (post: Post?, comments: [Comment], hasUnloadedComments: Bool)? {
        guard let url = buildCommentsURL(
            subreddit: subreddit,
            postID: postID,
            commentID: commentID,
            sort: sort,
            limit: limit,
            depth: depth
        ) else {
            return nil
        }
        
        return await performAuthenticatedRequest(url: url, responseType: CommentResponse.self) { response in
            // Extract post data
            let post: Post?
            if let postData = response.postListing.data.children.first?.data {
                post = Post(from: postData)
            } else {
                post = nil
            }

            let commentDataArray = response.commentListing.data.children.compactMap { child -> CommentData? in
                guard child.kind == "t1" else { return nil }
                return child.data
            }

            let comments = Comment.flattenCommentData(commentDataArray)

            return (post, comments, Comment.hasUnloadedComments(response.commentListing.data.children))
        }
    }

    // MARK: - URL Building
    
    static func buildCommentsURL(
        subreddit: String,
        postID: String,
        commentID: String?,
        sort: CommentSortOption,
        limit: Int,
        depth: Int
    ) -> URL? {
        let cleanPostID = postID.hasPrefix("t3_") ? String(postID.dropFirst(3)) : postID
        var urlString = "\(Self.baseURL)/r/\(subreddit)/comments/\(cleanPostID)"
        
        if let commentID = commentID {
            let cleanCommentID = commentID.hasPrefix("t1_") ? String(commentID.dropFirst(3)) : commentID
            urlString += "/comment/\(cleanCommentID)"
        }
        
        urlString += ".json"
        
        var components = URLComponents(string: urlString)
        components?.queryItems = [
            URLQueryItem(name: "sort", value: sort.rawValue),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "depth", value: String(depth)),
            URLQueryItem(name: "raw_json", value: "1")
        ]
        
        return components?.url
    }
    
    // MARK: - Comment Actions
    
    @discardableResult
    static func voteComment(_ action: VoteAction, id: String) async -> Bool {
        guard let url = URL(string: "\(Self.baseURL)/api/vote") else { return false }
        let parameters = "dir=\(action.rawValue)&id=\(id)&api_type=json&raw_json=1"
        return await performPostRequest(url: url, parameters: parameters)
    }
    
    /// Posts a reply and returns the new comment's id, or nil if Reddit rejected it.
    /// Reddit answers 200 even for errors such as rate limits, so success means a comment came back.
    static func replyToComment(text: String, parentFullname: String) async -> String? {
        guard let url = URL(string: "\(Self.baseURL)/api/comment"),
              var request = await createAuthenticatedRequest(url: url, method: "POST") else { return nil }
        // Form bodies treat & = + as syntax, so only unreserved characters stay literal.
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let encodedText = text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
        request.httpBody = "api_type=json&text=\(encodedText)&thing_id=\(parentFullname)&raw_json=1".data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let reply = try? JSONDecoder().decode(CommentReplyResponse.self, from: data) else { return nil }
        return reply.json.data?.things.first?.data.id
    }
}

/// `{"json": {"data": {"things": [{"data": {"id": ...}}]}}}`, the part of /api/comment's answer the app reads.
nonisolated private struct CommentReplyResponse: Decodable {
    struct Body: Decodable { let data: Things? }
    struct Things: Decodable { let things: [Thing] }
    struct Thing: Decodable { let data: ThingData }
    struct ThingData: Decodable { let id: String }
    let json: Body
}
