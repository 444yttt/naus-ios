import SwiftUI
import UIKit

struct Page<Content: View>: View {
    @EnvironmentObject private var store: AppStore
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: CGFloat(store.display.spacing)) { content }
                .padding(.horizontal, CGFloat(store.display.spacing))
                .padding(.top, CGFloat(store.display.spacing + 4)).padding(.bottom, 36)
                .frame(maxWidth: 1080, alignment: .leading).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.paper)
    }
}

struct SectionTitle: View {
    let text: String
    let detail: String?
    init(_ text: String, detail: String? = nil) { self.text = text; self.detail = detail }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                heading.fixedSize()
                Spacer(minLength: 0)
                caption.fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) { heading; caption }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private var heading: some View {
        Text(text).font(text.unicodeScalars.allSatisfy { $0.isASCII } ? .latin(26) : .jp(21))
            .accessibilityAddTraits(.isHeader)
    }
    @ViewBuilder private var caption: some View {
        if let detail { Text(detail).font(.jp(12)).foregroundStyle(Color.softInk) }
    }
}

struct Line: View {
    var body: some View { Rectangle().fill(Color.line).frame(height: 1).accessibilityHidden(true) }
}

struct Photo: View {
    let name: String
    let ratio: CGFloat
    init(_ name: String, ratio: CGFloat = 1.5) { self.name = name; self.ratio = ratio }
    var body: some View {
        Rectangle().fill(Color.panel).aspectRatio(ratio, contentMode: .fit)
            .overlay {
                Image(name, bundle: Brand.bundle)
                    .resizable().scaledToFill().accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
    }
}

struct TouchStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(enabled ? (configuration.isPressed ? 0.61 : 1) : 0.45)
            .animation(reduce ? nil : .easeOut(duration: 0.13), value: configuration.isPressed)
    }
}

struct ActionButton: View {
    let title: String
    let secondary: Bool
    let action: () -> Void
    init(_ title: String, secondary: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.secondary = secondary; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(title).font(.jp(15))
                .foregroundStyle(secondary ? Color.ink : Color.paper)
                .padding(.vertical, 12).padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(secondary ? Color.paper : Color.ink)
                .overlay { if secondary { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.line) } }
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(TouchStyle())
    }
}

struct ListRow: View {
    let title: String
    let detail: String?
    let icon: String?
    let arrow: Bool
    init(_ title: String, detail: String? = nil, icon: String? = nil, arrow: Bool = true) {
        self.title = title; self.detail = detail; self.icon = icon; self.arrow = arrow
    }
    var body: some View {
        HStack(spacing: 12) {
            if let icon {
                Image(systemName: icon).font(.system(size: 18, weight: .light))
                    .foregroundStyle(Color.warm).frame(width: 22).accessibilityHidden(true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    label.fixedSize()
                    Spacer(minLength: 0)
                    note.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) { label; note }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if arrow {
                Image(systemName: "chevron.right").font(.system(size: 13))
                    .foregroundStyle(Color.ink).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 9).frame(minHeight: 52).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
    private var label: some View {
        Text(title).font(title.unicodeScalars.allSatisfy { $0.isASCII } ? .latin(16) : .jp(15))
            .foregroundStyle(Color.ink).multilineTextAlignment(.leading)
    }
    @ViewBuilder private var note: some View {
        if let detail, !detail.isEmpty {
            Text(detail).font(.jp(12)).foregroundStyle(Color.softInk).multilineTextAlignment(.leading)
        }
    }
}

struct Fact: View {
    let label: String
    let value: String
    init(_ label: String, _ value: String) { self.label = label; self.value = value }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                key.fixedSize()
                Spacer(minLength: 0)
                entry.fixedSize()
            }
            VStack(alignment: .leading, spacing: 5) { key; entry }
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private var key: some View { Text(label).font(.jp(13)).foregroundStyle(Color.softInk) }
    private var entry: some View { Text(value).font(.jp(14)).foregroundStyle(Color.ink) }
}

struct EmptyNote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.jp(14)).foregroundStyle(Color.softInk)
            .padding(.vertical, 24).frame(maxWidth: .infinity, alignment: .leading)
    }
}
