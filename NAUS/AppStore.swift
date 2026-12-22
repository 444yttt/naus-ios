import Foundation
#if canImport(Combine)
import Combine
#endif

enum ClientTab: String, CaseIterable, Hashable {
    case residence = "Residence", selection = "Selection", collection = "Collection", concierge = "Concierge"
    var icon: String {
        switch self {
        case .residence: return "house"
        case .selection: return "square.3.layers.3d"
        case .collection: return "shippingbox"
        case .concierge: return "message"
        }
    }
}
enum StudioTab: String, CaseIterable, Hashable {
    case overview = "Overview", projects = "Projects", clients = "Clients", library = "Library"
    case orders = "Orders", messages = "Messages", settings = "Settings"
}
enum Route: Hashable {
    case rooms, room(String), timeline, gallery(String), proposal(String), piece(String, String)
    case account, notices, sale, newSale, orders, order(String), careAsset(String), documents
    case chat(String), newRequest(String?), studioProject, editor(String), budget, newProject
    case profile, preferences, privacy, about, appearance
    var staffOnly: Bool {
        switch self {
        case .studioProject, .editor, .budget, .newProject, .orders, .order, .newSale, .appearance: return true
        default: return false
        }
    }
}

/// Kept outside WorkspaceData so closing a presentation can never overwrite an order.
struct Showcase: Identifiable {
    let id = UUID()
    let dining: DiningPlan?
    let external: Bool
    init(dining: DiningPlan? = nil, external: Bool = false) {
        self.dining = dining
        self.external = external
    }
}

@MainActor
final class AppStore: ObservableObject {
    @Published private(set) var data: WorkspaceData
    @Published var path: [Route] = []
    @Published private(set) var tab = ClientTab.residence
    @Published private(set) var studioTab = StudioTab.overview
    @Published var errorText: String?
    @Published var showcase: Showcase?
    @Published private(set) var rehearsalStage: RehearsalStage?
    @Published private(set) var couldNotRead = false
    private let disk: WorkspaceDisk
    @Published private(set) var appearance = DisplayState()
    @Published private(set) var displayReadFailed = false
    private let displayDisk: DisplayDisk
    var display: DisplayRecipe { appearance.current.recipe }
    var orderedTabs: [ClientTab] { display.tabs.compactMap(ClientTab.init(rawValue:)) }
    let isPreview: Bool
    var canConfigure: Bool { !isPreview && data.signedIn && role == .staff && !couldNotRead }

    func handleInvocation(_ url: URL) {
        guard !isPreview, let plan = DiningPlan.resolve(url) else { return }
        showcase = Showcase(dining: plan, external: true)
    }

    /// A new transient instance is constructed for each scene and replay.
    func loadRehearsal(_ stage: RehearsalStage, plan: DiningPlan) throws {
        guard isPreview else { throw WorkspaceIssue.denied }
        let snapshot = try Rehearsal.build(stage, chairs: plan.rawValue)
        var target: [Route] = []
        var customer = ClientTab.residence
        switch stage {
        case .proposal: break
        case .approval:
            customer = .selection
            target = [.proposal("dining-02")]
        case .paid, .orders: target = [.sale]
        case .awaiting, .mismatch:
            guard let id = snapshot.orderID else { throw WorkspaceIssue.invalidData }
            target = [.order(id)]
        case .delivered: customer = .collection
        case .support:
            guard let id = snapshot.threadID else { throw WorkspaceIssue.invalidData }
            customer = .concierge
            target = [.chat(id)]
        }
        data = snapshot.data
        tab = customer
        studioTab = data.role == .staff ? .orders : .overview
        path = target
        rehearsalStage = stage
        errorText = nil
    }

    init(previewing: DisplayRecipe? = nil, directory: URL? = nil) {
        isPreview = previewing != nil
        let testing = ProcessInfo.processInfo.arguments.contains("-naus-ui-test")
        let folder = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let file = WorkspaceDisk(url: folder.appendingPathComponent(testing ? "naus-ui-tests.json" : "naus-demo-v1.json"))
        disk = file
        let settingsFile = DisplayDisk(url: folder.appendingPathComponent(testing ? "naus-display-tests.json" : "naus-display-v1.json"))
        displayDisk = settingsFile
        // Rehearsals have a fresh in-memory workspace. They never read or save live customer data.
        if let previewing {
            data = WorkspaceData()
            let preview = DisplaySnapshot(recipe: previewing, origin: .studio)
            let state = (try? DisplayState().changing(.activate(preview), role: .staff, expected: 0)) ?? DisplayState()
            appearance = state
            tab = ClientTab(rawValue: state.current.recipe.startTab) ?? .residence
            return
        }
        do {
            data = testing ? WorkspaceData() : try file.read()
        } catch {
            data = WorkspaceData()
            couldNotRead = true
        }
        if !testing {
            do {
                let settings = try settingsFile.load()
                appearance = settings
                tab = ClientTab(rawValue: settings.current.recipe.startTab) ?? .residence
            } catch {
                displayReadFailed = true
            }
        }
    }

    @discardableResult
    func changeDisplay(_ action: DisplayState.Change, expected: Int) -> Bool {
        guard canConfigure else { fail(DisplayRecipe.Fault.denied.rawValue); return false }
        do {
            let next = try appearance.changing(action, role: role, expected: expected)
            try displayDisk.save(next)
            appearance = next
            displayReadFailed = false
            return true
        } catch {
            fail(error.localizedDescription)
            return false
        }
    }
    var role: Role { data.role }
    var project: Project { data.active }
    var projects: [Project] { role == .staff ? data.projects : [project] }
    var catalog: StudioCatalog { role == .staff ? data.catalog : StudioCatalog() }
    var notices: [InboxEntry] {
        data.notices.filter { $0.recipient == role && $0.projectID == data.selected }
    }
    func isLocked(_ id: String) -> Bool { project.isLocked(id) }

    @discardableResult private func commit(_ next: WorkspaceData) -> Bool {
        guard !couldNotRead else { return false }
        do {
            if !isPreview { try disk.write(next) }
            data = next
            return true
        } catch {
            fail("保存できませんでした。\n" + error.localizedDescription)
            return false
        }
    }

    func retryRead() {
        guard !isPreview else { return }
        do { data = try disk.read(); couldNotRead = false }
        catch { fail("データを開けません。デバイスのロックと空き容量を確認してください。") }
    }

    func reset() {
        do {
            let next = WorkspaceData()
            if !isPreview { try disk.write(next) }
            home()
            tab = ClientTab(rawValue: display.startTab) ?? .residence
            studioTab = .overview
            data = next
            couldNotRead = false
            errorText = nil
        } catch { fail(error.localizedDescription) }
    }

    func update(_ edit: (inout Project) -> Void) {
        guard data.signedIn else { return }
        var next = data
        var item = project
        edit(&item)
        do {
            try next.changeActive(item)
            commit(next)
        } catch { fail(error.localizedDescription) }
    }
    func editCatalog(_ edit: (inout StudioCatalog) -> Void) {
        guard data.signedIn && role == .staff else { return }
        var next = data
        edit(&next.catalog)
        commit(next)
    }
    func addProject(_ project: Project) {
        guard data.signedIn && role == .staff else { return }
        var next = data
        next.projects.append(project)
        next.selected = project.id
        if commit(next) { path = [.studioProject] }
    }
    func selectProject(_ id: String) {
        guard data.signedIn, role == .staff, data.projects.contains(where: { $0.id == id }) else { return }
        var next = data
        next.selected = id
        commit(next)
    }

    func setPreferences(_ prefs: DemoPreferences) {
        var next = data
        next.profiles[data.preferenceKey] = prefs
        commit(next)
    }
    func notify(_ title: String, for recipient: Role) {
        var next = data
        let entry = InboxEntry(projectID: data.selected, recipient: recipient, title: title, category: InboxEntry.infer(title))
        let key = recipient == .staff ? "studio" : data.selected
        let prefs = next.profiles[key] ?? DemoPreferences()
        switch entry.category {
        case .proposal, .sale: guard prefs.updates else { return }
        case .documents: guard prefs.documents else { return }
        case .care: guard prefs.messages else { return }
        }
        next.notices.insert(entry, at: 0)
        commit(next)
    }
    func readNotice(_ entry: InboxEntry) {
        guard notices.contains(where: { $0.id == entry.id }),
              let i = data.notices.firstIndex(where: { $0.id == entry.id }) else { return }
        var next = data
        next.notices[i].seen = true
        commit(next)
        switch entry.category {
        case .sale: open(.sale)
        case .proposal: if role == .client { go(.selection) } else { open(.studioProject) }
        case .care: if role == .client { go(.concierge) } else { goStudio(.messages) }
        case .documents: open(.documents)
        }
    }

    func open(_ route: Route) {
        guard data.signedIn, (!route.staffOnly || role == .staff), path.last != route else { return }
        path.append(route)
    }
    func back() { if !path.isEmpty { path.removeLast() } }
    func home() { path.removeAll() }
    func go(_ tab: ClientTab) { guard role == .client else { return }; home(); self.tab = tab }
    func goStudio(_ tab: StudioTab) { guard role == .staff else { return }; home(); studioTab = tab }
    func showAccount() { open(.account) }
    func fail(_ message: String) { errorText = message }

    func signOut() {
        var next = data
        next.signedIn = false
        if commit(next) { home() }
    }
    /// Demo mode allows the operator to inspect both perspectives on one device.
    func switchRole() { enter(role == .client ? .staff : .client) }
    func enter(_ newRole: Role) {
        var next = data
        next.role = newRole
        next.signedIn = true
        if commit(next) {
            path = []
            tab = ClientTab(rawValue: display.startTab) ?? .residence
            studioTab = .overview
        }
    }
}

extension AppStore {
    /// Never apply state from a stale view or an invoice from a previous project.
    @discardableResult
    func recordSale(_ action: Sale.Action, expected: Sale, notify message: String? = nil) -> Bool {
        var snapshot = project
        guard data.signedIn, !couldNotRead, snapshot.sale?.id == expected.id,
              snapshot.sale?.events.count == expected.events.count,
              snapshot.sale?.events.last?.id == expected.events.last?.id else {
            fail("手続きが更新されています。内容を再確認してください。")
            return false
        }
        do {
            try snapshot.processSale(action, role: role)
            update { $0 = snapshot }
            guard project.sale?.id == snapshot.sale?.id,
                  project.sale?.events.count == snapshot.sale?.events.count else { return false }
            if let message {
                notify(message, for: role == .client ? .staff : .client)
            }
            return true
        } catch {
            fail(error.localizedDescription)
            return false
        }
    }

    /// Only the in-memory presenter may synthesize a supplier reply. The order,
    /// receipt version and signed quantities come from a single displayed snapshot.
    @discardableResult
    func rehearseChairReceipt(orderID: String, expected: Sale) -> Bool {
        guard isPreview, role == .staff, path.last == .order(orderID),
              rehearsalStage == .awaiting || rehearsalStage == .mismatch,
              let order = expected.orders.first(where: { $0.id == orderID }),
              order.lines.contains(where: { $0.piece.id == "chair" }) else { return false }
        let lines: [Sale.Line]
        switch order.status {
        case .sent:
            guard let mismatch = Rehearsal.mismatchedLines(for: order) else { return false }
            lines = mismatch
        case .mismatch:
            lines = order.lines
        default: return false
        }
        let number = "ACK-\(order.number)-\(order.receipts.count + 1)"
        return recordSale(.acknowledge(order.id, reference: number, lines: lines), expected: expected)
    }
}
