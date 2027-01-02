//
//  CredentialsManager.swift
//  SwiftDdit
//
//  Created by SilverMarcs Team on 16/06/25.
//

import Foundation
import SwiftUI

@MainActor
@Observable
final class CredentialsManager {
    @ObservationIgnored static let shared = CredentialsManager()

    @ObservationIgnored private let keychainManager = KeychainManager.shared
    @ObservationIgnored private let credentialsKey = "reddit_credentials"
    @ObservationIgnored private let activeCredentialKey = "active_reddit_credential_id"
    @ObservationIgnored private let legacyCredentialKey = "reddit_credential"

    var credentials: [RedditCredential] = []
    var activeCredentialId: UUID? = nil
    var isShowingLoginWebView = false
    var authErrorMessage: String?

    var credential: RedditCredential? {
        guard let activeCredentialId = activeCredentialId else {
            return credentials.first
        }
        return credentials.first { $0.id == activeCredentialId }
    }

    var hasActiveSession: Bool {
        credential?.sessionCookie?.isEmpty == false
    }

    private init() {
        loadCredentials()
        if let cred = credential, let cookie = cred.sessionCookie {
            CookieSessionManager.shared.injectCookie(cookie)
        }
    }

    // MARK: - Cookie-Based Login

    /// The login WebView uses an ephemeral cookie store, so the live session
    /// is untouched by opening it. Just show the sheet.
    func prepareForNewLogin() {
        isShowingLoginWebView = true
    }

    func cancelLogin() {
        isShowingLoginWebView = false
    }

    func handleLoginCookieReceived(cookie: String) async {
        let previousActiveCookie = credential?.sessionCookie
        let previousModhash = RedditAPI.modhash

        // Temporarily inject the new cookie so fetchMe() identifies the new user.
        CookieSessionManager.shared.injectCookie(cookie)
        RedditAPI.modhash = nil

        var newCredential: RedditCredential
        if let userData = await RedditAPI.fetchMe() {
            let profilePic = (userData.icon_img?.isEmpty == false) ? userData.icon_img : nil
            newCredential = RedditCredential(
                sessionCookie: cookie,
                userName: userData.name,
                profilePicture: profilePic
            )
            // Logging into an account that's already saved refreshes it instead of adding a duplicate.
            if let existing = credentials.first(where: { $0.userName == userData.name }) {
                newCredential.id = existing.id
            }
            CookieSessionManager.shared.saveCookie(cookie, forUsername: userData.name)
        } else {
            if let previousActiveCookie {
                CookieSessionManager.shared.injectCookie(previousActiveCookie)
            } else {
                CookieSessionManager.shared.clearInjectedCookies()
            }
            RedditAPI.modhash = previousModhash
            authErrorMessage = "We couldn’t verify your Reddit account. Check your connection and try again."
            isShowingLoginWebView = false
            return
        }

        saveCredential(newCredential)

        // If the new account didn't become active, restore the previous session.
        if let activeCookie = credential?.sessionCookie, activeCookie != cookie {
            CookieSessionManager.shared.injectCookie(activeCookie)
            RedditAPI.modhash = previousModhash
        } else if credential == nil, let previousActiveCookie {
            CookieSessionManager.shared.injectCookie(previousActiveCookie)
            RedditAPI.modhash = previousModhash
        }

        isShowingLoginWebView = false
    }

    func activateSession(for credential: RedditCredential) {
        if let cookie = credential.sessionCookie {
            CookieSessionManager.shared.injectCookie(cookie)
            // The modhash belongs to the previous account; drop it so the next POST waits for this one's.
            RedditAPI.modhash = nil
            Task {
                _ = await RedditAPI.fetchMe()
            }
        }
    }

    // MARK: - Credential Management

    func saveCredential(_ newCredential: RedditCredential) {
        if let existingIndex = credentials.firstIndex(where: { $0.id == newCredential.id }) {
            credentials[existingIndex] = newCredential
        } else {
            credentials.append(newCredential)
        }

        if activeCredentialId == nil || !hasActiveSession {
            activeCredentialId = newCredential.id
        }

        saveToKeychain()
    }

    func deleteCredential(_ credentialToDelete: RedditCredential) {
        if let username = credentialToDelete.userName {
            CookieSessionManager.shared.deleteCookie(forUsername: username)
        }

        credentials.removeAll { $0.id == credentialToDelete.id }

        if activeCredentialId == credentialToDelete.id {
            activeCredentialId = credentials.first?.id
            if let newActive = credential {
                activateSession(for: newActive)
            } else {
                Task { await CookieSessionManager.shared.clearAllCookies() }
                RedditAPI.modhash = nil
            }
        }

        saveToKeychain()
    }

    func setActiveCredential(_ credentialId: UUID) {
        if let cred = credentials.first(where: { $0.id == credentialId }) {
            activeCredentialId = credentialId
            saveActiveCredentialId()
            activateSession(for: cred)
        }
    }

    func deleteAllCredentials() {
        for cred in credentials {
            if let username = cred.userName {
                CookieSessionManager.shared.deleteCookie(forUsername: username)
            }
        }
        CookieSessionManager.shared.clearInjectedCookies()
        RedditAPI.modhash = nil

        credentials.removeAll()
        activeCredentialId = nil
        keychainManager.delete(key: credentialsKey)
        UserDefaults.standard.removeObject(forKey: activeCredentialKey)
        keychainManager.delete(key: legacyCredentialKey)
    }

    func clearAuthError() {
        authErrorMessage = nil
    }

    private func loadCredentials() {
        var credentialsJSON = keychainManager.load(key: credentialsKey)

        // One-shot migration: previous builds stored credentials in the iCloud-synced
        // keychain bucket. Move any leftover synced copy into the local bucket so
        // accounts no longer roam between devices.
        if credentialsJSON == nil,
           let syncedJSON = keychainManager.load(key: credentialsKey, synchronizable: true) {
            keychainManager.save(key: credentialsKey, data: syncedJSON)
            keychainManager.delete(key: credentialsKey, synchronizable: true)
            credentialsJSON = syncedJSON
        }

        guard let credentialsJSON,
              let data = credentialsJSON.data(using: .utf8),
              let loadedCredentials = try? JSONDecoder().decode([RedditCredential].self, from: data) else {
            return
        }

        self.credentials = loadedCredentials

        // Migrate per-username session cookies out of the synced bucket too.
        for cred in loadedCredentials {
            guard let username = cred.userName else { continue }
            let cookieKey = "reddit_session_\(username)"
            if keychainManager.load(key: cookieKey) == nil,
               let syncedCookie = keychainManager.load(key: cookieKey, synchronizable: true) {
                keychainManager.save(key: cookieKey, data: syncedCookie)
                keychainManager.delete(key: cookieKey, synchronizable: true)
            }
        }

        if let activeIdString = UserDefaults.standard.string(forKey: activeCredentialKey),
           let activeId = UUID(uuidString: activeIdString),
           loadedCredentials.contains(where: { $0.id == activeId }) {
            self.activeCredentialId = activeId
        } else {
            self.activeCredentialId = loadedCredentials.first?.id
        }
    }

    private func saveToKeychain() {
        if !credentials.isEmpty,
           let data = try? JSONEncoder().encode(credentials),
           let jsonString = String(data: data, encoding: .utf8) {
            keychainManager.save(key: credentialsKey, data: jsonString)
        } else {
            keychainManager.delete(key: credentialsKey)
        }

        saveActiveCredentialId()
    }

    private func saveActiveCredentialId() {
        if let activeCredentialId = activeCredentialId {
            UserDefaults.standard.set(activeCredentialId.uuidString, forKey: activeCredentialKey)
        } else {
            UserDefaults.standard.removeObject(forKey: activeCredentialKey)
        }
    }
}
