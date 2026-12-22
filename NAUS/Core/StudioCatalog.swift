import Foundation

/// Only catalog candidates are shared across projects. A proposal always owns a copy.
struct StudioCatalog: Codable {
    var contacts: [String] = []
    var pieces: [Piece] = []
    var budgets: [String: Int] = [:]

    func people(in projects: [Project]) -> [String] {
        Array(Set(projects.map(\.client) + contacts)).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
    }

    static func roomKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "ja_JP"))
    }

    static func budgetKey(_ project: Project, room: String) -> String {
        project.id + "/" + roomKey(room)
    }

    static func validItem(_ item: Piece) -> Bool {
        let terms = [item.name, item.sku, item.supplier, item.dimensions,
                     item.finish, item.orientation, item.unit, item.image]
        return terms.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            && (1...999).contains(item.quantity)
            && (1...999_999_999).contains(item.unitPrice)
    }
}

enum StudioProblem: String, LocalizedError {
    case inaccessible = "この提案は編集できません。"
    case locked = "正式見積に含まれる提案です。契約内容を確認してください。"
    case stale = "編集を開始した後に内容が変わりました。案件から開き直してください。"
    case duplicate = "同じ部屋の提案があります。既存の提案から改訂版を作成してください。"
    case emptyRoom = "部屋名を入力してください。"
    case emptyItems = "家具を追加してください。"
    case invalid = "品番・仕様・数量・単価・仕入先を確認してください。"

    var errorDescription: String? { rawValue }
}

/// A single, private working copy. Compare both the source version and any saved
/// draft again at commit, because the customer can approve while a draft exists.
struct StudioEdit {
    let projectID: String
    let base: Proposal?
    let saved: Proposal?
    var draft: Proposal

    init(project: Project, id: String, role: Role) throws {
        guard role == .staff else { throw StudioProblem.inaccessible }
        projectID = project.id
        if id.isEmpty {
            base = nil
            saved = nil
            draft = Proposal(id: UUID().uuidString, room: "", image: "living", revision: 1,
                             summary: "", items: [], status: .pending, feedback: "")
            return
        }

        let source = project.current.first { $0.id == id }
        let existing = project.drafts.first { candidate in
            candidate.id == id || source?.room == candidate.room
        }
        if let existing {
            base = project.current.first { $0.room == existing.room }
            guard existing.revision == (base?.revision ?? 0) + 1 else { throw StudioProblem.stale }
            saved = existing
            draft = existing
        } else if let source {
            base = source
            saved = nil
            draft = Proposal(id: UUID().uuidString, room: source.room, image: source.image,
                             revision: source.revision + 1, summary: source.summary,
                             items: source.items.map { original in
                                 var copy = original
                                 copy.id = UUID().uuidString
                                 return copy
                             }, status: .pending, feedback: "")
        } else {
            throw StudioProblem.inaccessible
        }
        if let base, project.isLocked(base.id) { throw StudioProblem.locked }
    }

    func commit(to project: inout Project, publish: Bool, role: Role) throws {
        guard role == .staff, project.id == projectID else { throw StudioProblem.inaccessible }
        var candidate = draft
        candidate.room = candidate.room.trimmingCharacters(in: .whitespacesAndNewlines)
        candidate.summary = candidate.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.room.isEmpty else { throw StudioProblem.emptyRoom }
        guard project.drafts.first(where: { $0.id == candidate.id }) == saved,
              !project.proposals.contains(where: { $0.id == candidate.id }),
              candidate.revision == (base?.revision ?? 0) + 1 else { throw StudioProblem.stale }

        if let base {
            guard base.room == candidate.room, project.current.contains(base) else {
                throw StudioProblem.stale
            }
            guard !project.isLocked(base.id) else { throw StudioProblem.locked }
        }

        let sameRoom: (Proposal) -> Bool = {
            StudioCatalog.roomKey($0.room) == StudioCatalog.roomKey(candidate.room)
        }
        guard !project.current.contains(where: { $0.id != base?.id && sameRoom($0) }),
              !project.drafts.contains(where: { $0.id != candidate.id && sameRoom($0) })
        else { throw StudioProblem.duplicate }
        if publish && candidate.items.isEmpty { throw StudioProblem.emptyItems }
        guard candidate.items.count <= 100, candidate.items.allSatisfy(StudioCatalog.validItem),
              Set(candidate.items.map(\.id)).count == candidate.items.count
        else { throw StudioProblem.invalid }

        candidate.status = .pending
        candidate.feedback = ""
        project.drafts.removeAll { $0.id == candidate.id }
        if publish {
            if let index = project.proposals.firstIndex(where: { $0.id == base?.id }) {
                project.proposals[index].status = .archived
                project.proposals.insert(candidate, at: index)
            } else {
                project.proposals.append(candidate)
            }
        } else {
            project.drafts.append(candidate)
        }
    }
}
