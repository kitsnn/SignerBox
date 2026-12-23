import SwiftUI

@main
struct SignerBoxApp: App {
    @StateObject private var store = AppStoreManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .onOpenURL { url in
                    store.handleIncomingFileURL(url)
                }
        }
    }
}
