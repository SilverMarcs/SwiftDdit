//
//  CommentView.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 11/07/2025.
//

import SwiftUI

struct CommentView: View {
    let comment: Comment
    let isCollapsed: Bool
    let onToggleCollapse: (String) -> Void

    @Environment(\.addOptimisticComment) var addOptimisticComment
    @Environment(NavigationPathManager.self) var navigationManager
    
    @State private var showReplySheet = false
    @State private var showTextSelection = false

    var body: some View {
        Button {
            if comment.hasChildren {
                withAnimation(.easeInOut(duration: 0.2)) {
                    onToggleCollapse(comment.id)
                }
            }
        } label: {
            HStack(alignment: .top, spacing: 0) {
                // Visual depth indicator
                if comment.depth > 0 {
                    if comment.depth > 1 {
                        Spacer()
                            .frame(width: CGFloat((comment.depth - 1) * 12))
                    }
                    Rectangle()
                        .fill(comment.depthColor)
                        .frame(width: 2)
                        .padding(.trailing, 9)
                }

                VStack(alignment: .leading, spacing: 8) {
                    CommentHeader(comment: comment)

                    if !isCollapsed {
                        if !comment.body.isEmpty {
                            Text(LocalizedStringKey(comment.body))
                                .font(.default)
                                .opacity(0.85)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        ForEach(comment.embeddedMedia) { media in
                            switch media.kind {
                            case .gif:
                                PostGIFView(galleryImage: media.image)
                            case .image:
                                PostImageView(image: media.image)
                            }
                        }
                    }

                    if comment.hasChildren && isCollapsed {
                        Text("[\(comment.childCount) \(comment.childCount == 1 ? "reply" : "replies")]")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .italic()
                    }
                }
                .contentShape(.rect)

                Spacer()
            }
            .id(comment.id)
            .opacity(isCollapsed && comment.hasChildren ? 0.5 : 1.0)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Section {
                Button {
                    navigationManager.path.append(PostFeedType.user(comment.author))
                } label: {
                    Label {
                        Text(comment.author)
                    } icon: {
                        Image(systemName: "person")
                    }
                }
            }

            Button {
                showReplySheet = true
            } label: {
                Label("Reply", systemImage: "arrowshape.turn.up.left")
            }
            // A comment still being posted has no Reddit id to reply to yet.
            .disabled(comment.id.hasPrefix("temp_"))

            Button {
                showTextSelection.toggle()
            } label: {
                Label("Select text", systemImage: "selection.pin.in.out")
            }
        }
        .sheet(isPresented: $showTextSelection) {
            TextSelectionView(content: comment.body)
        }
        .sheet(isPresented: $showReplySheet) {
            ReplySheet(parentId: comment.id, isTopLevel: false) { text, parentId in
                addOptimisticComment(text, parentId)
            }
        }
    }
}
