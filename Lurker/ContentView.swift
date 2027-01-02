//
//  ContentView.swift
//  SwiftDdit
//
//  Created by SilverMarcs Team on 16/06/25.
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        let signedIn = CredentialsManager.shared.hasActiveSession
        Group {
            if signedIn {
                MainTabs()
            } else {
                SignInView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: signedIn)
    }
}

private struct MainTabs: View {
    @State private var selectedTab: AppTab = .home

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Feed", systemImage: "doc.text.image", value: .home) {
                HomeTab()
            }

            Tab("Profile", systemImage: "person.fill", value: .profile) {
                ProfileTab()
            }
            
            if isIPad {
                Tab("Settings", systemImage: "gear", value: .settings) {
                    NavigationStack {
                        SettingsView()
                            .navigationDestinations()
                    }
                }
            }

            Tab(value: .search, role: .search) {
                SearchTab()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewSearchActivation(.searchTabSelection)
    }
}

#Preview {
    ContentView()
}
