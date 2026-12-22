import Foundation

enum RehearsalStage: String, CaseIterable, Identifiable {
    case proposal, approval, paid, orders, awaiting, mismatch, delivered, support

    var id: String { rawValue }

    var title: String {
        switch self {
        case .proposal: return "提案公開"
        case .approval: return "承認前"
        case .paid: return "入金確認済み"
        case .orders: return "発注書作成済み"
        case .awaiting: return "請書待ち"
        case .mismatch: return "数量の相違"
        case .delivered: return "納品完了"
        case .support: return "アフターサービス"
        }
    }

    var detail: String {
        switch self {
        case .proposal: return "市ヶ谷の住まいと部屋別の提案"
        case .approval: return "ダイニングの仕様と参考金額"
        case .paid: return "受領通知後の発注前確認"
        case .orders: return "承認した仕様から作成した2社分の発注書"
        case .awaiting: return "仕入先の請書と発注書の照合"
        case .mismatch: return "椅子の数量違いで製造承認を保留中"
        case .delivered: return "納品した家具の台帳と仕様書"
        case .support: return "納品した椅子の点検依頼"
        }
    }
}

/// Each launch replays the same workflow against new sample data. Fresh order and
/// line identities keep files from a previous rehearsal out of the current run.
struct Rehearsal {
    let data: WorkspaceData
    let orderID: String?
    let threadID: String?

    static func build(_ stage: RehearsalStage, chairs: Int = 4, now: Date = Date()) throws -> Rehearsal {
        guard chairs == 4 || chairs == 6 else { throw Sale.Issue("椅子は4脚または6脚を選んでください。") }
        var workspace = WorkspaceData()
        guard let index = workspace.projects.firstIndex(where: { $0.id == workspace.selected }) else {
            throw WorkspaceIssue.wrongProject
        }
        var project = workspace.projects[index]
        project.care = CareData()
        guard let current = project.proposals.firstIndex(where: { $0.id == "dining-02" && $0.status == .pending }),
              let old = project.proposals.firstIndex(where: { $0.id == "dining-01" && $0.status == .archived }) else {
            throw WorkspaceIssue.invalidData
        }
        try configure(&project.proposals[current], chairs: chairs)
        try configure(&project.proposals[old], chairs: chairs == 4 ? 6 : 4)
        let dining = project.proposals.remove(at: current)
        project.proposals.insert(dining, at: 0)

        func scene(_ role: Role, orderID: String? = nil, threadID: String? = nil) throws -> Rehearsal {
            workspace.projects[index] = project
            workspace.role = role
            workspace.notices = []
            try workspace.validate()
            return Rehearsal(data: workspace, orderID: orderID, threadID: threadID)
        }

        if stage == .proposal || stage == .approval { return try scene(.client) }

        // Go through the same confirmation, signature, payment and supplier gates as the UI.
        guard project.decide(dining, role: .client) else { throw WorkspaceIssue.invalidData }
        let received = stage == .delivered || stage == .support
        let day: TimeInterval = 86_400
        let quoteTime = now.addingTimeInterval(received ? -32 * day : -day)
        try project.issueSale(proposalIDs: [dining.id], role: .staff, now: quoteTime)
        guard let quote = project.sale else { throw WorkspaceIssue.invalidData }
        try project.processSale(.submit(signer: quote.buyer, confirmed: Set(quote.lines.map(\.id)), terms: true),
                                role: .client, now: quoteTime.addingTimeInterval(600))
        try project.processSale(.accept, role: .staff, now: quoteTime.addingTimeInterval(900))
        try project.processSale(.match(amount: quote.total, reference: "DEMO-" + quote.reference),
                                role: .staff, now: quoteTime.addingTimeInterval(3600))
        try project.processSale(.notice, role: .staff, now: quoteTime.addingTimeInterval(3660))
        if stage == .paid { return try scene(.staff) }

        try project.processSale(.generate(checked: Set(quote.suppliers), channel: true, access: true),
                                role: .staff, now: quoteTime.addingTimeInterval(7200))
        guard let orders = project.sale?.orders,
              let chairOrder = orders.first(where: { $0.lines.contains { $0.piece.id == "chair" } }) else {
            throw WorkspaceIssue.invalidData
        }
        if stage == .orders { return try scene(.staff, orderID: chairOrder.id) }

        try project.processSale(.send(chairOrder.id), role: .staff, now: quoteTime.addingTimeInterval(7500))
        if stage == .awaiting { return try scene(.staff, orderID: chairOrder.id) }

        guard let wrong = mismatchedLines(for: chairOrder) else { throw WorkspaceIssue.invalidData }
        try project.processSale(.acknowledge(chairOrder.id, reference: "ACK-\(chairOrder.number)-1", lines: wrong),
                                role: .staff, now: quoteTime.addingTimeInterval(10800))
        if stage == .mismatch { return try scene(.staff, orderID: chairOrder.id) }

        // The correction is a new receipt. Preserve the failed first receipt in the audit trail.
        try project.processSale(.acknowledge(chairOrder.id, reference: "ACK-\(chairOrder.number)-2", lines: chairOrder.lines),
                                role: .staff, now: quoteTime.addingTimeInterval(14400))
        for order in orders where order.id != chairOrder.id {
            try project.processSale(.send(order.id), role: .staff, now: quoteTime.addingTimeInterval(14700))
            try project.processSale(.acknowledge(order.id, reference: "ACK-\(order.number)-1", lines: order.lines),
                                    role: .staff, now: quoteTime.addingTimeInterval(18000))
        }
        for order in orders {
            try project.processSale(.release(order.id), role: .staff, now: quoteTime.addingTimeInterval(21600))
        }
        for order in orders {
            try project.processSale(.deliver(order.id), role: .staff, now: now.addingTimeInterval(-day))
        }
        if stage == .delivered { return try scene(.client) }

        guard stage == .support,
              let chairSKU = dining.items.first(where: { $0.id == "chair" })?.sku,
              let chair = project.care.assets.first(where: {
                  $0.orderNumber == chairOrder.number && $0.sku == chairSKU
              }), let request = project.care.submit(
            title: "ダイニングチェアの点検", category: "修理・点検", assetID: chair.id,
            text: "座ると少しがたつきます。脚の調整をお願いできますか？", date: now.addingTimeInterval(-300)
        ) else { throw WorkspaceIssue.invalidData }
        return try scene(.client, threadID: request)
    }

    private static func configure(_ proposal: inout Proposal, chairs: Int) throws {
        guard let i = proposal.items.firstIndex(where: { $0.id == "chair" }) else { throw WorkspaceIssue.invalidData }
        proposal.items[i].quantity = chairs
        proposal.items[i].orientation = chairs == 4 ? "長辺に各2脚" : "長辺に各2脚、短辺に各1脚"
        proposal.summary = "石の天板とシャンパン色の脚に、トープの椅子を\(chairs)脚。"
    }

    /// Change exactly one supplier-reported quantity. Never mutate the signed order.
    static func mismatchedLines(for order: Sale.Order) -> [Sale.Line]? {
        guard let i = order.lines.firstIndex(where: { $0.piece.id == "chair" }) else { return nil }
        var lines = order.lines
        let original = lines[i]
        var piece = original.piece
        guard piece.quantity == 4 || piece.quantity == 6 else { return nil }
        piece.quantity = piece.quantity == 4 ? 6 : 4
        lines[i] = Sale.Line(id: original.id, room: original.room, proposalID: original.proposalID,
                             revision: original.revision, piece: piece)
        return lines
    }
}
