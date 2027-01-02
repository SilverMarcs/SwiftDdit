import SwiftUI

struct SignInView: View {
    @State private var showingLogin = false
    @State private var pendingCookie: String?
    private let manager = CredentialsManager.shared

    private let iconOrange = Color(red: 0.91, green: 0.27, blue: 0.09)

    private var signingIn: Bool { showingLogin || pendingCookie != nil }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 24)
                    Image(.pilot)
                        .resizable()
                        .frame(width: 96, height: 96)
                        .background(LinearGradient(colors: [Color(red: 1, green: 0.52, blue: 0.32),
                                                            Color(red: 0.97, green: 0.31, blue: 0.12)],
                                                   startPoint: .top, endPoint: .bottom))
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .accessibilityHidden(true)
                    Text("Lurker")
                        .font(.largeTitle.bold())
                        .padding(.top, 18)
                    Text("Sign in to see your feed and the communities you follow.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 270)
                        .padding(.top, 6)
                    Spacer(minLength: 36)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .frame(minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 16) {
                if let message = manager.authErrorMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Button {
                    manager.clearAuthError()
                    showingLogin = true
                } label: {
                    HStack(spacing: 8) {
                        if signingIn {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.primary)
                                .accessibilityHidden(true)
                        }
                        Text(signingIn ? "Signing in…" : "Sign in with Reddit")
                    }
                    .transaction { $0.animation = nil }
                    .font(.headline)
                    .foregroundStyle(signingIn ? Color.primary : .white)
                    .frame(maxWidth: .infinity, minHeight: 26)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .tint(iconOrange)
                .disabled(signingIn)
                .frame(minHeight: 54)
            }
            .frame(maxWidth: 380)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .sheet(isPresented: $showingLogin, onDismiss: finishLogin) {
            NavigationStack {
                LoginWebView { cookie in
                    guard showingLogin else { return }
                    pendingCookie = cookie
                    showingLogin = false
                }
                .navigationTitle("Sign in to Reddit")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark") { showingLogin = false }
                    }
                }
            }
        }
    }

    private func finishLogin() {
        guard let cookie = pendingCookie else { return }
        Task {
            await manager.handleLoginCookieReceived(cookie: cookie)
            pendingCookie = nil
        }
    }
}
