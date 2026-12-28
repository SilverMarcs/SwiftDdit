//
//  UserSubredditsView.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 25/06/2025.
//

import SwiftUI

struct UserSubredditsView: View {
    @State private var credentialsManager = CredentialsManager.shared
    @State private var favorites = FavoritesManager.shared
    @State private var subreddits: [Subreddit] = []
    @State private var isLoading = false
    @State private var searchText = ""

    var body: some View {
        let sections = listSections

        List {
            UserLinks()

            if !sections.favorites.isEmpty {
                Section("Favorites") {
                    ForEach(sections.favorites, id: \.id) { subreddit in
                        SubredditRowView(subreddit: subreddit, showsFavoriteButton: true)
                    }
                }
                .sectionIndexLabel("★")
            }

            ForEach(sections.lettered, id: \.letter) { section in
                Section(section.letter) {
                    ForEach(section.subreddits, id: \.id) { subreddit in
                        SubredditRowView(subreddit: subreddit, showsFavoriteButton: true)
                    }
                }
                .sectionIndexLabel(section.letter)
            }
        }
        .overlay {
            if isLoading {
                LoadingIndicator()
            } else if credentialsManager.activeCredentialId == nil {
                ContentUnavailableView(
                    "No Account Connected",
                    systemImage: "person.crop.circle.badge.exclamationmark",
                    description: Text("Go to Settings > Credentials to add an account first")
                )
            }
        }
        .searchable(text: Binding(
            get: { searchText },
            set: { newValue in
                withAnimation {
                    searchText = newValue
                }
            }
        ), prompt: "Filter subreddits")
        .task {
            guard subreddits.isEmpty else { return }
            isLoading = true
            await fetchSubreddits(showingFirstPage: true)
            isLoading = false
        }
        .refreshable {
            await fetchSubreddits()
        }
        .navigationTitle("Profile")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            if Device.isIPhone {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: SettingsDestination()) {
                        Image(systemName: "gear")
                    }
                }
            }
        }
    }

    private struct LetterSection {
        let letter: String
        let subreddits: [Subreddit]
    }

    /// Filters and groups the list in one pass. Body reads this once; recomputing per section
    /// made each keystroke in the filter field cost O(sections x subscriptions).
    /// Favorited subreddits surface in their own top section, so they're excluded
    /// from the lettered sections below to avoid duplicates.
    private var listSections: (favorites: [Subreddit], lettered: [LetterSection]) {
        var favoriteSubreddits: [Subreddit] = []
        var nonFavorites: [Subreddit] = []
        for subreddit in subreddits where searchText.isEmpty || subreddit.displayName.localizedCaseInsensitiveContains(searchText) {
            if favorites.isFavorite(subreddit) {
                favoriteSubreddits.append(subreddit)
            } else {
                nonFavorites.append(subreddit)
            }
        }

        let grouped = Dictionary(grouping: nonFavorites) { subreddit in
            String(subreddit.displayName.prefix(1).uppercased())
        }
        let lettered = grouped.keys.sorted().map { letter in
            LetterSection(letter: letter, subreddits: grouped[letter, default: []].sorted { $0.displayName < $1.displayName })
        }
        return (favoriteSubreddits.sorted { $0.displayName < $1.displayName }, lettered)
    }

    /// With `showingFirstPage` (first load), the first page shows as soon as it arrives and the
    /// full list replaces it once every page is in. If a later page fails, the list is cleared
    /// again so the next appearance retries, as when nothing loaded.
    private func fetchSubreddits(showingFirstPage: Bool = false) async {
        var isFirstPage = showingFirstPage
        let fetchedSubreddits = await RedditAPI.fetchUserSubreddits { page in
            guard isFirstPage else { return }
            isFirstPage = false
            isLoading = false
            withAnimation(.smooth) {
                subreddits = page.filter { $0.isSubscribed }
            }
        }
        if let fetchedSubreddits {
            withAnimation(.smooth) {
                subreddits = fetchedSubreddits.filter { $0.isSubscribed }
            }
        } else if showingFirstPage {
            subreddits = []
        }
    }
}
