import SwiftUI

/// These controls only change the working copy. The parent owns review and activation.
struct DisplayControls: View {
    @Binding var draft: DisplayRecipe
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Line()
            section("ナビゲーション", id: "navigation") {
                choice("起動画面", $draft.startTab, draft.tabs.map { ($0, $0) })
                ordering("タブの順序", $draft.tabs)
                choice("選択中のタブ", $draft.indicator, [("line", "ライン"), ("dot", "ドット")])
            }
            section("写真と提案", id: "content") {
                ordering("Residence の表示順", $draft.blocks)
                choice("メイン写真", $draft.hero, [("standard", "標準"), ("wide", "横長"), ("tall", "縦長")])
                choice("部屋の並び", $draft.roomOrder, [
                    ("original", "登録順"), ("pendingFirst", "確認待ちを先頭に"), ("reverse", "登録順の逆")
                ])
                choice("タイルの最大列数", $draft.columns, [(1, "1列"), (2, "2列"), (3, "3列")])
                choice("Selection", $draft.selection, [
                    ("standard", "標準"), ("compact", "リスト"), ("gallery", "ギャラリー")
                ])
            }
            section("スタイルと見出し", id: "styles") {
                choice("アクセント", $draft.accent, [
                    ("walnut", "ウォルナット"), ("olive", "オリーブ"),
                    ("graphite", "グラファイト"), ("clay", "クレイ")
                ], swatch: Color.displayAccent(draft.accent))
                choice("ヘッダーの余白", $draft.header, [("standard", "標準"), ("relaxed", "広め")])
                choice("ページの余白", $draft.spacing, [16, 20, 24, 28].map { ($0, "\($0) pt") })
                field("次の工程", $draft.nextLabel, limit: 8, id: "nextLabel")
                field("部屋別の提案", $draft.proposalsTitle, limit: 18, id: "proposalsTitle")
            }
            section("設定名と版番号", id: "edition") {
                field("設定名", $draft.name, limit: 24, id: "name")
                Stepper("版番号　\(String(draft.revision))", value: $draft.revision, in: 1...999_999)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("display.revision")
            }
        }
    }

    private func section<Content: View>(_ title: String, id: String,
                                        @ViewBuilder content: @escaping () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) { content() }
                    .padding(.bottom, 16)
            } label: {
                Text(title).font(.jp(15))
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("display.section." + id)
            }
            Line()
        }
    }

    private func choice<T: Hashable>(_ title: String, _ value: Binding<T>,
                                      _ choices: [(T, String)], swatch: Color? = nil) -> some View {
        let current = choices.first { $0.0 == value.wrappedValue }?.1 ?? "未選択"
        return Menu {
            ForEach(choices.indices, id: \.self) { i in
                let option = choices[i]
                Button {
                    value.wrappedValue = option.0
                } label: {
                    if option.0 == value.wrappedValue {
                        Label(option.1, systemImage: "checkmark")
                    } else {
                        Text(option.1)
                    }
                }
            }
        } label: {
            HStack(spacing: 10) {
                Fact(title, current)
                if let swatch {
                    Circle().fill(swatch).frame(width: 16, height: 16).accessibilityHidden(true)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 12)).foregroundStyle(Color.warm)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 48).contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityValue(current)
    }

    private func field(_ title: String, _ value: Binding<String>, limit: Int, id: String) -> some View {
        let count = value.wrappedValue.count
        let valid = (1...limit).contains(count) && !value.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 4) {
            Fact(title, valid ? "\(count) / \(limit)" : "1〜\(limit)文字で入力")
            TextField(title, text: value, axis: .vertical)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .lineLimit(1...3)
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .background(Color.panel, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityLabel(title)
                .accessibilityIdentifier("display." + id)
        }
        .padding(.vertical, 4)
    }

    private func ordering(_ title: String, _ items: Binding<[String]>) -> some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.jp(13)).foregroundStyle(Color.softInk)
            ForEach(items.wrappedValue, id: \.self) { item in
                let name = itemTitle(item)
                let position = (items.wrappedValue.firstIndex(of: item) ?? 0) + 1
                layout {
                    Text(name).font(.jp(15))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .accessibilityLabel("\(name)、\(items.wrappedValue.count)件中\(position)番目")
                    HStack(spacing: 4) {
                        move(item, in: items, by: -1)
                        move(item, in: items, by: 1)
                    }
                }
            }
        }
        .padding(.vertical, 8)
    }

    private func itemTitle(_ item: String) -> String {
        switch item {
        case "project": return "物件写真"
        case "progress": return "進行状況・契約"
        case "proposals": return "部屋別の提案"
        default: return item
        }
    }

    private func move(_ item: String, in items: Binding<[String]>, by offset: Int) -> some View {
        let up = offset < 0
        let boundary = up ? items.wrappedValue.first : items.wrappedValue.last
        return Button {
            var ordered = items.wrappedValue
            guard let i = ordered.firstIndex(of: item), ordered.indices.contains(i + offset) else { return }
            ordered.swapAt(i, i + offset)
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                items.wrappedValue = ordered
            }
        } label: {
            Image(systemName: up ? "arrow.up" : "arrow.down")
                .font(.system(size: 16, weight: .light))
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(TouchStyle())
        .disabled(item == boundary)
        .accessibilityLabel(itemTitle(item) + (up ? "を上へ移動" : "を下へ移動"))
        .accessibilityIdentifier("display.move." + item + (up ? ".up" : ".down"))
    }
}
