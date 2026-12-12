import SwiftUI
import UniformTypeIdentifiers

/// The window: a sidebar of screens beside the selected screen. Dropping PDFs
/// anywhere on the window imports them, as does the Choose PDFs… panel
/// (`AppModel.isChoosingPDFs`, also opened by File › Import Statements).
struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: 244)
            Rectangle().fill(Theme.border).frame(width: 1)
            VStack(spacing: 0) {
                if let offer = model.teachingOffer, model.importReviewRequest == nil {
                    TeachingOfferBar(offer: offer)
                        .padding(.horizontal, 16)
                        .padding(.top, Theme.pagePadding) // clear of the hidden title bar
                }
                Group {
                    if let error = model.launchError {
                        ContentUnavailableView("Can't open LoonieTracker", systemImage: "exclamationmark.triangle", description: Text(error))
                    } else {
                        (model.selectedScreen ?? .spend).view
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                ImportStatusBar()
            }
            .background(Theme.page)
        }
        .ignoresSafeArea(.container, edges: .top)
        .tint(Theme.accent)
        // The design is a light one: it keeps its look whatever the Mac's appearance.
        .preferredColorScheme(.light)
        .sheet(item: $model.importReviewRequest) { ImportReviewSheet(statements: $0.statements) }
        .dropDestination(for: URL.self) { urls, _ in
            let pdfs = urls.filter { $0.pathExtension.lowercased() == "pdf" }
            guard !pdfs.isEmpty else { return false }
            Task { await model.importPDFs(pdfs) }
            return true
        } isTargeted: { isDropTargeted = $0 }
        .fileImporter(isPresented: $model.isChoosingPDFs, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await model.importPDFs(urls) }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
    }
}
