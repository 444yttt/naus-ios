import SwiftUI

struct StudioLibrary: View {
    @EnvironmentObject private var store: AppStore
    @State private var selection: Piece?
    @State private var adding = false

    var body: some View {
        StudioPage {
            StudioHeading("Library") { adding = true }
            StudioCatalogGrid { selection = $0 }
        }
        .sheet(item: $selection) { piece in
            NavigationStack {
                StudioPage {
                    SectionTitle(piece.name)
                    Photo(piece.image, ratio: 2.2)
                    StudioSpecifications(piece: piece)
                    Fact("仕入先", piece.supplier)
                    Fact("参考単価", piece.unitPrice.yen)
                }
                .background(Color.paper)
                .navigationTitle("Library")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("閉じる") { selection = nil } }
                }
            }
        }
        .sheet(isPresented: $adding) {
            StudioPieceSheet(piece: nil, title: "家具を登録") { item in
                guard store.role == .staff else { return }
                let entries = Samples.pieces + store.catalog.pieces
                let duplicate = entries.contains {
                    $0.sku.localizedCaseInsensitiveCompare(item.sku) == .orderedSame &&
                    $0.supplier.localizedCaseInsensitiveCompare(item.supplier) == .orderedSame
                }
                if duplicate {
                    store.fail("同じ仕入先と品番の家具が登録されています。")
                } else {
                    store.editCatalog { $0.pieces.insert(item, at: 0) }
                }
            }
        }
    }
}

struct StudioSpecifications: View {
    let piece: Piece
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Fact("品番", piece.sku)
            Fact("寸法", piece.dimensions)
            Fact("素材・仕上げ", piece.finish)
            Fact("向き・配置", piece.orientation)
            Fact("数量", piece.quantityText)
        }
    }
}

struct StudioCatalogGrid: View {
    @EnvironmentObject private var store: AppStore
    @State private var query = ""
    @State private var category = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    let choose: (Piece) -> Void

    private var results: [Piece] {
        (store.catalog.pieces + Samples.pieces).filter { item in
            let group = item.image == "lamp" ? 2 : (item.image == "audio" ? 3 : 1)
            let fields = [item.name, item.sku, item.supplier, item.finish]
            return (category == 0 || category == group) &&
                (query.isEmpty || fields.contains { $0.localizedCaseInsensitiveContains(query) })
        }
    }

    var body: some View {
        StudioSearch(text: $query, label: "商品名・品番・仕入先・素材")
        Picker("分類", selection: $category) {
            Text("すべて").tag(0)
            Text("家具").tag(1)
            Text("照明").tag(2)
            Text("音響").tag(3)
        }.pickerStyle(.segmented)
        if results.isEmpty { EmptyNote("該当する商品はありません。") }
        let size: CGFloat = typeSize.isAccessibilitySize ? 255 : 125
        LazyVGrid(columns: [GridItem(.adaptive(minimum: size, maximum: 270), spacing: 24, alignment: .topLeading)],
                  alignment: .leading, spacing: 24) {
            ForEach(results) { item in
                Button { choose(item) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Photo(item.image, ratio: 1.2)
                        Text(item.name).font(.latin(16)).multilineTextAlignment(.leading)
                        Text(item.sku).font(.latin(12)).foregroundStyle(Color.softInk)
                        Text(item.unitPrice.yen).font(.latin(15))
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct StudioPieceSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore
    @State private var item: Piece
    @State private var amount: String
    @State private var count: String
    @State private var deleting = false
    let title: String
    let creating: Bool
    let remove: (() -> Void)?
    let save: (Piece) -> Void

    init(piece: Piece?, title: String, remove: (() -> Void)? = nil, save: @escaping (Piece) -> Void) {
        let item = piece ?? Piece(id: UUID().uuidString, name: "", image: "sofa", sku: "",
                                  dimensions: "", finish: "", orientation: "", quantity: 1,
                                  unit: "台", unitPrice: 0, supplier: "")
        self._item = State(initialValue: item)
        self._amount = State(initialValue: piece == nil ? "" : String(item.unitPrice))
        self._count = State(initialValue: String(item.quantity))
        self.title = title
        self.creating = piece == nil
        self.remove = remove
        self.save = save
    }

    private var duplicate: Bool {
        creating && (store.catalog.pieces + Samples.pieces).contains {
            $0.sku.localizedCaseInsensitiveCompare(item.sku.studioTrim) == .orderedSame &&
            $0.supplier.localizedCaseInsensitiveCompare(item.supplier.studioTrim) == .orderedSame
        }
    }

    private var revised: Piece {
        var result = item
        result.name = item.name.studioTrim
        result.sku = item.sku.studioTrim
        result.supplier = item.supplier.studioTrim
        result.dimensions = item.dimensions.studioTrim
        result.finish = item.finish.studioTrim
        result.orientation = item.orientation.studioTrim
        result.unit = item.unit.studioTrim
        result.unitPrice = Int(amount.studioTrim) ?? 0
        result.quantity = Int(count.studioTrim) ?? 0
        return result
    }

    var body: some View {
        NavigationStack {
            StudioPage {
                Picker("見本画像", selection: $item.image) {
                    Text("ソファ").tag("sofa")
                    Text("テーブル").tag("table")
                    Text("照明").tag("lamp")
                    Text("音響").tag("audio")
                    Text("ファブリック").tag("fabric")
                    Text("石材").tag("stone")
                    Text("ベッド").tag("bedroom")
                }.pickerStyle(.menu)
                Photo(item.image, ratio: 2.6)
                StudioField("商品名", text: $item.name)
                StudioField("品番", text: $item.sku)
                StudioField("寸法（mm）", text: $item.dimensions)
                StudioField("素材・仕上げ・色番", text: $item.finish)
                StudioField("向き・配置", text: $item.orientation)
                StudioField("仕入先", text: $item.supplier)
                HStack(spacing: 24) {
                    StudioField("数量（1〜999）", text: $count).keyboardType(.numberPad)
                    StudioField("単位", text: $item.unit)
                }
                StudioField("参考単価（円）", text: $amount).keyboardType(.numberPad)
                if duplicate {
                    Text("同じ仕入先と品番の家具が登録されています。").font(.jp(13))
                } else if StudioCatalog.validItem(revised) {
                    Fact("小計", revised.total.yen)
                } else {
                    Text("全項目を入力してください。単価は9桁以内の正の整数です。")
                        .font(.jp(13)).foregroundStyle(Color.softInk)
                }
                if remove != nil {
                    Button("この明細を削除", role: .destructive) { deleting = true }.frame(minHeight: 44)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.paper)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard store.role == .staff, StudioCatalog.validItem(revised) else { return }
                        save(revised)
                        dismiss()
                    }
                    .disabled(!StudioCatalog.validItem(revised) || duplicate)
                }
            }
            .confirmationDialog("下書きからこの明細を削除しますか？", isPresented: $deleting,
                                titleVisibility: .visible) {
                Button("明細を削除", role: .destructive) {
                    remove?()
                    dismiss()
                }
            }
        }
    }
}

struct BudgetView: View {
    @EnvironmentObject private var store: AppStore
    @State private var target: Proposal?
    @State private var amount = ""
    private var project: Project { store.project }

    private func budget(_ room: Proposal) -> Int? {
        let key = StudioCatalog.budgetKey(project, room: room.room)
        if let value = store.catalog.budgets[key] { return value }
        return project.id == "ichigaya" && room.room == "Living Room" ? 11_000_000 : nil
    }

    var body: some View {
        StudioPage {
            SectionTitle("家具予算と見積もり")
            Text(project.name).font(.latin(17)).foregroundStyle(Color.softInk)
            if project.current.isEmpty { EmptyNote("公開した提案はありません。") }
            else {
                let rooms = project.current
                VStack(spacing: 16) {
                    ForEach(rooms) { proposal in
                        Fact(proposal.room, proposal.subtotal.yen)
                    }
                    Line()
                    Fact("家具合計", rooms.reduce(0) { $0 + $1.subtotal }.yen)
                    Fact("提案時の加算額（6%）", rooms.reduce(0) { $0 + $1.uplift }.yen)
                    Line()
                    Fact("参考合計", rooms.reduce(0) { $0 + $1.total }.yen)
                    Text("税・配送費別").font(.jp(13)).foregroundStyle(Color.softInk)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                SectionTitle("部屋別予算", detail: "家具小計ベース")
                ForEach(rooms) { proposal in
                    VStack(alignment: .leading, spacing: 12) {
                        let result = budget(proposal)
                        Button {
                            amount = result.map { String($0) } ?? ""
                            target = proposal
                        } label: {
                            ListRow(proposal.room, detail: result?.yen ?? "設定")
                        }
                        if let value = result {
                            Fact(value >= proposal.subtotal ? "予算残額" : "予算超過",
                                 abs(value - proposal.subtotal).yen)
                        }
                        Line()
                    }
                }
            }
        }
        .alert("家具予算の設定", isPresented: Binding(
            get: { target != nil }, set: { if !$0 { target = nil } }
        ), presenting: target) { proposal in
            TextField("円", text: $amount).keyboardType(.numberPad)
            Button("キャンセル", role: .cancel) {}
            Button("保存") {
                guard store.role == .staff, project.current.contains(proposal),
                      let price = Int(amount.studioTrim), (1...999_999_999_999).contains(price)
                else { store.fail("金額を確認してください。"); return }
                let key = StudioCatalog.budgetKey(project, room: proposal.room)
                store.editCatalog { $0.budgets[key] = price }
            }
        } message: { proposal in Text(proposal.room) }
    }
}
