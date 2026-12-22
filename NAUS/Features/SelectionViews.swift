import SwiftUI
import Foundation

// These filters describe responses to individual rooms. A sale can span many rooms.
private enum SelectionFilter: String, CaseIterable {
    case pending, approved, archive

    func title(count: Int) -> String {
        switch self {
        case .pending: return "確認待ち \(count)"
        case .approved: return "承認済み"
        case .archive: return "過去の提案"
        }
    }
}

struct SelectionView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var filter: SelectionFilter = .pending

    var body: some View {
        Page {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle("Selection")
                filters
            }
            switch filter {
            case .pending:
                if store.project.pending.isEmpty {
                    EmptyNote("確認待ちの提案はありません")
                    if !store.project.approved.isEmpty {
                        Button { select(.approved) } label: {
                            ListRow("承認済み", detail: "\(store.project.approved.count)件")
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    ProposalTiles(entries: store.project.pending)
                }
                let requests = store.project.current.filter { $0.status == .changes }
                if !requests.isEmpty {
                    ProposalIndex(title: "変更依頼中", entries: requests)
                }
            case .approved:
                if let sale = store.project.sale {
                    Button { store.open(.sale) } label: {
                        ListRow(sale.isDelivered ? "契約内容" : "購入手続き", detail: sale.phaseLabel, icon: "doc.text")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("selection.sale")
                } else if !store.project.pastSales.isEmpty {
                    Button { store.open(.sale) } label: {
                        ListRow("過去の見積", detail: "\(store.project.pastSales.count)件", icon: "doc.text")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("selection.history")
                }
                if store.project.approved.isEmpty {
                    EmptyNote("承認済みの提案はありません")
                } else {
                    ProposalTiles(entries: store.project.approved)
                }
            case .archive:
                let previous = store.project.proposals.filter { $0.status == .archived }
                if previous.isEmpty {
                    EmptyNote("過去の提案はありません")
                } else {
                    ProposalIndex(title: nil, entries: previous)
                }
            }
        }
    }

    private func select(_ newValue: SelectionFilter) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
            filter = newValue
        }
    }

    private var filters: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 6))
            : AnyLayout(HStackLayout(spacing: typeSize > .large ? 6 : CGFloat(store.display.spacing)))
        return layout {
            ForEach(SelectionFilter.allCases, id: \.self) { item in
                Button { select(item) } label: {
                    Text(item.title(count: store.project.pending.count))
                        .font(.jp(14))
                        .foregroundStyle(item == filter ? Color.ink : Color.softInk)
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Color.ink).frame(width: 28, height: 1.5)
                                .opacity(item == filter ? 1 : 0)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == filter ? .isSelected : [])
                .accessibilityIdentifier("selection.\(item.rawValue)")
            }
        }
    }
}

private struct ProposalTiles: View {
    let entries: [Proposal]
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize
    private var gap: CGFloat { CGFloat(store.display.spacing) }

    var body: some View {
        if typeSize.isAccessibilitySize || store.display.selection == "compact" {
            ProposalIndex(title: nil, entries: entries)
        } else if store.display.selection == "gallery" {
            VStack(spacing: gap) {
                ForEach(entries) { proposal in
                    tile(proposal, large: true)
                }
            }
        } else if let first = entries.first {
            VStack(spacing: gap) {
                tile(first, large: true)
                if entries.count > 1 {
                    let pair = entries.count > 2 && (width == .regular || typeSize <= .extraLarge)
                    let columns = Array(repeating: GridItem(.flexible(), spacing: gap), count: pair ? 2 : 1)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: gap) {
                        ForEach(entries.dropFirst()) { proposal in
                            tile(proposal, large: !pair)
                        }
                    }
                }
            }
        }
    }

    private func tile(_ proposal: Proposal, large: Bool) -> some View {
        let tablet = width == .regular
        let standard: CGFloat = tablet ? (large ? 3.07 : 2.10) : (large ? 1.5 : 0.94)
        let ratio: CGFloat = store.display.selection == "gallery" ? (tablet ? 1.92 : 1.25) : standard
        return Button { store.open(.proposal(proposal.id)) } label: {
            VStack(alignment: .leading, spacing: 10) {
                Photo(proposal.image, ratio: ratio)
                    .overlay {
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.63)],
                            startPoint: UnitPoint(x: 0.5, y: 0.42),
                            endPoint: .bottom
                        )
                    }
                    .overlay(alignment: .bottomLeading) {
                        HStack(spacing: 6) {
                            Text(proposal.room).font(.latin(large ? 23 : (tablet ? 19 : 16), light: true))
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: large ? 18 : 14, weight: .light))
                        }
                        .foregroundStyle(.white)
                        .padding(large || tablet ? 18 : 14)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                ViewThatFits(in: .horizontal) {
                    if tablet {
                        HStack(spacing: 10) {
                            revision(proposal)
                            Spacer(minLength: 0)
                            Text("参考合計").font(.jp(12)).foregroundStyle(Color.softInk).fixedSize()
                            price(proposal, large: large)
                        }
                    }
                    HStack(spacing: 4) {
                        revision(proposal)
                        Spacer(minLength: 0)
                        price(proposal, large: large)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        revision(proposal)
                        price(proposal, large: large)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(proposal.room)、\(proposal.revLabel)、参考合計 \(proposal.total.yen)")
        .accessibilityIdentifier("selection.proposal.\(proposal.id)")
    }

    private func revision(_ proposal: Proposal) -> some View {
        Text(proposal.revLabel).font(.latin(12, light: true)).foregroundStyle(Color.softInk)
            .fixedSize(horizontal: true, vertical: false)
    }

    private func price(_ proposal: Proposal, large: Bool) -> some View {
        Text(proposal.total.yen).font(.latin(large ? 15 : 14))
            .fixedSize(horizontal: true, vertical: false)
    }
}

private struct ProposalIndex: View {
    let title: String?
    let entries: [Proposal]
    @EnvironmentObject private var store: AppStore
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(title).font(.jp(14)).foregroundStyle(Color.softInk).padding(.bottom, 12)
            }
            ForEach(entries) { proposal in
                Line()
                Button { store.open(.proposal(proposal.id)) } label: {
                    HStack(spacing: 14) {
                        if !typeSize.isAccessibilitySize {
                            Photo(proposal.image, ratio: 1.2).frame(width: 68)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(proposal.room).font(.latin(18, light: true))
                            Text(proposal.revLabel).font(.latin(13)).foregroundStyle(Color.softInk)
                            Text(proposal.total.yen).font(.latin(14))
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.softInk)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("selection.proposal.\(proposal.id)")
            }
            Line()
        }
    }
}

struct ProposalView: View {
    let id: String
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var decision: ProposalDecision?

    var body: some View {
        Page {
            if let proposal = store.project.proposals.first(where: { $0.id == id }) {
                content(proposal)
            } else {
                EmptyNote("この提案は現在表示できません")
            }
        }
        .sheet(item: $decision) { task in
            ProposalDecisionView(task: task)
        }
    }

    private func content(_ proposal: Proposal) -> some View {
        let wide = width == .regular && typeSize <= .large
        let layout = wide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
        return layout {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(proposal.room, detail: "\(proposal.revLabel)　\(proposal.status.label)")
                Button { store.open(.gallery(proposal.image)) } label: {
                    Photo(proposal.image, ratio: wide ? 1.22 : 2.2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(proposal.room)のイメージを拡大")
                if !proposal.summary.isEmpty {
                    Text(proposal.summary).font(.jp(13)).foregroundStyle(Color.softInk)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 14) {
                    ForEach(proposal.items) { piece in
                        ProposalPieceRow(proposalID: proposal.id, piece: piece)
                    }
                }
                ProposalAmounts(proposal: proposal)
                if !proposal.feedback.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("変更依頼").font(.jp(13)).foregroundStyle(Color.softInk)
                        Text(proposal.feedback).font(.jp(15)).textSelection(.enabled)
                    }
                }
                actions(proposal)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func actions(_ proposal: Proposal) -> some View {
        if proposal.status == .archived {
            if let latest = store.project.current.first(where: { $0.room == proposal.room }) {
                Button { store.open(.proposal(latest.id)) } label: {
                    ListRow("現行の提案", detail: latest.revLabel)
                }
                .buttonStyle(.plain)
            }
        } else if let sale = store.project.sale, sale.proposalIDs.contains(id) {
            let title = store.role == .staff || sale.isDelivered ? "契約内容" : "購入手続き"
            ActionButton(title, secondary: store.role == .staff) { store.open(.sale) }
        } else if let completed = store.project.pastSales.first(where: { $0.isDelivered && $0.proposalIDs.contains(id) }) {
            Fact("納品済み", completed.reference)
        } else if store.role == .staff {
            let resume = store.project.drafts.contains { $0.room == proposal.room }
            ActionButton(resume ? "下書きを編集" : "改訂案を作成", secondary: true) { store.open(.editor(id)) }
        } else if proposal.status == .pending && !store.isLocked(id) {
            ProposalControls(
                secondary: "変更を依頼", secondaryID: "proposal.change",
                primary: "承認内容の確認", primaryID: "proposal.review",
                cancel: { decision = ProposalDecision(projectID: store.project.id, proposal: proposal, change: true) },
                confirm: { decision = ProposalDecision(projectID: store.project.id, proposal: proposal, change: false) }
            )
        }
    }
}

private struct ProposalPieceRow: View {
    let proposalID: String
    let piece: Piece
    @EnvironmentObject private var store: AppStore
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button { store.open(.piece(proposalID, piece.id)) } label: {
            HStack(spacing: 12) {
                if !typeSize.isAccessibilitySize {
                    Photo(piece.image, ratio: 58.0 / 46.0).frame(width: 58)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(piece.name).font(.latin(16))
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.softInk)
                    }
                    Text(piece.quantityText).font(.jp(12)).foregroundStyle(Color.softInk)
                    if typeSize > .extraLarge {
                        Text(piece.total.yen).font(.latin(15))
                    }
                }
                Spacer(minLength: 0)
                if typeSize <= .extraLarge {
                    Text(piece.total.yen).font(.latin(15)).fixedSize()
                }
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(piece.name)、\(piece.quantityText)、\(piece.total.yen)")
        .accessibilityIdentifier("proposal.piece.\(piece.id)")
    }
}

struct PieceView: View {
    let proposalID: String
    let pieceID: String
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Page {
            if let proposal = store.project.proposals.first(where: { $0.id == proposalID }),
               let piece = proposal.items.first(where: { $0.id == pieceID }) {
                SectionTitle(piece.name)
                let wide = width == .regular && typeSize <= .large
                let layout = wide
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
                layout {
                    Photo(piece.image, ratio: wide ? 1.1 : 1.65)
                        .accessibilityLabel(piece.name)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("\(proposal.room)  /  \(proposal.revLabel)")
                            .font(.latin(15, light: true)).foregroundStyle(Color.softInk)
                        Line()
                        Fact("品番", piece.sku)
                        Fact("寸法", piece.dimensions)
                        Fact("仕上げ", piece.finish)
                        if !piece.orientation.isEmpty {
                            Fact("向き", piece.orientation)
                        }
                        Line()
                        Fact("数量", piece.quantityText)
                        Fact("参考単価", piece.unitPrice.yen)
                        Fact("小計", piece.total.yen)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                EmptyNote("この家具は現在表示できません")
            }
        }
    }
}

private struct ProposalAmounts: View {
    let proposal: Proposal

    var body: some View {
        VStack(spacing: 10) {
            Line()
            Fact("家具合計", proposal.subtotal.yen)
            Fact("参考加算額（6%）", proposal.uplift.yen)
            Line()
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("参考合計").font(.jp(15)).fixedSize()
                    Spacer(minLength: 10)
                    total.fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("参考合計").font(.jp(15))
                    total
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var total: some View {
        Text(proposal.total.yen).font(.latin(23, light: true))
    }
}

private struct ProposalControls: View {
    let secondary: String
    let secondaryID: String
    let primary: String
    let primaryID: String
    var disabled = false
    let cancel: () -> Void
    let confirm: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize > .extraLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 18))
        layout {
            Button(action: cancel) {
                Text(secondary).font(.jp(14))
                    .frame(minWidth: 90, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(secondaryID)
            ActionButton(primary) { confirm() }
                .disabled(disabled)
                .accessibilityIdentifier(primaryID)
        }
    }
}

private struct ProposalDecision: Identifiable {
    let id = UUID()
    let projectID: String
    let proposal: Proposal
    let change: Bool
}

private struct ProposalDecisionView: View {
    let task: ProposalDecision
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var feedback = ""
    @State private var submitted = false
    @State private var stale = false

    var body: some View {
        Page {
            if submitted {
                Image(systemName: "checkmark.circle").font(.system(size: 32, weight: .light))
                    .accessibilityHidden(true)
                SectionTitle(task.change ? "変更を依頼しました" : "提案を承認しました")
                Fact(task.proposal.room, task.proposal.revLabel)
                if task.change {
                    Text(trimmed)
                } else {
                    Fact("参考合計", task.proposal.total.yen)
                }
                ActionButton("完了") { dismiss() }
                    .accessibilityIdentifier("proposal.done")
            } else if stale {
                EmptyNote("この提案には回答できません。最新の提案をご確認ください。")
                ActionButton("閉じる") { dismiss() }
            } else {
                SectionTitle(task.change ? "変更の依頼" : "提案の承認")
                if !task.change {
                    Photo(task.proposal.image, ratio: 1.67)
                }
                SectionTitle(task.proposal.room, detail: task.proposal.revLabel)
                if task.change {
                    TextField("変更したい内容", text: $feedback, axis: .vertical)
                        .font(.jp(16))
                        .lineLimit(4...9)
                        .padding(16)
                        .background(Color.panel, in: RoundedRectangle(cornerRadius: 6))
                        .focused($focused)
                        .accessibilityIdentifier("proposal.feedback")
                        .onAppear { focused = true }
                } else {
                    ProposalAmounts(proposal: task.proposal)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("この承認では発注されません。").font(.jp(14))
                        Text("税・配送費を含む最終見積もりと契約条件は、購入申込の前にご確認いただけます。")
                            .font(.jp(13)).foregroundStyle(Color.softInk)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !submitted && !stale {
                ProposalControls(
                    secondary: "戻る", secondaryID: "proposal.cancel",
                    primary: task.change ? "変更を依頼" : "この提案を承認",
                    primaryID: task.change ? "proposal.submitChange" : "proposal.confirm",
                    disabled: task.change && trimmed.isEmpty,
                    cancel: { dismiss() }, confirm: submit
                )
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(Color.paper)
            }
        }
        .background(Color.paper.ignoresSafeArea())
        .foregroundStyle(Color.ink)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(!submitted && !stale && !trimmed.isEmpty)
    }

    private var trimmed: String {
        feedback.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Confirm the exact snapshot shown in this sheet. Never approve a superseding version.
    private func submit() {
        guard !submitted, !stale, !task.change || !trimmed.isEmpty else { return }
        focused = false
        let role = store.role
        guard role == .client, store.project.id == task.projectID else {
            stale = true
            return
        }
        let note = task.change ? trimmed : nil
        var accepted = false
        store.update { project in
            accepted = project.decide(task.proposal, role: role, feedback: note)
        }
        guard accepted,
              store.project.proposals.first(where: { $0.id == task.proposal.id })?.status == (task.change ? .changes : .approved)
        else {
            stale = true
            return
        }
        submitted = true
        let result = task.change ? "変更依頼" : "承認済み"
        store.notify("\(task.proposal.room) · \(task.proposal.revLabel)　\(result)", for: .staff)
    }
}
