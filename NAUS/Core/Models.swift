import Foundation

enum Role: String, Codable { case client, staff }

enum ReviewStatus: String, Codable {
    case pending, approved, changes, archived
    var label: String {
        switch self {
        case .pending: return "確認待ち"
        case .approved: return "承認済み"
        case .changes: return "変更依頼済み"
        case .archived: return "過去の提案"
        }
    }
}

struct Piece: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var image: String
    var sku: String
    var dimensions: String
    var finish: String
    var orientation: String
    var quantity: Int
    var unit: String
    var unitPrice: Int
    var supplier: String
    var total: Int { quantity * unitPrice }
    var quantityText: String { "\(quantity)\(unit)" }
}

struct Proposal: Identifiable, Codable, Hashable {
    var id: String
    var room: String
    var image: String
    var revision: Int
    var summary: String
    var items: [Piece]
    var status: ReviewStatus
    var feedback: String
    var subtotal: Int { items.reduce(0) { $0 + $1.total } }
    // 参考金額のみ。正式な見積で同額を再加算しない。
    var uplift: Int { subtotal * 6 / 100 }
    var total: Int { subtotal + uplift }
    var revLabel: String { "Revision " + String(format: "%02d", revision) }
}

struct Project: Identifiable, Codable {
    var id: String = UUID().uuidString
    var name: String
    var client: String
    var designer: String
    var proposals: [Proposal] = []
    var drafts: [Proposal] = []
    var sale: Sale? = nil
    var care: CareData = CareData()
    var pastSales: [Sale] = []
    var current: [Proposal] { proposals.filter { $0.status != .archived } }
    var pending: [Proposal] { proposals.filter { $0.status == .pending } }
    var approved: [Proposal] { proposals.filter { $0.status == .approved } }
    var image: String { current.first?.image ?? "living" }
    var stage: String {
        if let sale { return sale.phaseLabel }
        if current.contains(where: { $0.status == .changes }) { return "提案調整中" }
        if !pending.isEmpty { return "提案確認中" }
        if !approved.isEmpty { return "提案承認済み" }
        return "設計中"
    }
    var nextStage: String { sale?.nextLabel ?? (current.isEmpty ? "家具の選定" : "契約・発注") }

    func isLocked(_ id: String) -> Bool {
        sale?.proposalIDs.contains(id) == true ||
        pastSales.contains { $0.isDelivered && $0.proposalIDs.contains(id) }
    }

    /// Recheck the exact version shown at confirmation. A retry never changes a prior decision.
    @discardableResult
    mutating func decide(_ expected: Proposal, role: Role, feedback: String? = nil) -> Bool {
        guard role == .client, expected.status == .pending, !expected.items.isEmpty,
              !isLocked(expected.id),
              let index = proposals.firstIndex(where: { $0.id == expected.id }),
              proposals[index] == expected else { return false }
        if let feedback {
            let reason = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !reason.isEmpty else { return false }
            proposals[index].status = .changes
            proposals[index].feedback = reason
        } else {
            proposals[index].status = .approved
            proposals[index].feedback = ""
        }
        return true
    }
}

extension Int {
    var yen: String { "¥" + formatted(.number.locale(Locale(identifier: "ja_JP"))) }
}

enum Samples {
    static let pieces: [Piece] = [
        Piece(id: "sofa", name: "Modular Sofa", image: "sofa", sku: "SF-301-L",
              dimensions: "W 3,000 × D 1,800 × H 750 mm", finish: "Greige / Fabric 032",
              orientation: "正面から見て左カウチ", quantity: 1, unit: "台", unitPrice: 3_200_000, supplier: "Forma"),
        Piece(id: "coffee", name: "Coffee Table", image: "table", sku: "CT-120",
              dimensions: "W 1,200 × D 700 × H 330 mm", finish: "Travertine / Honed",
              orientation: "長辺をソファと平行", quantity: 1, unit: "点", unitPrice: 850_000, supplier: "Forma"),
        Piece(id: "speaker", name: "Floor Speaker", image: "audio", sku: "AU-50-P",
              dimensions: "W 455 × D 285 × H 1,035 mm / 台", finish: "Oak / Aluminium",
              orientation: "テレビの左右に各1台", quantity: 1, unit: "組（2台）", unitPrice: 6_950_000, supplier: "Sonora"),
        Piece(id: "table", name: "Dining Table", image: "stone", sku: "DT-210",
              dimensions: "W 2,100 × D 950 × H 730 mm", finish: "Calacatta / Champagne",
              orientation: "窓側を長辺", quantity: 1, unit: "台", unitPrice: 2_200_000, supplier: "Forma"),
        Piece(id: "chair", name: "Dining Chair", image: "fabric", sku: "DC-52",
              dimensions: "W 520 × D 560 × H 820 mm", finish: "Taupe / Fabric 015",
              orientation: "両側2脚ずつ", quantity: 4, unit: "脚", unitPrice: 250_000, supplier: "Forma"),
        Piece(id: "pendant", name: "Pendant Light", image: "lamp", sku: "PL-40",
              dimensions: "Ø 400 × H 420 mm", finish: "Smoke / Brass",
              orientation: "テーブル中央上部", quantity: 1, unit: "灯", unitPrice: 200_000, supplier: "Lume"),
        Piece(id: "bed", name: "Bed Frame", image: "bedroom", sku: "BF-180",
              dimensions: "W 1,900 × D 2,150 × H 900 mm", finish: "Sand / Fabric 014",
              orientation: "ヘッドボードは壁側", quantity: 1, unit: "台", unitPrice: 1_600_000, supplier: "Forma"),
        Piece(id: "mattress", name: "Mattress", image: "fabric", sku: "MT-180",
              dimensions: "W 1,800 × D 2,000 × H 280 mm", finish: "Medium / Cotton",
              orientation: "中央", quantity: 1, unit: "点", unitPrice: 800_000, supplier: "Forma"),
        Piece(id: "bedside", name: "Bedside Table", image: "table", sku: "BT-50",
              dimensions: "W 500 × D 430 × H 420 mm", finish: "Dark oak",
              orientation: "ベッド両側", quantity: 2, unit: "台", unitPrice: 100_000, supplier: "Forma"),
        Piece(id: "lamp", name: "Table Lamp", image: "lamp", sku: "TL-40",
              dimensions: "Ø 400 × H 430 mm", finish: "Brushed bronze",
              orientation: "サイドテーブル上", quantity: 1, unit: "灯", unitPrice: 165_000, supplier: "Lume")
    ]

    static let projects: [Project] = {
        let living = Proposal(id: "living-03", room: "Living Room", image: "living", revision: 3,
                              summary: "グレージュのソファに石天板のテーブルを合わせました。",
                              items: Array(pieces[0...2]), status: .pending, feedback: "")
        let dining = Proposal(id: "dining-02", room: "Dining Room", image: "dining", revision: 2,
                              summary: "石の天板とシャンパン色の脚に、トープの椅子を4脚。",
                              items: Array(pieces[3...5]), status: .pending, feedback: "")
        let bed = Proposal(id: "bedroom-01", room: "Bedroom", image: "bedroom", revision: 1,
                           summary: "ヘッドボードと寝具をサンド系の色で統一。",
                           items: Array(pieces[6...8]), status: .pending, feedback: "")
        var l2 = living
        l2.revision = 2
        l2.id = "living-02"
        l2.items[0].finish = "Ivory / Fabric 010"
        l2.summary = "アイボリーの張地を使った案。"
        l2.status = .archived
        var l1 = l2
        l1.id = "living-01"
        l1.revision = 1
        l1.items.removeLast()
        l1.summary = "ソファとテーブルの初回提案。"
        var d1 = dining
        d1.revision = 1
        d1.id = "dining-01"
        d1.items[1].quantity = 6
        d1.items[1].orientation = "長辺に各2脚、短辺に各1脚"
        d1.summary = "6人掛けのレイアウト。"
        d1.status = .archived
        var b = bed
        b.id = "aoyama-01"
        var c = dining
        c.id = "azabu-01"
        c.revision = 1
        return [
            Project(id: "ichigaya", name: "Ichigaya Residence", client: "A. Client", designer: "NAUS Studio",
                    proposals: [living, dining, bed, l2, d1, l1], care: .sample),
            Project(id: "aoyama", name: "Aoyama Residence", client: "B. Client", designer: "NAUS Studio", proposals: [b]),
            Project(id: "azabu", name: "Azabu Residence", client: "C. Client", designer: "NAUS Studio", proposals: [c])
        ]
    }()
}
