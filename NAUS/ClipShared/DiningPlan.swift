import Foundation

/// Public illustration only. This module has no customer, account or order dependency.
enum DiningPlan: Int, CaseIterable, Identifiable, Sendable {
    case four = 4, six = 6

    var id: Int { rawValue }
    var other: DiningPlan { self == .four ? .six : .four }
    var label: String { "\(rawValue)脚" }
    static let table = 2_200_000
    static let chair = 250_000
    static let pendant = 200_000
    var chairsPrice: Int { rawValue * Self.chair }
    var subtotal: Int { Self.table + chairsPrice + Self.pendant }
    var service: Int { subtotal * 6 / 100 }
    var total: Int { subtotal + service }
    var delta: Int { total - other.total }
    static func yen(_ value: Int) -> String {
        "¥" + value.formatted(.number.locale(Locale(identifier: "ja_JP")))
    }
    var comparison: String {
        "\(other.label)案と比べて \(delta > 0 ? "＋" : "−")\(Self.yen(abs(delta)))"
    }
    var memo: String {
        """
        NAUS  /  Dining Room  ·  \(label)案（見本）
        テーブル  DT-210　1台　\(Self.yen(Self.table))
        チェア  DC-52　\(label)　\(Self.yen(chairsPrice))
        ペンダント  PL-40　1灯　\(Self.yen(Self.pendant))
        NAUS  6%　\(Self.yen(service))
        参考合計　\(Self.yen(total))（税・配送費別）
        \(comparison)
        """
    }

    /// Only a seat count can enter the shared presentation through an invocation URL.
    static func resolve(_ url: URL, clipID: String = "studio.naus.app.Clip") -> Self? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              parts.port == nil, parts.fragment == nil else { return nil }
        let items = parts.queryItems ?? []
        switch parts.host?.lowercased() {
        case "naus.studio":
            guard ["/clip/dining", "/clip/dining/"].contains(parts.percentEncodedPath),
                  items.allSatisfy({ $0.name == "chairs" }) else { return nil }
        case "appclip.apple.com":
            guard parts.percentEncodedPath == "/id",
                  items.filter({ $0.name == "p" }).count == 1,
                  items.first(where: { $0.name == "p" })?.value == clipID,
                  items.allSatisfy({ $0.name == "p" || $0.name == "chairs" }) else { return nil }
        default: return nil
        }
        let counts = items.filter { $0.name == "chairs" }
        if counts.isEmpty { return .four }
        guard counts.count == 1 else { return nil }
        switch counts[0].value {
        case "4": return .four
        case "6": return .six
        default: return nil
        }
    }
}
