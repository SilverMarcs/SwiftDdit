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
    @State private var hasLoadedAllPages = false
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
            guard subreddits.isEmpty || !hasLoadedAllPages else { return }
            // A first load shows rows as pages arrive; a retry after a partial load
            // keeps the rows already shown until every page is in.
            let showsEachPage = subreddits.isEmpty
            isLoading = showsEachPage
            await fetchSubreddits(showingEachPage: showsEachPage)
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

    /// With `showingEachPage` (first load), rows appear as pages arrive: the first page at once,
    /// then whenever the list has doubled, so a long list costs a few updates rather than one
    /// per page. Otherwise (refresh) the current list stays until every page is in.
    /// If a page fails, the rows loaded so far stay and the next appearance retries.
    private func fetchSubreddits(showingEachPage: Bool = false) async {
        var loaded: [Subreddit] = []
        let fetchedSubreddits = await RedditAPI.fetchUserSubreddits { page in
            guard showingEachPage else { return }
            loaded += page.filter { $0.isSubscribed }
            if loaded.count >= 2 * subreddits.count {
                isLoading = false
                withAnimation(.smooth) {
                    subreddits = loaded
                }
            }
        }
        if let fetchedSubreddits {
            hasLoadedAllPages = true
            loaded = fetchedSubreddits.filter { $0.isSubscribed }
        } else if !showingEachPage {
            return
        }
        if loaded != subreddits {
            withAnimation(.smooth) {
                subreddits = loaded
            }
        }
    }
}
