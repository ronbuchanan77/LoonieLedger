import SwiftUI

/// The window: a sidebar of screens beside the selected screen. Dropping PDFs
/// anywhere on the window imports them.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var screen: AppScreen? = .transactions
    @State private var isDropTargeted = false

    var body: some View {
        NavigationSplitView {
            List(AppScreen.allCases, selection: $screen) { screen in
                Label(screen.title, systemImage: screen.systemImage).tag(screen)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 190)
        } detail: {
            if let error = model.launchError {
                ContentUnavailableView("Can't open LoonieTracker", systemImage: "exclamationmark.triangle", description: Text(error))
            } else {
                (screen ?? .transactions).view
            }
        }
        .safeAreaInset(edge: .bottom) { ImportStatusBar() }
        .dropDestination(for: URL.self) { urls, _ in
            let pdfs = urls.filter { $0.pathExtension.lowercased() == "pdf" }
            guard !pdfs.isEmpty else { return false }
            Task { await model.importPDFs(pdfs) }
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
    }
}
