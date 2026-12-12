import SwiftUI

/// The sidebar: the app's mark, the screens, and a reminder that the data never leaves this Mac.
struct Sidebar: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                brand
                VStack(spacing: 2) {
                    ForEach(AppScreen.allCases) { SidebarRow(screen: $0) }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 52) // clear of the traffic lights
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.surface)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lock.fill").foregroundStyle(Theme.accent).font(.system(size: 13))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Private by design").font(.system(size: 12, weight: .semibold))
                    Text("Stored only on this Mac.").font(.system(size: 12)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.page))
            .padding(.horizontal, 12)
            .padding(.bottom, 16)
            .background(Theme.surface)
        }
    }

    private var brand: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color(light: 0x0F1B2D, dark: 0x0F1B2D))
                Image(systemName: "dollarsign")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(light: 0x3DDC97, dark: 0x3DDC97))
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("LoonieTracker").font(.system(size: 14, weight: .semibold))
                Text("Private ledger").font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 8)
    }
}

private struct SidebarRow: View {
    @Environment(AppModel.self) private var model
    let screen: AppScreen
    @State private var hovering = false

    var body: some View {
        let on = (model.selectedScreen ?? .spend) == screen
        Button { model.selectedScreen = screen } label: {
            HStack(spacing: 12) {
                Image(systemName: screen.systemImage).font(.system(size: 14)).frame(width: 18)
                Text(screen.title).font(.system(size: 13, weight: on ? .semibold : .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(on ? Theme.accent : Theme.ink.opacity(0.78))
            .padding(.horizontal, 10).frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 9).fill(on ? Theme.accentSoft : hovering ? Theme.track : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
