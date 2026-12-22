import Foundation

struct InboxEntry: Identifiable, Codable {
    var id: String = UUID().uuidString
    var projectID: String
    var recipient: Role
    var title: String
    var date: Date = Date()
    var seen: Bool = false
    var category: Category
    enum Category: String, Codable { case proposal, care, sale, documents }

    static func infer(_ title: String) -> Category {
        if ["相談", "メッセージ", "問い合わせ", "修理", "ケア", "点検", "対応", "返信"].contains(where: { title.contains($0) }) { return .care }
        if ["提案", "Revision", "公開"].contains(where: { title.contains($0) }) { return .proposal }
        return .sale
    }
}

struct DemoPreferences: Codable {
    var displayName = ""
    var updates = true
    var messages = true
    var documents = true
}

struct WorkspaceData: Codable {
    var format = 1
    var projects = Samples.projects
    var selected = "ichigaya"
    var role = Role.client
    var signedIn = true
    var catalog = StudioCatalog()
    var profiles: [String: DemoPreferences] = [:]
    var notices: [InboxEntry] = [
        InboxEntry(projectID: "ichigaya", recipient: .client, title: "家具提案が更新されました", category: .proposal),
        InboxEntry(projectID: "ichigaya", recipient: .client, title: "担当者からメッセージ", category: .care),
        InboxEntry(projectID: "ichigaya", recipient: .client, title: "Table Lamp · 保証書が追加されました", category: .documents)
    ]
    var preferenceKey: String { role == .staff ? "studio" : selected }
    var preferences: DemoPreferences { profiles[preferenceKey] ?? DemoPreferences() }
    var active: Project { projects.first(where: { $0.id == selected }) ?? Samples.projects[0] }

    mutating func changeActive(_ project: Project) throws {
        guard project.id == selected, let i = projects.firstIndex(where: { $0.id == selected }) else {
            throw WorkspaceIssue.wrongProject
        }
        let previous = projects[i]
        if role == .client {
            guard previous.name == project.name, previous.client == project.client,
                  previous.designer == project.designer, previous.drafts == project.drafts,
                  previous.proposals.count == project.proposals.count else { throw WorkspaceIssue.denied }
            for (from, to) in zip(previous.proposals, project.proposals) where from != to {
                var copy = previous
                let note = to.status == .changes ? to.feedback : nil
                guard copy.decide(from, role: .client, feedback: note),
                      copy.proposals.contains(to) else { throw WorkspaceIssue.denied }
            }
        }
        var changed = self
        changed.projects[i] = project
        try changed.validate()
        self = changed
    }

    func validate() throws {
        guard format == 1, !projects.isEmpty, projects.contains(where: { $0.id == selected }),
              Set(projects.map(\.id)).count == projects.count else { throw WorkspaceIssue.invalidData }
        var keys = Set<String>()
        for project in projects {
            guard Set(project.proposals.map(\.id)).count == project.proposals.count else { throw WorkspaceIssue.invalidData }
            for sale in project.pastSales + [project.sale].compactMap({ $0 }) {
                guard sale.projectID == project.id else { throw WorkspaceIssue.wrongProject }
                if let ref = sale.payment?.reference, !keys.insert(ref).inserted { throw WorkspaceIssue.reusedCredit }
            }
        }
    }
}

enum WorkspaceIssue: LocalizedError {
    case invalidData, wrongProject, denied, reusedCredit
    var errorDescription: String? {
        switch self {
        case .invalidData: return "保存データを確認できません。"
        case .wrongProject: return "案件が切り替わりました。内容を確認してください。"
        case .denied: return "このアカウントでは変更できません。"
        case .reusedCredit: return "この入金明細は他の契約に使用されています。"
        }
    }
}

/// One local snapshot, replaced atomically after validating it. No network calls.
struct WorkspaceDisk {
    let url: URL

    func read() throws -> WorkspaceData {
        guard FileManager.default.fileExists(atPath: url.path) else { return WorkspaceData() }
        let result = try JSONDecoder().decode(WorkspaceData.self, from: Data(contentsOf: url))
        try result.validate()
        return result
    }

    func write(_ data: WorkspaceData) throws {
        try data.validate()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let blob = try JSONEncoder().encode(data)
        #if os(iOS)
        try blob.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try blob.write(to: url, options: .atomic)
        #endif
    }
}
