//
//  PostDetail.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 17/06/2025.
//

import SwiftUI

struct PostDetailView: View {    
    @State private var dataSource: PostDetailDataSource
    @State private var showTip = false
    @Environment(\.scenePhase) private var scenePhase
    
    init(post: Post) {
        self._dataSource = State(initialValue: PostDetailDataSource(post: post))
    }
    
    init(postNavigation: PostNavigation) {
        self._dataSource = State(initialValue: PostDetailDataSource(postNavigation: postNavigation))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading) {
                    if let post = dataSource.post {
                        PostView(
                            post: post,
                            isCompact: false,
                            addOptimisticTopLevelComment: dataSource.addOptimisticTopLevelComment
                        )
                    
                        Divider()
                    }
                
                    if dataSource.isLoading {
                        LoadingIndicator()
                            .id(UUID())
                            .padding()
                    
                    } else if !dataSource.visibleComments.isEmpty {
                        Text("Comments")
                            .font(.title2)
                            .fontWeight(.bold)
                            .padding(.vertical, 10)

                        ForEach(dataSource.visibleComments) { comment in
                            VStack(spacing: 8) {
                                if comment.depth == 0 && comment.id != dataSource.visibleComments.first?.id {
                                    Rectangle()
                                        .fill(.background.secondary)
                                        .frame(height: 6)
                                        .padding(.horizontal, -15)
                                } else if comment.id != dataSource.visibleComments.first?.id {
                                    Divider()
                                }
                            
                                CommentView(
                                    comment: comment,
                                    isCollapsed: dataSource.collapsedCommentIds.contains(comment.id)
                                ) { commentId in
                                    dataSource.toggleCommentCollapse(commentId)
                                }
                                .environment(\.addOptimisticComment, dataSource.addOptimisticComment)
                            }
                        }

                        if dataSource.hasUnloadedComments, let url = dataSource.post?.redditURL {
                            Link(destination: url) {
                                Label("More comments on Reddit", systemImage: "safari")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .padding(.top, 10)
                            // The app routes reddit.com links back into itself; this one should leave.
                            .environment(\.openURL, OpenURLAction { _ in .systemAction(prefersInApp: true) })
                        }
                    }
                }
                .frame(maxWidth: 800, alignment: .center)
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
                .scenePadding(.horizontal)
                .scenePadding(.bottom)
            }
            .onChange(of: dataSource.pendingScrollTarget) { _, commentId in
                guard let commentId else { return }
                dataSource.pendingScrollTarget = nil
                withAnimation {
                    proxy.scrollTo(commentId, anchor: .bottom)
                }
            }
        }
        .task {
            if dataSource.allComments.isEmpty {
                await dataSource.loadComments()
            }
        }
        .task(id: dataSource.post?.id) {
            guard let id = dataSource.post?.id,
                  await StoreManager.shared.shouldOfferTip(onOpening: id),
                  scenePhase == .active else { return }
            showTip = true
        }
        .sheet(isPresented: $showTip) { SupporterView() }
        .onChange(of: dataSource.sortOption) {
            Task {
                await dataSource.loadComments()
            }
        }
        .refreshable {
            await dataSource.loadComments(resetPost: true)
        }
        .alert("Couldn't post your comment", isPresented: $dataSource.replyFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Reddit didn't accept it. Check your connection or wait a moment, then try again.")
        }
        .navigationTitle(dataSource.post?.subreddit.displayNamePrefixed ?? "Post")
        .navigationSubtitle(dataSource.post?.formattedNumComments.appending(" comments") ?? "Loading...")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ForEach(CommentSortOption.allCases, id: \.self) { option in
                        Button {
                            dataSource.sortOption = option
                        } label: {
                            Label(option.displayName, systemImage: option.iconName)
                                .tag(option)
                        }
                    }
                } label: {
                    Label("Sort by", systemImage: dataSource.sortOption.iconName)
                        .labelStyle(.iconOnly)
                }
                .tint(.accent)
            }
        }
    }
}
