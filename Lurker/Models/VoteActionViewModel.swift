import Foundation
import SwiftUI

@Observable class VoteActionViewModel {
    var likes: Bool?
    var upsCount: Int {
        didSet {
            formattedUpsCount = upsCount.formatted
        }
    }
    var formattedUpsCount: String
    
    @ObservationIgnored private let id: String
    @ObservationIgnored private let targetType: VoteTargetType
    /// The vote state of the item data this model last saw from the server.
    @ObservationIgnored private var serverLikes: Bool?
    @ObservationIgnored private var serverUps: Int

    /// One model per account and fullname for the session, so a vote survives row
    /// re-creation and shows on every screen that displays the same post or comment.
    private static var models: [ModelKey: VoteActionViewModel] = [:]

    private struct ModelKey: Hashable {
        let account: UUID?
        let fullname: String
    }

    static func model<T: Votable>(for item: T, targetType: VoteTargetType) -> VoteActionViewModel {
        let key = ModelKey(account: CredentialsManager.shared.activeCredentialId, fullname: item.fullname)
        if let model = models[key] {
            model.update(from: item)
            return model
        }
        let model = VoteActionViewModel(item: item, targetType: targetType)
        models[key] = model
        return model
    }

    private init<T: Votable>(item: T, targetType: VoteTargetType) {
        self.likes = item.likes
        self.upsCount = item.ups
        self.formattedUpsCount = item.ups.formatted
        self.id = item.fullname
        self.targetType = targetType
        self.serverLikes = item.likes
        self.serverUps = item.ups
    }

    /// Adopts fresher item data, keeping a local vote that the data doesn't reflect yet.
    private func update<T: Votable>(from item: T) {
        guard item.likes != serverLikes || item.ups != serverUps else { return }
        let newLikes = likes == serverLikes ? item.likes : likes
        let newUps = item.ups + Self.score(newLikes) - Self.score(item.likes)
        serverLikes = item.likes
        serverUps = item.ups
        if likes != newLikes { likes = newLikes }
        if upsCount != newUps { upsCount = newUps }
    }

    private static func score(_ likes: Bool?) -> Int {
        switch likes {
        case true: 1
        case false: -1
        case nil: 0
        }
    }

    func vote(action: RedditAPI.VoteAction) {
        hapticFeedback()
        let previousState = (likes: likes, count: upsCount)
        
        withAnimation {
            switch (action, likes) {
            case (.up, true):     // Remove upvote
                likes = nil
                upsCount -= 1
                
            case (.up, false):    // Change downvote to upvote
                likes = true
                upsCount += 2
                
            case (.up, nil):      // Add upvote
                likes = true
                upsCount += 1
                
            case (.down, true):   // Change upvote to downvote
                likes = false
                upsCount -= 2
                
            case (.down, false):  // Remove downvote
                likes = nil
                upsCount += 1
                
            case (.down, nil):    // Add downvote
                likes = false
                upsCount -= 1
                
            case (.none, _):
                break
            }
        }
        
        Task {
            let success = await (targetType == .post)
                ? RedditAPI.vote(action, id: id)
                : RedditAPI.voteComment(action, id: id)
                
            if success != true {
                // Revert on failure
                likes = previousState.likes
                upsCount = previousState.count
            }
        }
    }

    private func hapticFeedback() {
        let impactFeedback = UIImpactFeedbackGenerator(style: .light)
        impactFeedback.prepare()
        impactFeedback.impactOccurred()
    }
}

protocol Votable {
    var likes: Bool? { get }
    var ups: Int { get }
    var fullname: String { get }
}

enum VoteTargetType {
    case post
    case comment
}
