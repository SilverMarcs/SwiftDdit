//
//  LoginWebView.swift
//  SwiftDdit
//
//  Created by Zabir Raihan on 13/04/2026.
//

import SwiftUI
import WebKit

struct LoginWebView: View {
    enum Phase { case loading, ready, failed }
    @State private var phase = Phase.loading
    let onLoginSuccess: (String) -> Void

    var body: some View {
        ZStack {
            if phase == .failed {
                ContentUnavailableView {
                    Label("Couldn’t Load Reddit", systemImage: "wifi.exclamationmark")
                } actions: {
                    Button("Try Again") { phase = .loading }
                        .buttonStyle(.glass)
                }
            } else {
                RedditBrowser(phase: $phase, onLoginSuccess: onLoginSuccess)
                if phase == .loading {
                    ProgressView("Opening Reddit…")
                        .task {
                            try? await Task.sleep(for: .seconds(25))
                            if !Task.isCancelled && phase == .loading { phase = .failed }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.background)
                }
            }
        }
    }
}

private struct RedditBrowser {
    @Binding var phase: LoginWebView.Phase
    let onLoginSuccess: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(phase: $phase, onLoginSuccess: onLoginSuccess) }

    func makeWebView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator

        // Each attempt starts with a fresh session, even when adding a second account.
        config.websiteDataStore.httpCookieStore.add(context.coordinator)
        if let url = URL(string: "https://www.reddit.com/login/") {
            webView.load(URLRequest(url: url, timeoutInterval: 20))
        }

        return webView
    }

    class Coordinator: NSObject, WKNavigationDelegate, WKHTTPCookieStoreObserver {
        let onLoginSuccess: (String) -> Void
        private var hasReported = false

        @Binding var phase: LoginWebView.Phase

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            if response.isForMainFrame, let http = response.response as? HTTPURLResponse,
               http.statusCode >= 400 {
                phase = .failed
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            phase = .ready
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { phase = .failed }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { phase = .failed }
        }

        init(phase: Binding<LoginWebView.Phase>, onLoginSuccess: @escaping (String) -> Void) {
            self._phase = phase
            self.onLoginSuccess = onLoginSuccess
        }

        func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            guard !hasReported else { return }
            cookieStore.getAllCookies { [weak self] cookies in
                guard let self, !self.hasReported else { return }
                if let session = cookies.first(where: {
                    $0.name == "reddit_session" && !$0.value.isEmpty &&
                    ["reddit.com", ".reddit.com", "www.reddit.com"].contains($0.domain)
                }) {
                    self.hasReported = true
                    DispatchQueue.main.async { self.onLoginSuccess(session.value) }
                }
            }
        }
    }
}

#if os(macOS)
extension RedditBrowser: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { makeWebView(context: context) }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
#else
extension RedditBrowser: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { makeWebView(context: context) }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
#endif
