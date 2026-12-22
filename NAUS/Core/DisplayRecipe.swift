import Foundation

/// A closed set of parameters for views already in this build. No actions or commerce fields.
struct DisplayRecipe: Codable, Equatable, Sendable {
    var schema = 1
    var revision = 1
    var name = "標準"
    var tabs = ["Residence", "Selection", "Collection", "Concierge"]
    var startTab = "Residence"
    var blocks = ["project", "progress", "proposals"]
    var spacing = 24
    var columns = 3
    var hero = "standard"
    var roomOrder = "original"
    var selection = "standard"
    var nextLabel = "NEXT"
    var proposalsTitle = "Proposals"
    var accent = "walnut"
    var header = "standard"
    var indicator = "line"

    static let standard = DisplayRecipe()
    static let pitch = DisplayRecipe(name: "ビジコン", hero: "wide", roomOrder: "pendingFirst",
                                     selection: "gallery", nextLabel: "→", header: "relaxed")
    static let review = DisplayRecipe(name: "打ち合わせ", tabs: ["Selection", "Residence", "Collection", "Concierge"],
                                     startTab: "Selection", blocks: ["proposals", "project", "progress"],
                                     spacing: 20, columns: 2, hero: "wide", roomOrder: "pendingFirst",
                                     selection: "compact", proposalsTitle: "部屋別の提案", accent: "graphite", indicator: "dot")

    enum Fault: String, LocalizedError {
        case unsupported = "このアプリで使えるのは形式 1 の表示設定です。"
        case invalid = "設定の項目、形式または数値を確認してください。"
        case invalidText = "名前は24字、提案見出しは18字、次の表示は8字以内です。空欄・改行・URLは使えません。"
        case navigation = "4つのタブと3つの項目を重複なくすべて含めてください。"
        case large = "32 KB以下の表示設定を選択してください。"
        case denied = "Studioで表示設定を開いてください。"
        case locked = "発表用に固定されています。変更するには固定を解除してください。"
        case stale = "同じ版または古い配信です。表示は変わりません。"
        case missing = "戻せる設定がありません。"
        case conflict = "設定が変更されました。最新の設定を確認してください。"
        case damaged = "表示設定を読み込めません。標準の表示を使用しています。"
        var errorDescription: String? { rawValue }
    }

    func validate() throws {
        guard schema == 1 else { throw Fault.unsupported }
        guard (1...999_999).contains(revision), [16,20,24,28].contains(spacing), (1...3).contains(columns),
              ["standard","wide","tall"].contains(hero), ["original","pendingFirst","reverse"].contains(roomOrder),
              ["standard","compact","gallery"].contains(selection), ["walnut","olive","graphite","clay"].contains(accent),
              ["standard","relaxed"].contains(header), ["line","dot"].contains(indicator) else { throw Fault.invalid }
        guard tabs.sorted() == Self.standard.tabs.sorted(), tabs.contains(startTab),
              blocks.sorted() == Self.standard.blocks.sorted() else { throw Fault.navigation }
        for (label, count) in [(name,24), (proposalsTitle,18), (nextLabel,8)] {
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " 　・＋+—–−_-.→›▶▷↗⟶／&（）()｜|"))
            guard (1...count).contains(label.count), label.utf8.count <= count * 6,
                  label == label.trimmingCharacters(in: .whitespacesAndNewlines),
                  label.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { throw Fault.invalidText }
        }
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case schema, revision, name, tabs, startTab, blocks, spacing, columns, hero, roomOrder
        case selection, nextLabel, proposalsTitle, accent, header, indicator
    }

    static let maxBytes = 32 * 1024

    /// Flat documents with strings, integers and two string arrays only.
    static func decode(_ bytes: Data) throws -> Self {
        guard bytes.count <= maxBytes else { throw Fault.large }
        // Reject duplicate keys too. The format has no nested objects, so the number
        // of unquoted colons must match the number of distinct, mandatory fields.
        var quoted = false, escaped = false, separators = 0
        for b in bytes {
            if escaped { escaped = false; continue }
            if quoted && b == 92 { escaped = true }
            else if b == 34 { quoted.toggle() }
            else if !quoted && b == 58 { separators += 1 }
        }
        let keys = CodingKeys.allCases.map(\.rawValue)
        guard separators == keys.count, String(data: bytes, encoding: .utf8) != nil,
              let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              Set(object.keys) == Set(keys),
              let recipe = try? JSONDecoder().decode(Self.self, from: bytes) else { throw Fault.invalid }
        try recipe.validate()
        return recipe
    }

    func exported() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

enum DisplayOrigin: String, Codable, Sendable {
    case bundled = "プリセット"
    case website = "naus.studio"
    case file = "ファイル"
    case studio = "Studio"
}

struct DisplaySnapshot: Codable, Equatable, Sendable {
    let recipe: DisplayRecipe
    let origin: DisplayOrigin
}

struct DisplayState: Codable, Equatable, Sendable {
    private(set) var current = DisplaySnapshot(recipe: .standard, origin: .bundled)
    private(set) var previous: DisplaySnapshot?
    private(set) var pinned = false
    private(set) var lastRemote = 0
    private(set) var generation = 0
    var nextRevision: Int { min(999_999, max(lastRemote, current.recipe.revision) + 1) }

    enum Change {
        case pin(Bool)
        case activate(DisplaySnapshot)
        case revert
    }

    func validate() throws {
        try current.recipe.validate()
        try previous?.recipe.validate()
        guard (0...999_999).contains(lastRemote), generation >= 0, generation < Int.max,
              [current, previous].compactMap({ $0 }).allSatisfy({
                  $0.origin != .website || $0.recipe.revision <= lastRemote
              }) else { throw DisplayRecipe.Fault.damaged }
    }

    /// The fetched file is only a candidate. A staff action is required for activation.
    func staging(_ data: Data, origin: DisplayOrigin, role: Role) throws -> DisplaySnapshot {
        guard role == .staff else { throw DisplayRecipe.Fault.denied }
        guard !pinned else { throw DisplayRecipe.Fault.locked }
        guard origin == .website || origin == .file else { throw DisplayRecipe.Fault.invalid }
        let recipe = try DisplayRecipe.decode(data)
        if origin == .website, recipe.revision <= lastRemote { throw DisplayRecipe.Fault.stale }
        return DisplaySnapshot(recipe: recipe, origin: origin)
    }

    func changing(_ action: Change, role: Role, expected: Int) throws -> Self {
        guard role == .staff else { throw DisplayRecipe.Fault.denied }
        guard expected == generation else { throw DisplayRecipe.Fault.conflict }
        try validate()
        var next = self
        switch action {
        case let .pin(value):
            guard value != pinned else { return self }
            next.pinned = value
        case let .activate(candidate):
            guard !pinned else { throw DisplayRecipe.Fault.locked }
            try candidate.recipe.validate()
            if candidate.origin == .website {
                guard candidate.recipe.revision > lastRemote else { throw DisplayRecipe.Fault.stale }
                next.lastRemote = candidate.recipe.revision
            }
            guard candidate != current else { return self }
            next.previous = current
            next.current = candidate
        case .revert:
            guard !pinned else { throw DisplayRecipe.Fault.locked }
            guard let previous else { throw DisplayRecipe.Fault.missing }
            next.current = previous
            next.previous = current
        }
        next.generation += 1
        try next.validate()
        return next
    }
}

/// Separate from the project / contract store. A failed write must leave the live UI untouched.
struct DisplayDisk {
    let url: URL

    func load() throws -> DisplayState {
        guard FileManager.default.fileExists(atPath: url.path) else { return DisplayState() }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let length = attributes[.size] as? NSNumber, length.intValue <= 96 * 1024 else {
            throw DisplayRecipe.Fault.damaged
        }
        let state = try JSONDecoder().decode(DisplayState.self, from: Data(contentsOf: url))
        try state.validate()
        return state
    }

    func save(_ state: DisplayState) throws {
        try state.validate()
        let bytes = try JSONEncoder().encode(state)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try bytes.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try bytes.write(to: url, options: .atomic)
        #endif
    }
}
