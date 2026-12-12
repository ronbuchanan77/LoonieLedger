import SwiftUI

@main
struct LoonieTrackerApp: App {
    @State private var model = AppModel.launch()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .frame(minWidth: 980, minHeight: 640)
        }
        .defaultSize(width: 1320, height: 900)
        // The sidebar runs up to the window's top edge, so the title bar is hidden.
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .importExport) {
                Button("Import Statements…") { model.isChoosingPDFs = true }
                    .keyboardShortcut("i", modifiers: .command)
                    .disabled(model.tracker == nil)
            }
        }
    }
}
