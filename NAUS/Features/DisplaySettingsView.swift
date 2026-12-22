import SwiftUI
import UniformTypeIdentifiers

struct DisplaySettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var draft: DisplayRecipe
    @State private var origin: DisplayOrigin
    @State private var generation: Int
    @State private var dialog: Prompt?
    @State private var incoming: DisplaySnapshot?
    @State private var incomingGeneration: Int?
    @State private var isPreviewing = false
    @State private var importing = false
    @State private var exporting = false
    @State private var document: DisplayDocument?
    @State private var request: Task<Void, Never>?
    @State private var message: String?

    init(state: DisplayState) {
        _draft = State(initialValue: state.current.recipe)
        _origin = State(initialValue: state.current.origin)
        _generation = State(initialValue: state.generation)
    }

    private enum Prompt: String, Identifiable {
        case apply = "この端末の表示を変更しますか？"
        case freeze = "現在の表示を発表用に固定しますか？"
        case unlock = "表示設定の固定を解除しますか？"
        case revert = "ひとつ前の表示に戻しますか？"
        case discard = "編集中の設定を置き換えますか？"
        var id: String { rawValue }
    }

    private var state: DisplayState { store.appearance }
    private var pending: DisplaySnapshot { DisplaySnapshot(recipe: draft, origin: origin) }
    private var dirty: Bool { pending != state.current }
    private var busy: Bool { request != nil }
    private var controls: Binding<DisplayRecipe> {
        Binding(get: { draft }, set: { updated in
            var value = updated
            if origin != .studio || !dirty, value.revision == draft.revision {
                value.revision = max(state.nextRevision, draft.revision)
            }
            draft = value
            origin = .studio
            message = nil
        })
    }

    var body: some View {
        StudioPage {
            SectionTitle("表示設定", detail: state.pinned ? "発表用に固定中" : "この端末")
            activePanel
            if !state.pinned {
                editor
                exchange
            }
            if let message {
                Text(message).font(.jp(14)).foregroundStyle(Color.softInk)
                    .accessibilityIdentifier("display.message")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !state.pinned { footer }
        }
        .confirmationDialog(dialog?.rawValue ?? "", isPresented: Binding(
            get: { dialog != nil }, set: { if !$0 { dialog = nil } }
        ), titleVisibility: .visible, presenting: dialog) { choice in
            switch choice {
            case .apply:
                Button("この設定を適用") { commit(.activate(pending)) }
            case .freeze:
                Button("固定") { commit(.pin(true)) }
            case .unlock:
                Button("固定を解除") { commit(.pin(false)) }
            case .revert:
                Button("前の表示に戻す") { commit(.revert) }
            case .discard:
                Button("置き換える", role: .destructive) {
                    if let incoming, incomingGeneration == state.generation {
                        load(incoming)
                    }
                }
            }
            Button("キャンセル", role: .cancel) {}
        } message: { choice in
            switch choice {
            case .apply: Text("\(draft.name)　v\(String(draft.revision))\n案件、金額、承認内容は変わりません。")
            case .freeze: Text("固定中は配信の取得と表示の編集を停止します。案件の操作は続けられます。")
            case .unlock: Text("表示の編集と設定の読込みができるようになります。")
            case .revert: Text(state.previous?.recipe.name ?? "")
            case .discard: Text(incoming?.recipe.name ?? "")
            }
        }
        .fullScreenCover(isPresented: $isPreviewing) {
            AppearancePreview(recipe: draft)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do { receive(try result.get()) }
            catch { store.fail(error.localizedDescription) }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "demo") { result in
            if case .failure(let error) = result { store.fail(error.localizedDescription) }
        }
        .onDisappear { request?.cancel(); request = nil }
    }

    @ViewBuilder private var activePanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            if store.displayReadFailed {
                Text(DisplayRecipe.Fault.damaged.rawValue).font(.jp(14))
                Text("新しく適用すると、この端末の表示設定だけを置き換えます。").font(.jp(13))
            }
            Fact("適用中", state.current.recipe.name)
            Fact("取得元", "\(state.current.origin.rawValue)  ·  v\(String(state.current.recipe.revision))")
            if state.pinned {
                ActionButton("固定を解除", secondary: true) { dialog = .unlock }
                    .accessibilityIdentifier("display.unlock")
            } else if !dirty {
                Button { dialog = .freeze } label: {
                    ListRow("発表用に固定", icon: "lock", arrow: false)
                }.disabled(busy).accessibilityIdentifier("display.pin")
                if let previous = state.previous {
                    Line()
                    Button { dialog = .revert } label: {
                        ListRow("前の表示に戻す", detail: previous.recipe.name, icon: "arrow.uturn.backward")
                    }.disabled(busy).accessibilityIdentifier("display.revert")
                }
            } else {
                Button { load(state.current) } label: {
                    ListRow("変更を破棄", icon: "xmark", arrow: false)
                }.disabled(busy).accessibilityIdentifier("display.discard")
            }
        }
        .padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 8))
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("プリセット").font(.jp(13)).foregroundStyle(Color.softInk)
            ForEach([DisplayRecipe.standard, .pitch, .review], id: \.name) { recipe in
                Button {
                    var value = recipe
                    if store.display != recipe { value.revision = state.nextRevision }
                    stage(DisplaySnapshot(recipe: value, origin: .bundled))
                } label: {
                    HStack {
                        Text(recipe.name).font(.jp(15))
                        Spacer()
                        Text(recipe.startTab).font(.latin(14, light: true))
                        Image(systemName: "arrow.down.left").font(.system(size: 13))
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("display.preset." + recipe.name)
            }
            DisplayControls(draft: controls)
        }.disabled(busy)
    }

    private var exchange: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("設定ファイル").font(.jp(13)).foregroundStyle(Color.softInk)
            Button { importing = true } label: {
                ListRow("ファイルから読み込む", detail: "JSON", icon: "folder")
            }.accessibilityIdentifier("display.import")
            Line()
            Button { receive(nil) } label: {
                ListRow(busy ? "読込み中…" : "配信を確認", detail: "naus.studio", icon: "arrow.clockwise")
            }.accessibilityIdentifier("display.fetch")
            Line()
            Button { exportDraft() } label: {
                ListRow("設定を書き出す", detail: "JSON", icon: "square.and.arrow.up")
            }.accessibilityIdentifier("display.export")
            Text("公開用ファイルには設定名と見出しも含まれます。個人情報は入力しないでください。")
                .font(.jp(12)).foregroundStyle(Color.softInk).padding(.top, 6)
        }.disabled(busy)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Line()
            HStack {
                Text(dirty ? "未適用" : "適用中").font(.jp(12))
                Spacer()
                Text("\(draft.name)　v\(String(draft.revision))").font(.jp(13))
                    .multilineTextAlignment(.trailing).lineLimit(2)
            }
            HStack(spacing: 12) {
                ActionButton("プレビュー", secondary: true) {
                    do { try draft.validate(); isPreviewing = true }
                    catch { store.fail(error.localizedDescription) }
                }.accessibilityIdentifier("display.preview")
                ActionButton("適用") {
                    do { try draft.validate(); dialog = .apply }
                    catch { store.fail(error.localizedDescription) }
                }
                .disabled(!dirty)
                .accessibilityIdentifier("display.apply")
            }
        }
        .disabled(busy)
        .padding(.horizontal, CGFloat(store.display.spacing)).padding(.bottom, 10)
        .frame(maxWidth: 1080).frame(maxWidth: .infinity).background(Color.paper)
    }

    private func commit(_ action: DisplayState.Change) {
        guard !busy, store.changeDisplay(action, expected: generation) else { return }
        load(store.appearance.current)
    }

    private func stage(_ value: DisplaySnapshot) {
        if dirty && pending != value {
            incoming = value
            incomingGeneration = state.generation
            dialog = .discard
        } else {
            load(value)
        }
    }

    private func load(_ value: DisplaySnapshot) {
        generation = state.generation
        origin = value.origin
        draft = value.recipe
        incoming = nil
        message = value == state.current ? nil : "プレビューで確認してから適用できます。"
    }

    private func exportDraft() {
        do {
            document = DisplayDocument(data: try draft.exported())
            exporting = true
        } catch { store.fail(error.localizedDescription) }
    }

    private func receive(_ file: URL?) {
        guard store.canConfigure, !state.pinned, !busy else { return }
        let expected = state.generation
        message = nil
        request = Task { @MainActor in
            defer { request = nil }
            do {
                let bytes: Data
                if let file {
                    bytes = try await Task.detached(priority: .userInitiated) {
                        try DisplayTransport.readFile(file)
                    }.value
                } else {
                    bytes = try await DisplayTransport.fetch()
                }
                try Task.checkCancellation()
                guard store.canConfigure, state.generation == expected, store.path.last == .appearance else { return }
                let checked = try state.staging(bytes, origin: file == nil ? .website : .file, role: store.role)
                stage(checked)
            } catch {
                if !Task.isCancelled && store.canConfigure {
                    store.fail(error.localizedDescription)
                }
            }
        }
    }
}

private struct DisplayDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        _ = try DisplayRecipe.decode(data)
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Real view hierarchy with fresh mock projects and no writes to either persistent store.
private struct AppearancePreview: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var preview: AppStore
    init(recipe: DisplayRecipe) {
        _preview = StateObject(wrappedValue: AppStore(previewing: recipe))
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("プレビュー　見本の案件").font(.jp(13)).foregroundStyle(Color.softInk)
                Spacer()
                Button("閉じる") { dismiss() }.frame(minWidth: 48, minHeight: 44)
                    .accessibilityIdentifier("display.closePreview")
            }
            .padding(.horizontal, 16)
            AppRoot()
                .environmentObject(preview)
                .tint(preview.display.accent == "walnut" ? Color.ink : Color.displayAccent(preview.display.accent))
        }
        .background(Color.paper.ignoresSafeArea())
        .preferredColorScheme(.light)
    }
}
