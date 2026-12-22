import Foundation

enum CareDocument: String, CaseIterable, Identifiable, Codable {
    case warranty = "保証書"
    case manual = "取扱説明書"
    case receipt = "納品記録"
    case spec = "購入時の仕様書"

    var id: String { rawValue }
}

/// An individual unit from a frozen, received order line. No cost or supplier information.
struct CareAsset: Identifiable, Codable {
    let id: String
    let number: String
    let orderNumber: String
    let name: String
    let image: String
    let sku: String
    let dimensions: String
    let finish: String
    let orientation: String
    let unit: String
    let room: String
    let zone: String
    let category: String
    let received: Date
    let previous: Bool
    let documents: [CareDocument]

    func residenceName(in project: String) -> String {
        previous ? "Previous Residence" : project
    }

    var receivedText: String {
        received.formatted(.dateTime.locale(Locale(identifier: "ja_JP")).year().month().day())
    }
}

struct CareMessage: Identifiable, Codable {
    let id: String
    let author: Role
    let text: String
    let photo: Data?
    let sentAt: Date

    init(author: Role, text: String, photo: Data? = nil, sentAt: Date = Date()) {
        self.id = UUID().uuidString
        self.author = author
        self.text = text
        self.photo = photo
        self.sentAt = sentAt
    }
}

enum CareStatus: String, Codable, CaseIterable {
    case received = "受付済み"
    case reviewing = "担当者確認中"
    case answered = "回答済み"
    case closed = "完了"
}

struct CareThread: Identifiable, Codable {
    let id: String
    let number: String?
    let title: String
    let category: String
    let assetID: String?
    var messages: [CareMessage]
    var status: CareStatus

    static let generalID = "concierge"
    var isGeneral: Bool { id == Self.generalID }
}

struct CareData: Codable {
    private(set) var assets: [CareAsset] = []
    private(set) var threads: [CareThread] = [
        CareThread(id: CareThread.generalID, number: nil, title: "Messages",
                   category: "メッセージ", assetID: nil, messages: [], status: .received)
    ]
    private var nextRequest = 1

    var documentCount: Int { assets.reduce(0) { $0 + $1.documents.count } }

    /// Retrying the same handover cannot silently register a second set.
    /// The unit index is local to the frozen line. A set of speakers stays a set.
    mutating func receive(_ piece: Piece, room: String, orderNumber: String, date: Date = Date()) {
        guard piece.quantity > 0, !orderNumber.isEmpty, !piece.id.isEmpty else { return }
        let prefix = [orderNumber, room, piece.id].map { "\($0.utf8.count):\($0)" }.joined()
        let existing = Set(assets.map(\.id))
        let category: String
        switch piece.image {
        case "lamp": category = "Lighting"
        case "audio": category = "Audio"
        default: category = "Furniture"
        }
        for index in 0..<piece.quantity {
            let id = "\(prefix)|\(index)"
            guard !existing.contains(id) else { continue }
            let number = String(format: "NAUS-%04d", assets.count + 1)
            assets.append(CareAsset(
                id: id, number: number, orderNumber: orderNumber, name: piece.name,
                image: piece.image, sku: piece.sku, dimensions: piece.dimensions,
                finish: piece.finish, orientation: piece.orientation, unit: piece.unit,
                room: room, zone: "設置エリア未指定", category: category, received: date,
                previous: false, documents: [.receipt, .spec]
            ))
        }
    }

    @discardableResult
    mutating func submit(title: String, category: String, assetID: String?, text: String,
                         photo: Data? = nil, date: Date = Date()) -> String? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !body.isEmpty, !category.isEmpty else { return nil }
        if category == "修理・点検" && assetID == nil { return nil }
        if let assetID, !assets.contains(where: { $0.id == assetID }) { return nil }
        let thread = CareThread(
            id: UUID().uuidString, number: String(format: "NAUS-REQ-%03d", nextRequest),
            title: cleanTitle, category: category, assetID: assetID,
            messages: [CareMessage(author: .client, text: body, photo: photo, sentAt: date)],
            status: .received
        )
        nextRequest += 1
        threads.append(thread)
        return thread.id
    }

    @discardableResult
    mutating func reply(to id: String, author: Role, text: String, photo: Data? = nil) -> Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty || photo?.isEmpty == false,
              let i = threads.firstIndex(where: { $0.id == id }),
              threads[i].status != .closed else { return false }
        threads[i].messages.append(CareMessage(author: author, text: body, photo: photo))
        if !threads[i].isGeneral {
            threads[i].status = author == .staff ? .answered : .reviewing
        }
        return true
    }

    @discardableResult
    mutating func setStatus(_ status: CareStatus, for id: String, by role: Role) -> Bool {
        guard role == .staff, let i = threads.firstIndex(where: { $0.id == id }),
              !threads[i].isGeneral else { return false }
        threads[i].status = status
        return true
    }

    static let sample: CareData = {
        let calendar = Calendar.current
        let now = Date()
        let delivered = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10)) ?? now
        var data = CareData()
        data.assets = [
            CareAsset(
                id: "lamp", number: "NAUS-0001", orderNumber: "NAUS-ORD-001",
                name: "Table Lamp", image: "lamp", sku: "TL-01-BR", dimensions: "Ø 360 × H 420 mm",
                finish: "ブロンズ", orientation: "指定なし", unit: "灯", room: "Living Room",
                zone: "ラウンジ", category: "Lighting", received: delivered,
                previous: false, documents: CareDocument.allCases
            ),
            CareAsset(
                id: "side-table", number: "NAUS-0002", orderNumber: "NAUS-ORD-002",
                name: "Side Table", image: "table", sku: "ST-02", dimensions: "Ø 600 × H 380 mm",
                finish: "トラバーチン", orientation: "指定なし", unit: "台", room: "Living Room",
                zone: "ラウンジ", category: "Furniture", received: delivered.addingTimeInterval(-31536000),
                previous: true, documents: []
            )
        ]
        data.threads[0].messages = [
            CareMessage(author: .staff, text: "リビングの提案を更新しました。", sentAt: now.addingTimeInterval(-4200)),
            CareMessage(author: .client, text: "生地について相談したいです。", sentAt: now.addingTimeInterval(-2700)),
            CareMessage(author: .staff, text: "候補を改めてお送りします。", sentAt: now.addingTimeInterval(-480))
        ]
        data.threads.append(CareThread(
            id: "material", number: "NAUS-REQ-001", title: "リビングの素材について",
            category: "家具の相談", assetID: nil,
            messages: [CareMessage(author: .client, text: "ソファの生地を、少し明るいグレージュに変更できますか。",
                                   sentAt: now.addingTimeInterval(-86400))],
            status: .reviewing
        ))
        data.threads.append(CareThread(
            id: "schedule", number: "NAUS-REQ-007", title: "納品日の相談",
            category: "納品・設置", assetID: nil,
            messages: [
                CareMessage(author: .client, text: "平日の午前中に搬入をお願いできますか。",
                            sentAt: now.addingTimeInterval(-172800)),
                CareMessage(author: .staff, text: "午前中の候補日を確認してご連絡します。",
                            sentAt: now.addingTimeInterval(-153000))
            ],
            status: .answered
        ))
        data.nextRequest = 8
        return data
    }()
}
