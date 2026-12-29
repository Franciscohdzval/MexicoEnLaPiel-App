import SwiftUI
import SwiftData

@main
struct MexicoEnLaPielApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .modelContainer(for: CommunityContribution.self)
        }
    }
}
