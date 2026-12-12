import AppKit
import SwiftUI

extension Color {
    /// A colour with separate light- and dark-mode values (hex RGB).
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// The "Meridian" look, shared with Investment Tracker: calm light surfaces,
/// navy ink and one emerald accent.
enum Theme {
    static let accent = Color(light: 0x0A7A4B, dark: 0x3DDC97)
    static let good = Color(light: 0x0A7A4B, dark: 0x3DDC97)
    static let bad = Color(light: 0xC83A3A, dark: 0xFF8A80)
    static let warn = Color(light: 0x9A5B00, dark: 0xF0B84A)
    /// Text and the strongest chart series.
    static let ink = Color(light: 0x0F1B2D, dark: 0xEEF1F5)
    /// Secondary text that still reads at small sizes on every surface.
    static let muted = Color(light: 0x5D6676, dark: 0x9AA3B2)
    /// The window behind the cards, the cards themselves, and their hairline borders.
    static let page = Color(light: 0xF6F7F9, dark: 0x0F1216)
    static let surface = Color(light: 0xFFFFFF, dark: 0x171B21)
    static let border = Color(light: 0xE6E8EC, dark: 0x272C34)
    /// Background of segmented controls and progress tracks.
    static let track = Color(light: 0xF1F3F5, dark: 0x232830)
    /// Tinted backgrounds behind the accent and warning colours.
    static let accentSoft = Color(light: 0xE6F4EC, dark: 0x16302A)
    static let warnSoft = Color(light: 0xFFF4E0, dark: 0x332812)

    // Layout, shared by the pages so they line up.
    /// Space between the window edge and a page's content.
    static let pagePadding: CGFloat = 28
    /// Space between the cards on a page.
    static let sectionSpacing: CGFloat = 16
    /// Corner radius of cards.
    static let cardRadius: CGFloat = 16
    /// Widest a page's content grows.
    static let maxPageWidth: CGFloat = 1240
}

/// Small capsule label.
struct Badge: View {
    let text: String
    var warn = false

    init(_ text: String, warn: Bool = false) {
        self.text = text
        self.warn = warn
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .foregroundStyle(warn ? Theme.warn : Theme.accent)
            .background(Capsule().fill(warn ? Theme.warnSoft : Theme.accentSoft))
    }
}

/// A white card with a hairline border and a soft shadow: the building block of every page.
struct Card<Content: View>: View {
    var padding: CGFloat = 20
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground()
    }
}

extension View {
    /// The card surface on its own, for views that lay out their own padding.
    func cardBackground(radius: CGFloat = Theme.cardRadius) -> some View {
        background(RoundedRectangle(cornerRadius: radius).fill(Theme.surface)
            .shadow(color: .black.opacity(0.04), radius: 1, y: 1))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.border))
    }

    /// A page's outer padding, width limit and top-leading alignment.
    func pageLayout() -> some View {
        padding(Theme.pagePadding)
            .frame(maxWidth: Theme.maxPageWidth, maxHeight: .infinity, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .top)
    }
}

/// A page's title, with an optional line above it and its controls on the right.
struct PageHeader<Trailing: View>: View {
    let title: String
    var eyebrow: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let eyebrow {
                    Text(eyebrow).font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
                Text(title).font(.system(size: 24, weight: .semibold)).tracking(-0.4)
            }
            Spacer(minLength: 0)
            trailing
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, eyebrow: String? = nil) {
        self.init(title: title, eyebrow: eyebrow) { EmptyView() }
    }
}

/// One of the summary cards across the top of a page: a label, a big number and a line of context.
struct StatCard<Footer: View>: View {
    let title: String
    let value: String
    var valueColor: Color = Theme.ink
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted)
            Text(value).font(.system(size: 30, weight: .semibold)).tracking(-0.6).monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1).minimumScaleFactor(0.6)
            footer.font(.system(size: 13)).foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
        .cardBackground()
    }
}

/// A row of summary cards that wraps in a narrow window.
struct StatRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: Theme.sectionSpacing, alignment: .top)],
                  spacing: Theme.sectionSpacing) { content }
    }
}

/// A grey track with the chosen option on a raised white tile.
struct SegmentedTabs<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, label in
                let on = value == selection
                Button { selection = value } label: {
                    Text(label)
                        .font(.system(size: 13, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Theme.ink : Theme.muted)
                        .padding(.horizontal, 12).frame(height: 28)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 7).fill(Theme.surface)
                                    .shadow(color: .black.opacity(0.1), radius: 1, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.track))
        .fixedSize()
    }
}

/// A rounded filter chip: filled navy when chosen, outlined otherwise.
struct FilterPill: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(selected ? Theme.surface : Theme.muted)
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(selected ? Theme.ink : Theme.surface))
                .overlay(Capsule().strokeBorder(selected ? Theme.ink : Theme.border))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
