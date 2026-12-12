import LoonieCore
import SwiftUI

/// The tag a Category picker gives its "New Category…" item.
let newCategoryTag = "__new_category__"

extension AppModel {
    /// Adds a Category by name (or finds the one already called that).
    /// Returns it, or nil if it couldn't be made.
    func createCategory(named name: String) -> LoonieCore.Category? {
        var created: LoonieCore.Category?
        edit("Couldn't add the Category") { created = try $0.createCategory(named: name) }
        return created
    }
}

/// "New Category": asks for a name, adds the Category and hands it to
/// `created`, such as to put the transaction being looked at in it.
private struct NewCategoryPrompt: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    let created: (LoonieCore.Category) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content.alert("New Category", isPresented: $isPresented) {
            TextField("Name", text: $name, prompt: Text("e.g. Pets"))
            Button("Add") {
                if let category = model.createCategory(named: name) { created(category) }
                name = ""
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) { name = "" }
        } message: {
            Text("It's added to your Categories and used here.")
        }
    }
}

extension View {
    func newCategoryPrompt(isPresented: Binding<Bool>, created: @escaping (LoonieCore.Category) -> Void) -> some View {
        modifier(NewCategoryPrompt(isPresented: isPresented, created: created))
    }
}

/// A small menu button listing every Category, plus "New Category…", for
/// moving something (such as all of a merchant's transactions) elsewhere.
/// The owner shows the name prompt when `newCategory` is called.
struct MoveToCategoryMenu: View {
    let move: (String) -> Void
    let newCategory: () -> Void

    var body: some View {
        Menu {
            MoveToCategoryMenuItems(move: move, newCategory: newCategory)
        } label: {
            Image(systemName: "arrow.turn.up.right")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(Theme.muted)
        .padding(.horizontal, 6)
        .help("Move to another Category")
    }
}

/// The items of a "Move to Category" menu, for a menu button or a context menu.
struct MoveToCategoryMenuItems: View {
    @Environment(AppModel.self) private var model
    let move: (String) -> Void
    let newCategory: () -> Void

    var body: some View {
        Text("Move to Category")
        ForEach(model.categories) { category in
            Button {
                move(category.id)
            } label: {
                Label(category.name, systemImage: category.iconName)
            }
        }
        Divider()
        Button("New Category…", action: newCategory)
    }
}
