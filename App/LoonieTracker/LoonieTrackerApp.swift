import SwiftUI

@main
struct LoonieTrackerApp: App {
    @State private var model = AppModel.launch()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .frame(minWidth: 800, minHeight: 500)
        }
    }
}
