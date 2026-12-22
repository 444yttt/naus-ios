import SwiftUI

struct ProposalEditor: View {
    let id: String
    @EnvironmentObject private var store: AppStore
    @State private var session: StudioEdit?
    @State private var problem: String?

    var body: some View {
        Group {
            if let session, session.projectID == store.project.id, store.role == .staff {
                StudioWorkingCopy(session: session)
            } else if let problem {
                Page {
                    SectionTitle("編集できません")
                    EmptyNote(problem)
                    ActionButton("戻る", secondary: true) { store.back() }
                }
            } else {
                ProgressView()
            }
        }
        .onAppear {
            guard session == nil else { return }
            do {
                session = try StudioEdit(project: store.project, id: id, role: store.role)
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

private struct StudioWorkingCopy: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var session: StudioEdit
    @State private var editLine: Piece?
    @State private var library = false
    @State private var duplicate = false
    @State private var preview = false
    @State private var removeDraft = false
    @State private var completed = false
    @State private var receipt: Proposal?
    @State private var previewError: String?

    init(session: StudioEdit) { _session = State(initialValue: session) }

    private var draft: Proposal { session.draft }
    private var canSave: Bool { !draft.room.studioTrim.isEmpty && !completed }
    private var canPublish: Bool { canSave && !draft.items.isEmpty }

    var body: some View {
        if let receipt {
            StudioPage {
                SectionTitle("提案を公開しました")
                Photo(receipt.image, ratio: 2.35)
                Fact("公開先", store.project.client)
                Fact(receipt.room, receipt.revLabel)
                Fact("参考合計", receipt.total.yen)
                ActionButton("公開中の提案") {
                    store.back()
                    if case .proposal? = store.path.last { store.back() }
                    store.open(.proposal(receipt.id))
                }
                ActionButton("案件に戻る", secondary: true) {
                    store.back()
                    if case .proposal? = store.path.last { store.back() }
                    store.open(.studioProject)
                }
            }
        } else {
            editor
        }
    }

    private var editor: some View {
        StudioPage {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(draft.room.studioTrim.isEmpty ? "New proposal" : draft.room,
                             detail: draft.revLabel)
                Text(store.project.name + "  /  下書き").font(.jp(13)).foregroundStyle(Color.softInk)
            }
            if let base = session.base, !base.feedback.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("変更依頼").font(.jp(13)).foregroundStyle(Color.softInk)
                    Text(base.feedback).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 8))
            }
            if width == .regular && !typeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 24) {
                    fields
                    actions.frame(maxWidth: 285)
                }
            } else {
                fields
                actions
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(item: $editLine) { original in
            StudioPieceSheet(piece: original, title: "明細の編集", remove: {
                session.draft.items.removeAll { $0.id == original.id }
            }) { item in
                if let i = session.draft.items.firstIndex(where: { $0.id == item.id }) {
                    session.draft.items[i] = item
                }
            }
        }
        .sheet(isPresented: $library) { picker }
        .sheet(isPresented: $preview) {
            StudioPreview(draft: draft, client: store.project.client,
                          replacesApproval: session.base?.status == .approved,
                          error: previewError, publish: { save(publish: true) })
        }
        .confirmationDialog("この下書きを削除しますか？", isPresented: $removeDraft, titleVisibility: .visible) {
            Button("下書きを削除", role: .destructive) {
                guard store.role == .staff, store.project.id == session.projectID,
                      let saved = session.saved, store.project.drafts.contains(saved) else {
                    store.fail(StudioProblem.stale.localizedDescription)
                    return
                }
                store.update { $0.drafts.removeAll { $0.id == saved.id } }
                if store.project.id == session.projectID,
                   !store.project.drafts.contains(where: { $0.id == saved.id }) {
                    store.back()
                }
            }
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 20) {
            if session.base == nil {
                StudioField("部屋名", text: $session.draft.room)
            }
            Picker("見本画像", selection: $session.draft.image) {
                Text("Living Room").tag("living")
                Text("Dining Room").tag("dining")
                Text("Bedroom").tag("bedroom")
            }
            .pickerStyle(.menu)
            .frame(minHeight: 44)
            ActionButton("家具ライブラリ", secondary: true) { library = true }
                .disabled(draft.items.count >= 100)
            if draft.items.isEmpty { EmptyNote("家具を追加してください。") }
            ForEach(draft.items) { piece in
                Button { editLine = piece } label: {
                    StudioPieceRow(item: piece)
                }.buttonStyle(.plain)
                Line()
            }
            Text("提案メモ").font(.jp(13)).foregroundStyle(Color.softInk)
            TextField("顧客に表示する内容", text: $session.draft.summary, axis: .vertical)
                .lineLimit(2...8)
            Line()
        }
    }

    private var actions: some View {
        VStack(spacing: 16) {
            StudioTotal(proposal: draft)
            ActionButton("公開前の確認") {
                previewError = nil
                preview = true
            }
            .disabled(!canPublish)
            .accessibilityIdentifier("studio.preview")
            ActionButton("下書き保存", secondary: true) { save(publish: false) }
                .disabled(!canSave)
            if session.saved != nil {
                Button("下書きを削除", role: .destructive) { removeDraft = true }
                    .font(.jp(14)).frame(minHeight: 44)
            }
        }
    }

    private var picker: some View {
        NavigationStack {
            StudioPage {
                StudioCatalogGrid { item in
                    if let old = draft.items.first(where: { $0.sku == item.sku && $0.supplier == item.supplier }),
                       old.finish == item.finish && old.orientation == item.orientation {
                        duplicate = true
                        return
                    }
                    var copy = item
                    copy.id = UUID().uuidString
                    session.draft.items.append(copy)
                    library = false
                }
            }
            .background(Color.paper)
            .navigationTitle("家具の追加")
            .alert("同じ仕様の家具が追加済みです", isPresented: $duplicate) {
                Button("明細に戻る") { library = false }
                Button("閉じる", role: .cancel) {}
            } message: {
                Text("追加分は提案明細の数量に反映してください。")
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("閉じる") { library = false } }
            }
        }
    }

    private func save(publish: Bool) {
        guard !completed else { return }
        let project = store.project
        var next = project
        do {
            try session.commit(to: &next, publish: publish, role: store.role)
            store.update { current in
                current.proposals = next.proposals
                current.drafts = next.drafts
            }
            // Asset and sale data belong to other workflows and are never overwritten here.
            guard store.project.id == next.id, store.project.drafts == next.drafts,
                  store.project.proposals == next.proposals else {
                if publish { previewError = "保存できませんでした。編集に戻って再度お試しください。" }
                return
            }
            completed = true
            if publish {
                store.notify(draft.room.studioTrim + "  /  " + draft.revLabel + " を公開", for: .client)
                preview = false
                receipt = store.project.proposals.first { $0.id == draft.id }
            } else {
                store.back()
            }
        } catch {
            if publish { previewError = error.localizedDescription }
            else { store.fail(error.localizedDescription) }
        }
    }
}

private struct StudioPieceRow: View {
    let item: Piece
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        HStack(spacing: 14) {
            if !typeSize.isAccessibilitySize {
                Photo(item.image, ratio: 1.22).frame(width: 76)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(item.name).font(.latin(16))
                Text(item.quantityText + "  /  " + item.finish)
                    .font(.jp(12)).foregroundStyle(Color.softInk)
                Text(item.total.yen).font(.latin(15))
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote)
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
    }
}

private struct StudioTotal: View {
    let proposal: Proposal
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Fact("家具小計", proposal.subtotal.yen)
            Fact("加算額（6%）", proposal.uplift.yen)
            Line()
            Fact("参考合計", proposal.total.yen)
            Text("税・配送費別").font(.jp(12)).foregroundStyle(Color.softInk)
        }
        .padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct StudioPreview: View {
    let draft: Proposal
    let client: String
    let replacesApproval: Bool
    let error: String?
    let publish: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            StudioPage {
                SectionTitle(draft.room.studioTrim, detail: draft.revLabel)
                Fact("公開先", client)
                Photo(draft.image, ratio: 1.95)
                if !draft.summary.studioTrim.isEmpty { Text(draft.summary.studioTrim) }
                ForEach(draft.items) { item in
                    VStack(alignment: .leading, spacing: 14) {
                        Text(item.name).font(.latin(20))
                        StudioSpecifications(piece: item)
                        Fact("小計", item.total.yen)
                        Line()
                    }
                }
                StudioTotal(proposal: draft)
                if replacesApproval {
                    Text("承認済みの旧版は履歴に移ります。新版の承認が必要です。").font(.jp(14))
                }
                if let error { EmptyNote(error) }
                ActionButton("この提案を公開", action: publish)
                    .disabled(error != nil)
                    .accessibilityIdentifier("studio.publish")
            }
            .background(Color.paper)
            .navigationTitle("公開前の確認")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("編集に戻る") { dismiss() } }
            }
        }
    }
}
