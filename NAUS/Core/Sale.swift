import Foundation

/// Offline demonstration. No external banking, identity, signature or supplier service.
struct Sale: Identifiable, Codable {
    struct Issue: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    /// The customer confirmation, generated order and receiving record use these exact values.
    struct Line: Identifiable, Codable, Hashable {
        let id: String
        let room: String
        let proposalID: String
        let revision: Int
        let piece: Piece
    }

    struct Receipt: Codable {
        let reference: String
        let lines: [Line]
        let at: Date
    }

    struct Order: Identifiable, Codable {
        enum Status: String, Codable {
            case ready = "発注書作成済み"
            case sent = "請書待ち"
            case mismatch = "請書に相違あり"
            case verified = "照合済み"
            case released = "製造・出荷中"
            case delivered = "納品済み"
        }

        let id: String
        let number: String
        let supplier: String
        let lines: [Line]
        var status: Status = .ready
        var receipts: [Receipt] = []

        func matches(_ response: [Line]) -> Bool {
            !lines.isEmpty && response.count == lines.count && Set(response) == Set(lines)
        }

        // Specification sheet only. Never disclose retail amounts, other suppliers or customer data.
        var specificationCSV: String {
            let columns = ["区分", "注文番号", "仕入先", "明細ID", "部屋", "版", "商品", "品番",
                           "寸法", "仕上げ", "向き", "数量", "単位"]
            let rows = lines.map { line -> [String] in
                let p = line.piece
                return ["見本・送信不可", number, supplier, line.id, line.room, String(line.revision),
                        p.name, p.sku, p.dimensions, p.finish, p.orientation, String(p.quantity), p.unit]
            }
            func quote(_ field: String) -> String {
                let trimmed = field.trimmingCharacters(in: .whitespacesAndNewlines)
                let prefix = trimmed.first.map { "=+-@＝＋－＠".contains($0) } == true ? "'" : ""
                return "\"" + prefix + trimmed.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            return "\u{feff}" + ([columns] + rows).map { $0.map(quote).joined(separator: ",") }
                .joined(separator: "\r\n") + "\r\n"
        }
    }

    struct Event: Identifiable, Codable {
        let id: String
        let actor: Role
        let title: String
        let at: Date
    }

    struct Signature: Codable {
        let name: String
        let lineIDs: Set<String>
        let termsVersion: String
        let at: Date
    }

    struct Payment: Codable {
        let amount: Int
        let reference: String
        let at: Date
    }

    enum Action {
        case submit(signer: String, confirmed: Set<String>, terms: Bool)
        case withdraw
        case accept
        case match(amount: Int, reference: String)
        case notice
        case generate(checked: Set<String>, channel: Bool, access: Bool)
        case send(String)
        case acknowledge(String, reference: String, lines: [Line])
        case release(String)
        case deliver(String)
        case hold(String)
        case resolve(String)
    }

    let id: String
    let projectID: String
    let projectName: String
    let buyer: String
    let rooms: [Proposal]
    let lines: [Line]
    let merchandise: Int
    static let demoDelivery = 120_000
    let delivery: Int
    let tax: Int
    let issuedAt: Date
    let expiresAt: Date
    let termsVersion: String
    let termsText: String

    private(set) var signature: Signature?
    private(set) var acceptedAt: Date?
    private(set) var payment: Payment?
    private(set) var receiptFor: String?
    private(set) var receiptAt: Date?
    private(set) var holdReason: String?
    private(set) var checkedSuppliers = Set<String>()
    private(set) var reviewedAt: Date?
    private(set) var withdrawnAt: Date?
    private(set) var orders = [Order]()
    private(set) var events = [Event]()

    var proposalIDs: [String] { rooms.map(\.id) }
    var suppliers: [String] { Set(lines.map(\.piece.supplier)).sorted() }
    var reference: String { "QT-" + id.prefix(8).uppercased() }
    var total: Int { merchandise + delivery + tax }
    var isDelivered: Bool { !orders.isEmpty && orders.allSatisfy { $0.status == .delivered } }
    var delivered: [Line] { orders.filter { $0.status == .delivered }.flatMap(\.lines) }
    var hasMismatch: Bool { orders.contains { $0.status == .mismatch } }
    var phaseLabel: String {
        if withdrawnAt != nil { return "取下げ済み" }
        if holdReason != nil || hasMismatch { return "確認のため保留中" }
        if isDelivered { return "納品完了" }
        if !delivered.isEmpty { return "一部納品済み" }
        if orders.contains(where: { $0.status == .released }) { return "製造・出荷中" }
        if !orders.isEmpty { return "手配中" }
        if payment != nil { return "入金確認済み" }
        if acceptedAt != nil { return "お支払い待ち" }
        if signature != nil { return "申込受付済み" }
        return "最終仕様の確認"
    }
    var nextLabel: String {
        if holdReason != nil || hasMismatch { return "内容の確認" }
        if isDelivered { return "Collection" }
        if orders.contains(where: { $0.status == .sent }) { return "請書照合" }
        if orders.contains(where: { $0.status == .verified }) { return "製造承認" }
        if orders.contains(where: { $0.status == .ready }) { return "仕入発注" }
        if orders.contains(where: { $0.status == .released }) { return "納品" }
        if payment != nil { return "仕入発注" }
        if acceptedAt != nil { return "入金確認" }
        if signature != nil { return "受注審査" }
        return "購入申込"
    }

    static func eligible(in project: Project) -> [Proposal] {
        let history = project.pastSales + [project.sale].compactMap { $0 }
        let soldRooms = Set(history.filter(\.isDelivered).flatMap(\.rooms).map(\.room))
        return project.approved.filter { !soldRooms.contains($0.room) }
    }

    init(project: Project, proposalIDs: [String], role: Role, now: Date = Date()) throws {
        guard role == .staff else { throw Issue("正式見積は担当者が作成します。") }
        guard project.sale.map({ $0.isDelivered && $0.holdReason == nil }) ?? true else {
            throw Issue("対応中の契約があります。")
        }
        let selected = Self.eligible(in: project).filter { proposalIDs.contains($0.id) }
        guard !proposalIDs.isEmpty, selected.count == proposalIDs.count,
              Set(selected.map(\.id)) == Set(proposalIDs),
              Set(selected.map(\.room)).count == selected.count,
              selected.count <= 100, !Self.clean(project.client).isEmpty else {
            throw Issue("契約者と承認済みの提案を確認してください。")
        }
        for room in selected {
            guard !room.items.isEmpty, room.items.count <= 100,
                  Set(room.items.map(\.id)).count == room.items.count else {
                throw Issue("明細がないか、重複しています。")
            }
            for p in room.items {
                let required = [p.name, p.sku, p.supplier, p.dimensions, p.finish, p.orientation, p.unit]
                guard required.allSatisfy({ !Self.clean($0).isEmpty }),
                      (1...1000).contains(p.quantity), (1...1_000_000_000).contains(p.unitPrice) else {
                    throw Issue("「\(p.name)」の仕様・仕入先・数量・金額を確認してください。")
                }
            }
        }
        id = UUID().uuidString
        projectID = project.id
        projectName = project.name
        buyer = Self.clean(project.client)
        rooms = selected
        lines = selected.flatMap { room in
            room.items.map { Line(id: UUID().uuidString, room: room.room, proposalID: room.id,
                                  revision: room.revision, piece: $0) }
        }
        // Demo selling prices include the estimate uplift once, per room.
        merchandise = selected.reduce(0) { $0 + $1.total }
        delivery = Self.demoDelivery
        tax = (merchandise + delivery) / 10
        issuedAt = now
        expiresAt = now.addingTimeInterval(14 * 86_400)
        termsVersion = "Demo 1.0"
        termsText = """
        売主　NAUS（見本）
        ご購入の申込後、NAUSの承諾が届いた時点で契約成立。承諾から7日以内に一括振込、入金確認から120日以内に搬入・設置予定です。搬入経路は発注前に確認します。
        各仕入先への発注後、お客様都合の仕様変更・取消・返品は承れません。契約内容と異なる商品や不具合、法令に基づく権利については別途対応します。
        連絡先　Concierge
        この見本では実際の契約・振込・発注は行われません。
        """
        events.append(Event(id: UUID().uuidString, actor: role, title: "正式見積を発行", at: now))
    }

    private static func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func checkSource(in project: Project) throws {
        guard project.id == projectID, Self.clean(project.client) == buyer,
              !lines.isEmpty, Set(lines.map(\.id)).count == lines.count,
              rooms.allSatisfy({ project.approved.contains($0) }),
              lines.count == rooms.reduce(0, { $0 + $1.items.count }) else {
            throw Issue("承認版または契約者が変わりました。処理を停止しました。")
        }
        for room in rooms {
            let rows = lines.filter { $0.proposalID == room.id }
            guard rows.map(\.piece) == room.items,
                  rows.allSatisfy({ $0.room == room.room && $0.revision == room.revision }) else {
                throw Issue("承認した仕様と明細が一致しません。")
            }
        }
    }

    private func checkPayment() throws {
        guard signature?.lineIDs == Set(lines.map(\.id)), signature?.termsVersion == termsVersion,
              signature?.name == buyer, acceptedAt != nil, let payment,
              payment.amount == total, receiptFor == payment.reference, receiptAt != nil else {
            throw Issue("署名・受注・入金・受領通知を照合してください。")
        }
    }

    private func checkOrders() throws {
        try checkPayment()
        guard reviewedAt != nil, checkedSuppliers == Set(suppliers),
              orders.count == suppliers.count, Set(orders.map(\.supplier)) == checkedSuppliers,
              orders.allSatisfy({ order in order.lines == lines.filter { $0.piece.supplier == order.supplier } })
        else { throw Issue("承認内容と発注書に相違があります。") }
    }

    private func index(_ orderID: String, status: Order.Status) throws -> Int {
        guard let i = orders.firstIndex(where: { $0.id == orderID }), orders[i].status == status else {
            throw Issue("発注の状態が変わりました。")
        }
        return i
    }

    fileprivate mutating func apply(_ action: Action, role: Role, project: Project, now: Date) throws {
        guard project.id == projectID, withdrawnAt == nil else { throw Issue("対象の契約を再確認してください。") }
        func requireStaff() throws {
            guard role == .staff else { throw Issue("担当者のみ操作できます。") }
        }
        func requireActive() throws {
            guard holdReason == nil else { throw Issue("申出の対応中です。") }
        }
        let event: String
        switch action {
        case let .hold(reason):
            let note = Self.clean(reason)
            guard !note.isEmpty else { throw Issue("申出内容を入力してください。") }
            holdReason = note
            event = "保留　\(note)"
        case let .resolve(note):
            try requireStaff()
            guard holdReason != nil, !Self.clean(note).isEmpty else { throw Issue("確認結果を記録してください。") }
            holdReason = nil
            event = "保留解除　\(Self.clean(note))"
        case .withdraw:
            guard acceptedAt == nil else { throw Issue("成立後の申出は個別に確認します。") }
            withdrawnAt = now
            event = "申込・見積の取下げ"
        case let .submit(name, confirmed, terms):
            try requireActive()
            try checkSource(in: project)
            guard role == .client, signature == nil, now <= expiresAt, terms,
                  Self.clean(name) == buyer, confirmed == Set(lines.map(\.id)) else {
                throw Issue("購入者名・各商品の仕様・規約・見積期限をご確認ください。")
            }
            signature = Signature(name: buyer, lineIDs: confirmed, termsVersion: termsVersion, at: now)
            event = "購入申込・全仕様の確認"
        case .accept:
            try requireStaff()
            try requireActive()
            try checkSource(in: project)
            guard signature != nil, acceptedAt == nil, now <= expiresAt else {
                throw Issue("有効な申込を確認してください。")
            }
            acceptedAt = now
            event = "受注・承諾通知到達（見本）"
        case let .match(amount, reference):
            try requireStaff()
            let bankID = Self.clean(reference)
            guard acceptedAt != nil, payment == nil, amount == total, !bankID.isEmpty,
                  !project.pastSales.contains(where: { $0.payment?.reference == bankID }) else {
                throw Issue("契約額と同額の入金1件と、未使用の明細番号が必要です。")
            }
            payment = Payment(amount: amount, reference: bankID, at: now)
            event = "入金照合　\(bankID)"
        case .notice:
            try requireStaff()
            guard let payment, receiptFor == nil else { throw Issue("入金または通知済みの記録を確認してください。") }
            receiptFor = payment.reference
            receiptAt = now
            event = "受領通知（見本）"
        case let .generate(checked, channel, access):
            try requireStaff()
            try requireActive()
            try checkSource(in: project)
            try checkPayment()
            guard orders.isEmpty, channel, access, checked == Set(suppliers) else {
                throw Issue("発注書の重複、または未確認項目があります。")
            }
            checkedSuppliers = checked
            reviewedAt = now
            orders = suppliers.enumerated().map { index, supplier in
                Order(id: UUID().uuidString, number: "PO-\(id.prefix(8).uppercased())-\(index + 1)",
                      supplier: supplier, lines: lines.filter { $0.piece.supplier == supplier })
            }
            event = "発注書を作成　\(orders.count)社"
        case let .send(orderID):
            try requireStaff()
            try requireActive()
            try checkSource(in: project)
            try checkOrders()
            guard !hasMismatch else { throw Issue("請書の相違を解消してください。") }
            let i = try index(orderID, status: .ready)
            orders[i].status = .sent
            event = "\(orders[i].number)　発注（見本）"
        case let .acknowledge(orderID, reference, response):
            try requireStaff()
            try checkOrders()
            let ref = Self.clean(reference)
            guard let i = orders.firstIndex(where: { $0.id == orderID }),
                  orders[i].status == .sent || orders[i].status == .mismatch, !ref.isEmpty,
                  !orders[i].receipts.contains(where: { $0.reference == ref }) else {
                throw Issue("請書番号の重複、または照合できない状態です。")
            }
            let result: Order.Status = orders[i].matches(response) ? .verified : .mismatch
            orders[i].receipts.append(Receipt(reference: ref, lines: response, at: now))
            orders[i].status = result
            event = "\(orders[i].number)　\(result.rawValue)　\(ref)"
        case let .release(orderID):
            try requireStaff()
            try requireActive()
            try checkSource(in: project)
            try checkOrders()
            let i = try index(orderID, status: .verified)
            guard !hasMismatch, let receipt = orders[i].receipts.last, orders[i].matches(receipt.lines)
            else { throw Issue("請書の再確認が必要です。") }
            orders[i].status = .released
            event = "\(orders[i].number)　製造・出荷承認（見本）"
        case let .deliver(orderID):
            try requireStaff()
            try requireActive()
            try checkOrders()
            let i = try index(orderID, status: .released)
            orders[i].status = .delivered
            event = "\(orders[i].number)　納品済み"
        }
        events.append(Event(id: UUID().uuidString, actor: role, title: event, at: now))
    }
}

extension Project {
    mutating func issueSale(proposalIDs: [String], role: Role, now: Date = Date()) throws {
        let quote = try Sale(project: self, proposalIDs: proposalIDs, role: role, now: now)
        if let old = sale { pastSales.append(old) }
        sale = quote
    }

    /// One mutation for the whole local snapshot, including delivered assets.
    mutating func processSale(_ action: Sale.Action, role: Role, now: Date = Date()) throws {
        guard var currentSale = sale else { throw Sale.Issue("正式見積がありません。") }
        try currentSale.apply(action, role: role, project: self, now: now)
        switch action {
        case .withdraw:
            pastSales.append(currentSale)
            sale = nil
        case let .deliver(id):
            if let order = currentSale.orders.first(where: { $0.id == id }) {
                for line in order.lines {
                    care.receive(line.piece, room: line.room, orderNumber: order.number, date: now)
                }
            }
            sale = currentSale
        default:
            sale = currentSale
        }
    }
}

// MARK: - Optional, price-free local supplier reply

extension Sale.Order {
    static let maxReplyBytes = 1_000_000

    /// A narrow, versioned interchange format. Never encode Sale or Piece into the template.
    private struct VendorReply: Codable {
        let schemaVersion: Int
        let replyVersion: Int
        let reference: String
        let orderID: String
        let orderNumber: String
        let supplier: String
        let lines: [VendorLine]
    }

    private struct VendorLine: Codable {
        let lineID: String
        let revision: Int
        let name: String
        let sku: String
        let dimensions: String
        let finish: String
        let orientation: String
        let quantity: Int
        let unit: String
    }

    private func requireReply(role: Role) throws {
        guard role == .staff, status == .sent || status == .mismatch else {
            throw Sale.Issue("請書待ち・再照合中の発注のみ、担当者が処理できます。")
        }
    }

    func replyTemplate(role: Role) throws -> Data {
        try requireReply(role: role)
        let rows = lines.map {
            VendorLine(lineID: $0.id, revision: $0.revision, name: $0.piece.name, sku: $0.piece.sku,
                       dimensions: $0.piece.dimensions, finish: $0.piece.finish,
                       orientation: $0.piece.orientation, quantity: $0.piece.quantity, unit: $0.piece.unit)
        }
        let version = receipts.count + 1
        let reply = VendorReply(schemaVersion: 1, replyVersion: version,
                                reference: "ACK-\(number)-\(version)", orderID: id,
                                orderNumber: number, supplier: supplier, lines: rows)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(reply)
        guard data.count <= Self.maxReplyBytes else { throw Sale.Issue("請書が1 MBを超えます。") }
        return data
    }

    /// The input can only supply external specification fields. An actual difference is saved
    /// as a mismatch by .acknowledge; corrupt structure or unrelated files never create a receipt.
    func replyAction(from data: Data, role: Role) throws -> Sale.Action {
        try requireReply(role: role)
        guard !data.isEmpty, data.count <= Self.maxReplyBytes else {
            throw Sale.Issue("1 MB以下のJSONファイルを選択してください。")
        }
        let header: Set<String> = ["schemaVersion", "replyVersion", "reference", "orderID",
                                   "orderNumber", "supplier", "lines"]
        let fields: Set<String> = ["lineID", "revision", "name", "sku", "dimensions", "finish",
                                   "orientation", "quantity", "unit"]
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(json.keys) == header, let rows = json["lines"] as? [[String: Any]],
              rows.count == lines.count, rows.allSatisfy({ Set($0.keys) == fields }),
              let reply = try? JSONDecoder().decode(VendorReply.self, from: data) else {
            throw Sale.Issue("請書の形式・項目・明細数が異なります。ひな形を確認してください。")
        }
        guard reply.schemaVersion == 1, reply.orderID == id, reply.orderNumber == number,
              reply.supplier == supplier, reply.replyVersion == receipts.count + 1 else {
            throw Sale.Issue("注文番号・仕入先・版が異なります。最新のひな形を使用してください。")
        }
        let ref = reply.reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ref.isEmpty, ref.utf8.count <= 256, !receipts.contains(where: { $0.reference == ref }) else {
            throw Sale.Issue("新しい請書番号が必要です。")
        }
        var byID = [String: VendorLine]()
        for row in reply.lines {
            guard byID[row.lineID] == nil else { throw Sale.Issue("請書の明細IDが重複しています。") }
            byID[row.lineID] = row
        }
        let reviewed = try lines.map { original -> Sale.Line in
            guard let row = byID[original.id], row.revision == original.revision else {
                throw Sale.Issue("明細IDまたは提案の版が異なります。")
            }
            let values = [row.name, row.sku, row.dimensions, row.finish, row.orientation, row.unit]
            guard (1...1_000_000).contains(row.quantity),
                  values.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                throw Sale.Issue("請書の仕様または数量に不備があります。")
            }
            var piece = original.piece
            piece.name = row.name
            piece.sku = row.sku
            piece.dimensions = row.dimensions
            piece.finish = row.finish
            piece.orientation = row.orientation
            piece.quantity = row.quantity
            piece.unit = row.unit
            return Sale.Line(id: original.id, room: original.room, proposalID: original.proposalID,
                             revision: original.revision, piece: piece)
        }
        return .acknowledge(id, reference: ref, lines: reviewed)
    }

    /// Bound the read itself. Provider metadata alone is not a reliable limit.
    static func readReplyFile(_ url: URL) throws -> Data {
        guard url.isFileURL else { throw Sale.Issue("ファイルを選択してください。") }
        let traits = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
        guard traits.isRegularFile == true, traits.isSymbolicLink != true,
              (traits.fileSize ?? 0) <= maxReplyBytes else {
            throw Sale.Issue("1 MB以下のJSONファイルを選択してください。")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var contents = Data()
        while let part = try handle.read(upToCount: min(65536, maxReplyBytes + 1 - contents.count)),
              !part.isEmpty {
            contents.append(part)
            guard contents.count <= maxReplyBytes else { throw Sale.Issue("1 MBを超える請書です。") }
        }
        return contents
    }
}
