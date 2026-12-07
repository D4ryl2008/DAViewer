import SwiftUI

@main
struct DAViewerApp: App {
    @StateObject private var authManager = AuthManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(authManager)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    authManager.handleCallback(url: url)
                }
        }
    }
}
