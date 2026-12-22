import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct OrdersView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Page {
            SectionTitle("Orders")
            if store.role == .staff {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(store.projects) { project in
                        Button {
                            store.selectProject(project.id)
                            guard store.project.id == project.id else { return }
                            if project.sale != nil { store.open(.sale) }
                            else if !Sale.eligible(in: project).isEmpty { store.open(.newSale) }
                            else { store.open(.studioProject) }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(project.name).font(.latin(18))
                                HStack {
                                    Text(status(project)).font(.jp(13)).foregroundStyle(Color.softInk)
                                    Spacer()
                                    Image(systemName: "arrow.up.right").font(.system(size: 16, weight: .light))
                                }
                            }
                            .padding(.vertical, 18)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("orders.project.\(project.id)")
                        Line()
                    }
                }
                if let sale = store.project.sale {
                    SalesOrdersList(sale: sale)
                }
                if store.project.sale?.isDelivered != false && !Sale.eligible(in: store.project).isEmpty {
                    ActionButton("\(store.project.name) の正式見積") { store.open(.newSale) }
                }
                SalesHistory()
            } else {
                EmptyNote("Studio専用の画面です。")
            }
        }
    }

    private func status(_ project: Project) -> String {
        if let sale = project.sale { return sale.phaseLabel + "　" + sale.total.yen }
        let count = Sale.eligible(in: project).count
        return count == 0 ? project.stage : "承認済み \(count)室　正式見積"
    }
}

struct NewSaleView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selection = Set<String>()
    @State private var confirm = false

    private var rooms: [Proposal] { Sale.eligible(in: store.project) }
    private var selected: [Proposal] { rooms.filter { selection.contains($0.id) } }
    private var subtotal: Int { selected.reduce(0) { $0 + $1.total } }

    var body: some View {
        Page {
            SectionTitle("正式見積")
            if store.role != .staff {
                EmptyNote("Studio専用の画面です。")
            } else if let sale = store.project.sale, !sale.isDelivered || sale.holdReason != nil {
                ActionButton("現在の手続き") { store.open(.sale) }
            } else if rooms.isEmpty {
                EmptyNote("見積対象の承認済み提案はありません。")
            } else {
                Text(store.project.name).font(.latin(19))
                Fact("購入者", store.project.client)
                VStack(spacing: 0) {
                    ForEach(rooms) { room in
                        SalesCheck(label: "\(room.room)　\(room.revLabel)", value: selection.contains(room.id)) {
                            selection.flip(room.id)
                        }
                        .accessibilityIdentifier("quote.room.\(room.id)")
                        Fact("販売額", room.total.yen).padding(.bottom, 12)
                        Line()
                    }
                }
                if !selection.isEmpty {
                    SalesAmounts(merchandise: subtotal, delivery: Sale.demoDelivery,
                                 tax: (subtotal + Sale.demoDelivery) / 10)
                    Text("見積有効期間 14日　／　配送・設置費は案件単位")
                        .font(.jp(12)).foregroundStyle(Color.softInk)
                    ActionButton("見積を発行") { confirm = true }
                        .disabled(selected.count != selection.count)
                        .accessibilityIdentifier("quote.issue")
                }
            }
        }
        .confirmationDialog("選択した提案を固定し、顧客に見積を公開します。", isPresented: $confirm, titleVisibility: .visible) {
            Button("発行") { issue() }
            Button("戻る", role: .cancel) {}
        }
    }

    private func issue() {
        do {
            var project = store.project
            try project.issueSale(proposalIDs: Array(selection), role: store.role)
            store.update { $0 = project }
            guard store.project.sale?.id == project.sale?.id else { return }
            store.notify("正式見積が届きました", for: .client)
            store.back()
        } catch { store.fail(error.localizedDescription) }
    }
}

struct SaleView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Page {
            SectionTitle("Final Specification")
            if let sale = store.project.sale {
                SalesHeader(sale: sale)
                if let reason = sale.holdReason {
                    SalesResolution(sale: sale, reason: reason)
                }
                if store.role == .client && sale.signature == nil && sale.holdReason == nil {
                    SalesSignature(sale: sale).id(sale.id)
                } else {
                    SalesSnapshot(sale: sale)
                    if store.role == .staff {
                        SalesOperations(sale: sale).id(sale.id)
                    } else if sale.isDelivered {
                        ActionButton("Collection") { store.go(.collection) }
                    }
                }
                if store.role == .staff && sale.isDelivered && sale.holdReason == nil &&
                    !Sale.eligible(in: store.project).isEmpty {
                    ActionButton("次の正式見積") { store.open(.newSale) }
                }
                SalesException(sale: sale)
                SalesHistory()
            } else {
                EmptyNote("現在の正式見積はありません。")
                if store.role == .staff && !Sale.eligible(in: store.project).isEmpty {
                    ActionButton("正式見積") { store.open(.newSale) }
                }
                SalesHistory()
            }
        }
    }
}

private struct SalesHeader: View {
    let sale: Sale
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sale.projectName).font(.latin(20))
            Fact(sale.reference, sale.phaseLabel)
            Fact("購入者", sale.buyer)
            if sale.acceptedAt == nil {
                Fact("申込期限", sale.expiresAt.formatted(date: .numeric, time: .shortened))
            }
            Text("デモ用　実際の契約・送金は行われません。")
                .font(.jp(12)).foregroundStyle(Color.softInk)
        }
    }
}

private struct SalesAmounts: View {
    let merchandise: Int
    let delivery: Int
    let tax: Int
    var body: some View {
        VStack(spacing: 12) {
            Fact("商品合計", merchandise.yen)
            Fact("配送・設置", delivery.yen)
            Fact("消費税（10%）", tax.yen)
            Line()
            HStack(alignment: .firstTextBaseline) {
                Text("税込総額").font(.jp(15))
                Spacer()
                Text((merchandise + delivery + tax).yen).font(.latin(23)).monospacedDigit()
            }
        }
    }
}

private struct SalesLine: View {
    let line: Sale.Line
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 14) {
                Photo(line.piece.image, ratio: 1.1).frame(width: 76)
                VStack(alignment: .leading, spacing: 4) {
                    Text(line.piece.name).font(.latin(17))
                    Text(line.piece.sku).font(.latin(14)).foregroundStyle(Color.softInk)
                    Text(line.piece.quantityText).font(.jp(13))
                }
                Spacer(minLength: 0)
            }
            Fact("寸法", line.piece.dimensions)
            Fact("仕上げ", line.piece.finish)
            Fact("向き", line.piece.orientation)
        }
    }
}

private struct SalesSignature: View {
    @EnvironmentObject private var store: AppStore
    let sale: Sale
    @State private var checked = Set<String>()
    @State private var name = ""
    @State private var consent = false
    @State private var confirm = false

    private var ready: Bool {
        checked == Set(sale.lines.map(\.id)) && consent &&
        name.trimmingCharacters(in: .whitespacesAndNewlines) == sale.buyer &&
        sale.expiresAt >= Date()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(sale.rooms) { room in
                VStack(alignment: .leading, spacing: 16) {
                    SectionTitle(room.room, detail: room.revLabel)
                    ForEach(sale.lines.filter { $0.proposalID == room.id }) { line in
                        SalesLine(line: line)
                        SalesCheck(label: "\(line.piece.name) の仕様を確認", value: checked.contains(line.id)) {
                            checked.flip(line.id)
                        }
                        .accessibilityIdentifier("sale.check.\(line.piece.id)")
                        Line()
                    }
                    Fact("販売額", room.total.yen)
                }
            }
            SalesAmounts(merchandise: sale.merchandise, delivery: sale.delivery, tax: sale.tax)
            SalesTerms(sale: sale)
            SalesCheck(label: "売買条件に同意", value: consent) { consent.toggle() }
                .accessibilityIdentifier("sale.terms")
            VStack(alignment: .leading, spacing: 8) {
                Text("署名（見本）").font(.jp(14))
                TextField(sale.buyer, text: $name)
                    .textContentType(.name).autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(14).background(Color.panel)
                    .accessibilityIdentifier("sale.signer")
                    .accessibilityLabel("契約者名 \(sale.buyer)")
                Text("\(checked.count) / \(sale.lines.count) 点確認済み　署名は購入者名と同じ表記")
                    .font(.jp(12)).foregroundStyle(Color.softInk)
                if sale.expiresAt < Date() {
                    Text("申込期限を過ぎています。見積を取り下げて再発行をご依頼ください。").font(.jp(13))
                }
            }
            ActionButton("購入を申し込む") { confirm = true }.disabled(!ready)
                .accessibilityIdentifier("sale.submit")
        }
        .confirmationDialog("税込 \(sale.total.yen) の申込（見本）", isPresented: $confirm, titleVisibility: .visible) {
            Button("この仕様で申し込む") {
                store.recordSale(.submit(signer: name, confirmed: checked, terms: consent),
                                 expected: sale, notify: "購入申込が届きました")
            }
            Button("訂正", role: .cancel) {}
        }
    }
}

private struct SalesTerms: View {
    let sale: Sale
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Fact("売買条件", sale.termsVersion)
            Text(sale.termsText).font(.jp(14)).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).background(Color.panel)
    }
}

private struct SalesSnapshot: View {
    let sale: Sale
    @EnvironmentObject private var store: AppStore
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(sale.rooms) { room in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(sale.lines.filter { $0.proposalID == room.id }) { line in
                            SalesLine(line: line)
                            Line()
                        }
                        Fact("販売額", room.total.yen)
                    }
                    .padding(.vertical, 12)
                } label: {
                    Text("\(room.room)　\(room.revLabel)").font(.latin(17)).frame(minHeight: 44)
                }
                Line()
            }
            SalesAmounts(merchandise: sale.merchandise, delivery: sale.delivery, tax: sale.tax)
            DisclosureGroup {
                SalesTerms(sale: sale)
            } label: { Text("売買条件").frame(minHeight: 44) }
            if let signature = sale.signature {
                Fact("署名（見本）", signature.name)
                Fact("申込日時", signature.at.formatted(date: .numeric, time: .shortened))
            }
            if let accepted = sale.acceptedAt {
                Fact("契約成立（見本）", accepted.formatted(date: .numeric, time: .shortened))
                Fact("振込期限", accepted.addingTimeInterval(7 * 86_400).formatted(date: .numeric, time: .omitted))
            }
            if let payment = sale.payment {
                Fact("入金照合", payment.amount.yen)
                if let notice = sale.receiptAt {
                    Fact("受領通知", notice.formatted(date: .numeric, time: .shortened))
                    Fact("引渡予定期限", payment.at.addingTimeInterval(120 * 86_400).formatted(date: .numeric, time: .omitted))
                }
            }
            if store.role == .staff {
                DisclosureGroup {
                    ForEach(sale.events.reversed()) { event in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(event.title).font(.jp(14))
                            Text(event.at.formatted(date: .numeric, time: .shortened))
                                .font(.jp(12)).foregroundStyle(Color.softInk)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                    }
                } label: { Text("操作記録").frame(minHeight: 44) }
            }
        }
    }
}

private struct SalesHistory: View {
    @EnvironmentObject private var store: AppStore
    @State private var selected: Sale?

    var body: some View {
        if !store.project.pastSales.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle("過去の見積")
                ForEach(store.project.pastSales.reversed()) { sale in
                    Button { selected = sale } label: {
                        ListRow(sale.reference, detail: sale.phaseLabel)
                    }.buttonStyle(.plain)
                    Line()
                }
            }
            .sheet(item: $selected) { sale in
                NavigationStack {
                    Page {
                        SalesHeader(sale: sale)
                        SalesSnapshot(sale: sale)
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("閉じる") { selected = nil }
                        }
                    }
                }
            }
        }
    }
}

private struct SalesCheck: View {
    let label: String
    let value: Bool
    let toggle: () -> Void
    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: value ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21, weight: .light))
                Text(label).font(.jp(14)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(value ? "確認済み" : "未確認")
        .accessibilityAddTraits(value ? .isSelected : [])
    }
}

private extension Set where Element == String {
    mutating func flip(_ identifier: String) {
        if contains(identifier) { remove(identifier) }
        else { insert(identifier) }
    }
}

private struct SalesOperations: View {
    @EnvironmentObject private var store: AppStore
    let sale: Sale
    @State private var amount = ""
    @State private var reference = ""
    @State private var channel = false
    @State private var access = false
    @State private var checked = Set<String>()
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if sale.signature == nil {
                EmptyNote("顧客による最終仕様の確認待ち")
            } else if sale.acceptedAt == nil {
                ActionButton("受注・承諾通知（見本）") {
                    store.recordSale(.accept, expected: sale, notify: "購入申込を承諾しました（見本）")
                }.disabled(sale.holdReason != nil)
            } else if sale.payment == nil {
                SectionTitle("入金照合")
                TextField("明細番号", text: $reference)
                    .accessibilityIdentifier("sale.reference")
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(12).background(Color.panel)
                TextField("入金額（円）", text: $amount)
                    .accessibilityIdentifier("sale.amount")
                    .keyboardType(.numberPad).padding(12).background(Color.panel)
                Button("見本の銀行明細をセット") {
                    reference = "DEMO-" + sale.reference
                    amount = String(sale.total)
                }.font(.jp(14)).frame(minHeight: 44)
                ActionButton("入金を照合") { matchPayment() }
            } else if sale.receiptAt == nil {
                Fact("明細番号", sale.payment?.reference ?? "")
                ActionButton("受領通知の記録（見本）") {
                    store.recordSale(.notice, expected: sale, notify: "受領通知を発行しました（見本）")
                }
            } else if sale.orders.isEmpty {
                verification
            } else {
                SalesOrdersList(sale: sale)
            }
        }
    }

    private func matchPayment() {
        let bankID = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = amount.replacingOccurrences(of: ",", with: "")
        guard let yen = Int(digits), !bankID.isEmpty else {
            store.fail("明細番号と入金額を入力してください。")
            return
        }
        for p in store.projects {
            if p.sale?.payment?.reference == bankID || p.pastSales.contains(where: { $0.payment?.reference == bankID }) {
                store.fail("照合済みの明細番号です。")
                return
            }
        }
        store.recordSale(.match(amount: yen, reference: bankID), expected: sale, notify: "入金確認済み（見本）")
    }

    private var verification: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("発注前の確認")
            SalesCheck(label: "商談区分・書面・適用期間・撤回の有無を確認", value: channel) {
                channel.toggle()
            }
            SalesCheck(label: "搬入経路と設置寸法を確認", value: access) { access.toggle() }
            Line()
            Text("新品・再販売・直送・納期・保証・取消条件")
                .font(.jp(13)).foregroundStyle(Color.softInk)
            ForEach(sale.suppliers, id: \.self) { name in
                SalesCheck(label: name, value: checked.contains(name)) { checked.flip(name) }
            }
            ActionButton("仕入先別の発注書を作成") { confirming = true }
                .disabled(!channel || !access || checked != Set(sale.suppliers) || sale.holdReason != nil)
                .accessibilityIdentifier("sale.generate")
        }
        .confirmationDialog("署名した仕様から\(sale.suppliers.count)社分を作成します。外部送信はありません。",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("作成") {
                store.recordSale(.generate(checked: checked, channel: channel, access: access), expected: sale)
            }
            Button("戻る", role: .cancel) {}
        }
    }
}

private struct SalesException: View {
    @EnvironmentObject private var store: AppStore
    let sale: Sale
    @State private var issue = ""
    @State private var withdrawing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Line()
            if sale.holdReason == nil {
                DisclosureGroup {
                    TextField("対象の商品・内容", text: $issue, axis: .vertical)
                        .lineLimit(2...6).padding(12).background(Color.panel)
                    ActionButton("申出を記録して保留", secondary: true) {
                        if store.recordSale(.hold(issue), expected: sale, notify: "契約の確認依頼が届きました") {
                            issue = ""
                        }
                    }
                    .disabled(issue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } label: {
                    Text(store.role == .client ? "変更・取消・返金の相談" : "手続きの保留")
                        .font(.jp(14)).frame(minHeight: 44)
                }
            }
            if sale.acceptedAt == nil {
                Button(sale.signature == nil ? "見積の取下げ" : "申込の取下げ", role: .destructive) {
                    withdrawing = true
                }
                .font(.jp(14)).frame(minHeight: 44)
                .confirmationDialog("見積と申込を取り下げます。履歴は保存されます。",
                                    isPresented: $withdrawing, titleVisibility: .visible) {
                    Button("取り下げる", role: .destructive) {
                        store.recordSale(.withdraw, expected: sale, notify: "見積が取り下げられました")
                    }
                    Button("戻る", role: .cancel) {}
                }
            }
        }
    }
}

private struct SalesResolution: View {
    @EnvironmentObject private var store: AppStore
    let sale: Sale
    let reason: String
    @State private var resolution = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("保留中").font(.jp(17))
            if store.role == .staff || sale.events.last(where: { $0.title.hasPrefix("保留　") })?.actor == .client {
                Text(reason).font(.jp(14))
            } else {
                Text("詳細はConciergeでお問い合わせください。").font(.jp(14))
            }
            if store.role == .staff {
                TextField("解決内容と再開の根拠", text: $resolution, axis: .vertical)
                    .lineLimit(2...5).padding(12).background(Color.paper)
                ActionButton("解決を記録して再開") {
                    store.recordSale(.resolve(resolution), expected: sale, notify: "手続きが再開されました")
                }
                .disabled(resolution.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16).background(Color.panel)
    }
}

private struct SalesOrdersList: View {
    @EnvironmentObject private var store: AppStore
    let sale: Sale
    var body: some View {
        if !sale.orders.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("仕入発注", detail: "\(sale.orders.count) 社")
                if sale.hasMismatch {
                    Text("請書に相違があります。再照合まで新規送信・製造承認を保留します。")
                        .font(.jp(14)).foregroundStyle(Color.warm)
                }
                ForEach(sale.orders) { order in
                    Button { store.open(.order(order.id)) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(order.number).font(.latin(13)).foregroundStyle(Color.softInk)
                            ListRow(order.supplier, detail: order.status.rawValue)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Line()
                }
            }
        }
    }
}

struct OrderDetailView: View {
    @EnvironmentObject private var store: AppStore
    let id: String

    var body: some View {
        Page {
            SectionTitle("Purchase Order")
            if store.role == .staff, let sale = store.project.sale,
               let order = sale.orders.first(where: { $0.id == id }) {
                SalesOrderContents(sale: sale, order: order).id(order.id)
            } else {
                EmptyNote("参照できる発注書がありません。")
            }
        }
    }
}

private struct SalesOrderContents: View {
    @EnvironmentObject private var store: AppStore
    let sale: Sale
    let order: Sale.Order
    @State private var exporting = false
    @State private var confirm = false

    private var demonstration: Bool {
        store.isPreview && (store.rehearsalStage == .awaiting || store.rehearsalStage == .mismatch)
            && order.lines.contains(where: { $0.piece.id == "chair" })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Fact(order.number, order.status.rawValue)
            if demonstration {
                ChairCheck(sale: sale, order: order)
                if order.status == .verified || order.status == .released { actions }
            }
            Fact("仕入先", order.supplier)
            Fact("仕様原本", sale.reference)
            Text("見本　外部送信なし").font(.jp(12)).foregroundStyle(Color.softInk)
            Line()
            ForEach(order.lines) { line in
                Text("\(line.room)　Rev. \(line.revision)").font(.latin(15))
                SalesLine(line: line)
                Line()
            }
            if sale.holdReason != nil || sale.hasMismatch {
                Text(sale.hasMismatch ? "請書の再照合が必要です。" : "手続きは保留中です。")
                    .font(.jp(14)).foregroundStyle(Color.warm)
            }
            if !demonstration || order.status == .ready || order.status == .delivered {
                actions
            } else if order.status == .sent || order.status == .mismatch {
                DisclosureGroup {
                    actions
                } label: { Text("請書の手入力・取込").frame(minHeight: 44) }
            }
            if !order.receipts.isEmpty {
                DisclosureGroup {
                    ForEach(order.receipts, id: \.reference) { receipt in
                        Fact(receipt.reference, order.matches(receipt.lines) ? "一致" : "相違あり")
                            .padding(.vertical, 8)
                    }
                } label: { Text("照合履歴").frame(minHeight: 44) }
            }
            ActionButton("仕様明細を書き出す（CSV）", secondary: true) { exporting = true }
        }
        .fileExporter(isPresented: $exporting, document: SalesCSV(value: order.specificationCSV),
                      contentType: .commaSeparatedText, defaultFilename: "DEMO-" + order.number) { result in
            if case .failure(let error) = result {
                let message = error.localizedDescription
                Task { @MainActor in store.fail(message) }
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch order.status {
        case .ready:
            ActionButton("発注送信の見本") { confirm = true }
                .disabled(sale.holdReason != nil || sale.hasMismatch)
                .confirmationDialog("この仕様で発注を記録します。", isPresented: $confirm, titleVisibility: .visible) {
                    Button("記録（見本）") { store.recordSale(.send(order.id), expected: sale) }
                    Button("戻る", role: .cancel) {}
                }
        case .sent, .mismatch:
            SalesAck(sale: sale, order: order).id(order.receipts.count)
        case .verified:
            ActionButton("製造・出荷を承認（見本）") {
                store.recordSale(.release(order.id), expected: sale, notify: "製造・出荷の手配を開始しました")
            }.disabled(sale.holdReason != nil || sale.hasMismatch)
            .accessibilityIdentifier("order.release")
        case .released:
            ActionButton("納品の確認") { confirm = true }
                .accessibilityIdentifier("order.delivery")
                .disabled(sale.holdReason != nil)
                .confirmationDialog("この発注分を全数受領し、Collection に登録します。",
                                    isPresented: $confirm, titleVisibility: .visible) {
                    Button("受領済み") {
                        store.recordSale(.deliver(order.id), expected: sale, notify: "納品分をCollectionに登録しました")
                    }
                    Button("戻る", role: .cancel) {}
                }
        case .delivered:
            Text("Collection 登録済み").font(.jp(14))
        }
    }
}

/// A mock vendor can return different values; editing this reply never mutates the order.
private struct SalesAck: View {
    @EnvironmentObject private var store: AppStore
    let sale: Sale
    let order: Sale.Order
    @State private var reply: [Piece] = []
    @State private var reference = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("注文請書の照合")
            if let previous = order.receipts.last, !order.matches(previous.lines) {
                Text("前回の相違点").font(.jp(14))
                ForEach(order.lines) { expected in
                    if let actual = previous.lines.first(where: { $0.id == expected.id }),
                       actual != expected {
                        Text("\(expected.piece.name)　\(differences(expected.piece, actual.piece))")
                            .font(.jp(13)).foregroundStyle(Color.warm)
                    }
                }
            }
            SalesReplyFiles(sale: sale, order: order)
            Line()
            ActionButton("請書の見本を読み込む", secondary: true) {
                reply = order.lines.map(\.piece)
                reference = "ACK-\(order.number)-\(order.receipts.count + 1)"
            }
            if !reply.isEmpty {
                TextField("請書番号", text: $reference).padding(12).background(Color.panel)
                ForEach(reply.indices, id: \.self) { index in
                    if order.lines.indices.contains(index) {
                        SalesReplyEditor(piece: $reply[index], room: order.lines[index].room)
                    }
                }
                Button("数量違いの見本") {
                    if let alternate = Rehearsal.mismatchedLines(for: order) {
                        reply = alternate.map(\.piece)
                    } else if !reply.isEmpty {
                        reply[0].quantity = order.lines[0].piece.quantity + 1
                    }
                }.font(.jp(14)).frame(minHeight: 44)
                ActionButton("発注書と照合") {
                    let lines = zip(order.lines, reply).map { original, piece in
                        Sale.Line(id: original.id, room: original.room, proposalID: original.proposalID,
                                  revision: original.revision, piece: piece)
                    }
                    store.recordSale(.acknowledge(order.id, reference: reference, lines: lines), expected: sale)
                }
            }
        }
    }

    private func differences(_ expected: Piece, _ actual: Piece) -> String {
        let fields = [("商品", expected.name, actual.name), ("品番", expected.sku, actual.sku),
                      ("数量", expected.quantityText, actual.quantityText),
                      ("寸法", expected.dimensions, actual.dimensions),
                      ("仕上げ", expected.finish, actual.finish),
                      ("向き", expected.orientation, actual.orientation)]
        return fields.filter { $0.1 != $0.2 }
            .map { "\($0.0)　発注 \($0.1) ／ 請書 \($0.2)" }.joined(separator: "\n")
    }
}

private struct SalesReplyFiles: View {
    @EnvironmentObject private var store: AppStore
    let sale: Sale
    let order: Sale.Order
    @State private var template: SalesReplyDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var reading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Fact("請書の版", "Rev. \(order.receipts.count + 1)")
            ActionButton("請書ひな形を書き出す（JSON）", secondary: true) {
                do {
                    template = try SalesReplyDocument(data: order.replyTemplate(role: store.role))
                    exporting = true
                } catch { store.fail(error.localizedDescription) }
            }
            .fileExporter(isPresented: $exporting, document: template, contentType: .json,
                          defaultFilename: "REPLY-\(order.number)-\(order.receipts.count + 1)") { result in
                if case .failure(let error) = result {
                    let message = error.localizedDescription
                    Task { @MainActor in store.fail(message) }
                }
            }
            ActionButton(reading ? "照合中" : "請書を取り込んで照合（JSON）") { importing = true }
                .disabled(reading)
                .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                    Task { @MainActor in
                        do { try await load(result.get()) }
                        catch { store.fail(error.localizedDescription) }
                    }
                }
            Text("現行版のみ・1 MB以下。訂正時は新しいひな形を使用。")
                .font(.jp(12)).foregroundStyle(Color.softInk)
        }
    }

    @MainActor
    private func load(_ url: URL) async throws {
        guard !reading, store.role == .staff else { return }
        reading = true
        defer { reading = false }
        let bytes = try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try Sale.Order.readReplyFile(url)
        }.value
        guard store.role == .staff, store.project.sale?.id == sale.id else { return }
        let action = try order.replyAction(from: bytes, role: store.role)
        store.recordSale(action, expected: sale)
    }
}

private struct SalesReplyDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents, bytes.count <= Sale.Order.maxReplyBytes
        else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct SalesReplyEditor: View {
    @Binding var piece: Piece
    let room: String
    var body: some View {
        DisclosureGroup {
            VStack(spacing: 12) {
                details("品番", $piece.sku)
                details("寸法", $piece.dimensions)
                details("仕上げ", $piece.finish)
                details("向き", $piece.orientation)
                Stepper("数量　\(piece.quantityText)", value: $piece.quantity, in: 1...1001)
            }
            .padding(14).background(Color.panel)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(room).font(.latin(13)).foregroundStyle(Color.softInk)
                Text("\(piece.name)　\(piece.quantityText)").font(.jp(15))
            }
            .frame(minHeight: 44)
        }
    }

    private func details(_ title: String, _ binding: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.jp(13)).foregroundStyle(Color.softInk)
            TextField(title, text: binding, axis: .vertical).padding(10).background(Color.paper)
        }
    }
}

private struct SalesCSV: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    let value: String
    init(value: String) { self.value = value }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents, let text = String(data: bytes, encoding: .utf8)
        else { throw CocoaError(.fileReadCorruptFile) }
        value = text
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(value.utf8))
    }
}

/// Presenter shortcut. The same Sale reducer handles each receipt, including all approval guards.
private struct ChairCheck: View {
    @Environment(\.dynamicTypeSize) private var type
    @EnvironmentObject private var store: AppStore
    let sale: Sale
    let order: Sale.Order

    var body: some View {
        if let expected = order.lines.first(where: { $0.piece.id == "chair" }) {
            let reported = order.receipts.last?.lines.first { $0.id == expected.id }
            VStack(alignment: .leading, spacing: 15) {
                Fact("ダイニングチェア", expected.piece.sku)
                let different = reported.map { $0.piece.quantity != expected.piece.quantity } ?? false
                let layout = type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                layout {
                    comparison("発注書", expected.piece.quantityText, id: "demo.ordered")
                    comparison("注文請書", reported?.piece.quantityText ?? "未着", id: "demo.received", highlight: different)
                }
                Line()
                switch order.status {
                case .sent:
                    if Rehearsal.mismatchedLines(for: order) != nil {
                        ActionButton("数量違いの請書を照合") { check() }
                            .accessibilityIdentifier("demo.compareWrong")
                    }
                case .mismatch:
                    Label("製造承認を保留中", systemImage: "pause.circle")
                        .font(.jp(16)).foregroundStyle(Color.displayAccent("clay"))
                        .accessibilityIdentifier("demo.hold")
                    ActionButton("訂正した請書を再照合") { check() }
                        .accessibilityIdentifier("demo.correct")
                case .verified:
                    Label("発注仕様と一致", systemImage: "checkmark.circle")
                        .font(.jp(16)).foregroundStyle(Color.displayAccent("olive"))
                        .accessibilityIdentifier("demo.verified")
                case .released, .delivered:
                    Label(order.status.rawValue, systemImage: "checkmark.circle")
                        .font(.jp(16)).accessibilityIdentifier("demo.released")
                case .ready: EmptyView()
                }
            }
            .padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 8))
        }
    }
    private func comparison(_ label: String, _ count: String, id: String, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.jp(13)).foregroundStyle(Color.softInk)
            Text(count).font(.jp(24))
                .foregroundStyle(highlight ? Color.displayAccent("clay") : Color.ink)
                .accessibilityIdentifier(id)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func check() {
        store.rehearseChairReceipt(orderID: order.id, expected: sale)
    }
}
