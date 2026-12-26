//
//  PostsList.swift
//  SwiftDdit
//
//  Created by SilverMarcs Team on 16/06/25.
//

import SwiftUI

struct PostsList: View {
    @Environment(\.isSearching) var isSearching
    @Environment(NavigationPathManager.self) var navigationManager
    @State private var dataSource: PostListDataSource
    @AppStorage(SettingsKeys.persistSort) private var persistSort = false
    @AppStorage(SettingsKeys.lastSort) private var lastSort = ""
    @AppStorage(SettingsKeys.hideFeedSwitcher) private var hideFeedSwitcher = false

    private let feedType: PostFeedType
    private let feedTypeSelection: Binding<PostFeedType>?

    init(feedType: PostFeedType, feedTypeSelection: Binding<PostFeedType>? = nil) {
        self.feedType = feedType
        self.feedTypeSelection = feedTypeSelection
        self._dataSource = State(initialValue: PostListDataSource(feedType: feedType))
    }

    var body: some View {
        List {
            ForEach(dataSource.posts) { post in
                Button {
                    navigationManager.path.append(post)
                } label: {
                    PostView(post: post)
                        #if !os(macOS)
                        .contentShape(.contextMenuPreview, .rect(cornerRadius: 16))
                        #endif
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 800)
                .frame(maxWidth: .infinity)
                .listRowInsets(.vertical, 5)
                .listRowInsets(.horizontal, 6)
                .onAppear {
                    // Start the next page a few rows early so it is usually ready by the bottom.
                    if post.id == dataSource.posts.suffix(5).first?.id {
                        loadMoreIfNeeded()
                    }
                }
            }
            .listRowSeparator(.hidden)

            Color.clear
                .frame(height: 1)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .onAppear {
                    loadMoreIfNeeded()
                }

            if dataSource.isLoading {
                LoadingIndicator()
                    .id(UUID())
                    .listRowBackground(Color.clear)
            }
        }
        #if os(macOS)
        .scrollIndicators(.hidden)
        #endif
        .listStyle(.plain)
        .navigationTitle(feedType.displayName)
        .toolbarTitleDisplayMode(feedType == .saved ? .inline: .inlineLarge)
        .refreshable {
            await dataSource.refreshPosts()
        }
        .task {
            if dataSource.posts.isEmpty {
                await dataSource.loadInitialPosts()
            }
        }
        .onChange(of: dataSource.currentSort) {
            if persistSort && feedType.isFrontPage {
                lastSort = dataSource.currentSort.id
            }
            Task {
                await dataSource.loadInitialPosts()
            }
        }
        .toolbar {
            PostListToolbar(feedType: feedType, selectedSort: $dataSource.currentSort, feedTypeSelection: hideFeedSwitcher ? nil : feedTypeSelection)
        }
        .if(feedType.supportsSearch) { view in
            view
                .searchable(text: $dataSource.searchText, prompt: "Search \(feedType.subreddit?.displayNamePrefixed ?? "")")
                .onSubmit(of: .search) {
                    let query = dataSource.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !query.isEmpty {
                        Task {
                            await dataSource.searchPosts(query)
                        }
                    }
                }
                .onChange(of: dataSource.searchText) {
//                .task(id: dataSource.searchText) {
                    if dataSource.searchText.isEmpty {
                        Task {
                            await dataSource.loadInitialPosts()
                        }
                    }
                }
        }
    }

    private func loadMoreIfNeeded() {
        if !dataSource.isLoading && dataSource.after != nil && dataSource.searchText.isEmpty {
            Task {
                await dataSource.loadMorePosts()
            }
        }
    }
}
