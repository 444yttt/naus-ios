import SwiftUI

struct StudioPage<Content: View>: View {
    @EnvironmentObject private var store: AppStore
    @ViewBuilder var content: () -> Content

    var body: some View {
        if store.role == .staff {
            Page { content() }
        } else {
            EmptyNote("社内アカウントが必要です。")
        }
    }
}

struct StudioSearch: View {
    @Binding var text: String
    let label: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.warm)
            TextField(label, text: $text).autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.softInk)
                        .frame(width: 44, height: 44)
                }.accessibilityLabel("検索をクリア")
            }
        }
        .padding(.leading, 16).padding(.trailing, text.isEmpty ? 16 : 0)
        .frame(minHeight: 48)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct StudioOverview: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var reviews = false

    private var project: Project { store.project }
    private var wide: Bool { width == .regular && !typeSize.isAccessibilitySize }

    var body: some View {
        StudioPage {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(wide ? "Overview" : "Studio")
                if !wide {
                    Spacer()
                    Button { store.showAccount() } label: {
                        Text("管理者").font(.jp(13))
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .frame(minHeight: 44)
                }
            }

            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 12))
                : AnyLayout(HStackLayout(alignment: .top, spacing: wide ? 20 : 12))
            layout {
                metric(wide ? "Active projects" : "Projects",
                       String(format: "%02d", store.projects.count), "進行中の案件") {
                    store.goStudio(.projects)
                }
                metric(wide ? "Proposals" : "Reviews",
                       String(format: "%02d", project.pending.count), "提案確認待ち") {
                    reviews = true
                }
                if wide, let first = project.current.first {
                    metric("Furniture value", first.subtotal.yen, first.room + " の家具小計") {
                        store.open(.budget)
                    }
                } else {
                    metric("Orders", String(format: "%02d", project.sale?.orders.count ?? 0), "仕入発注") {
                        store.goStudio(.orders)
                    }
                }
            }

            if !store.isPreview {
                Button { store.showcase = Showcase() } label: {
                    ListRow("デモモード", detail: "開始地点", icon: "play.circle")
                }.accessibilityIdentifier("studio.demo")
            }

            if wide {
                HStack(alignment: .center, spacing: 24) {
                    projectPhoto
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Active project").font(.latin(16))
                        projectLink
                        Line()
                        Fact("顧客", project.client)
                        Fact("担当", project.designer)
                    }
                    .frame(maxWidth: 295)
                }
                StudioRooms(project: project)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Active project").font(.latin(16))
                    projectPhoto
                    projectLink
                }
                VStack(spacing: 0) {
                    link(.projects, "Projects", "square.3.layers.3d")
                    link(.clients, "Clients", "person")
                    link(.library, "Library", "shippingbox")
                    link(.orders, "Orders", "doc.text")
                    link(.messages, "Messages", "bubble.left")
                    link(.settings, "Settings", "slider.horizontal.3")
                }
            }
        }
        .sheet(isPresented: $reviews) {
            NavigationStack {
                StudioPage {
                    if project.pending.isEmpty {
                        EmptyNote("確認待ちの提案はありません。")
                    } else {
                        ForEach(project.pending) { proposal in
                            Button {
                                reviews = false
                                store.open(.proposal(proposal.id))
                            } label: {
                                ListRow(proposal.room, detail: proposal.revLabel)
                            }
                            Line()
                        }
                    }
                }
                .background(Color.paper)
                .navigationTitle("確認待ち")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("閉じる") { reviews = false }
                    }
                }
            }
        }
    }

    private func link(_ tab: StudioTab, _ name: String, _ symbol: String) -> some View {
        VStack(spacing: 0) {
            Button { store.goStudio(tab) } label: {
                ListRow(name, icon: symbol)
            }
            .accessibilityIdentifier("studio." + tab.rawValue)
            Line()
        }
    }

    private var projectPhoto: some View {
        Button { store.open(.studioProject) } label: {
            Photo(project.image, ratio: wide ? 3.25 : 2.85)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(project.name)
    }

    private var projectLink: some View {
        Button { store.open(.studioProject) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(project.name).font(.latin(19))
                    Text(project.stage).font(.jp(13)).foregroundStyle(Color.softInk)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func metric(_ title: String, _ number: String, _ caption: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                Text(title).font(.latin(13)).foregroundStyle(Color.softInk)
                Text(number).font(.latin(wide ? 22 : 24))
                    .minimumScaleFactor(0.67).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                if wide {
                    Text(caption).font(.jp(12)).foregroundStyle(Color.softInk)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(wide ? 16 : 10)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

private struct StudioRooms: View {
    @EnvironmentObject private var store: AppStore
    let project: Project
    var edit: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Selection overview").font(.latin(17))
            if project.current.isEmpty {
                EmptyNote("公開した提案はありません。")
            } else {
                Line()
                ForEach(project.current) { proposal in
                    let locked = project.isLocked(proposal.id)
                    Button { store.open(.proposal(proposal.id)) } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(proposal.room).font(.latin(17))
                                Text(proposal.revLabel).font(.latin(13)).foregroundStyle(Color.softInk)
                            }
                            Spacer()
                            if locked { Image(systemName: "lock").font(.footnote) }
                            Text(proposal.status.label).font(.jp(13)).foregroundStyle(Color.warm)
                            Image(systemName: "chevron.right").font(.footnote)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if !proposal.feedback.isEmpty {
                        Text(proposal.feedback).font(.jp(14)).foregroundStyle(Color.softInk)
                            .textSelection(.enabled)
                    }
                    if edit && !locked {
                        let resume = project.drafts.contains { $0.room == proposal.room }
                        Button { store.open(.editor(proposal.id)) } label: {
                            Label(resume ? "下書きの編集" : "改訂版を作成", systemImage: "square.and.pencil")
                                .font(.jp(13)).frame(minHeight: 44)
                        }
                    }
                    Line()
                }
            }
        }
    }
}

struct StudioProjects: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var width
    @State private var query = ""
    private var projects: [Project] {
        store.projects.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                || $0.client.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        StudioPage {
            if width == .regular {
                StudioHeading("Projects") { store.open(.newProject) }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    SectionTitle("Projects")
                    Text("NAUS Studio").font(.latin(14)).foregroundStyle(Color.softInk)
                }
            }
            if store.projects.count > 5 || width == .regular {
                StudioSearch(text: $query, label: "案件名・顧客名")
            }
            if projects.isEmpty { EmptyNote("該当する案件はありません。") }
            if width == .regular {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 24)],
                          alignment: .leading, spacing: 28) {
                    ForEach(projects) { project in
                        projectLink(project, image: true)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(projects) { project in
                        projectLink(project, image: false).padding(.vertical, 16)
                        Line()
                    }
                }
                ActionButton("新規案件") { store.open(.newProject) }
            }
        }
    }

    private func projectLink(_ project: Project, image: Bool) -> some View {
        Button {
            store.selectProject(project.id)
            if store.project.id == project.id { store.open(.studioProject) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                if image { Photo(project.image, ratio: 2.15) }
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(project.name).font(.latin(image ? 19 : 16))
                        Text(image ? project.client + "  /  " + project.stage : project.stage)
                            .font(.jp(13)).foregroundStyle(Color.softInk)
                    }
                    Spacer()
                    Image(systemName: image ? "arrow.up.right" : "chevron.right").font(.footnote)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct StudioHeading: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        HStack(alignment: .center) {
            SectionTitle(title)
            Spacer()
            Button(action: action) {
                Image(systemName: "plus").font(.title3)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel(title + " に追加")
        }
    }
}

struct StudioProjectView: View {
    @EnvironmentObject private var store: AppStore
    @State private var deleting: Proposal?
    private var project: Project { store.project }

    private func locked(_ draft: Proposal) -> Bool {
        let base = project.current.first { $0.room == draft.room }
        return draft.revision != (base?.revision ?? 0) + 1 || base.map { project.isLocked($0.id) } == true
    }

    var body: some View {
        StudioPage {
            SectionTitle(project.name)
            Photo(project.image, ratio: 3)
            VStack(alignment: .leading, spacing: 12) {
                Fact("顧客", project.client)
                Fact("担当", project.designer)
                Fact("進行状況", project.stage)
                Line()
                Button { store.open(.budget) } label: {
                    ListRow("家具予算と見積もり", detail: project.current.reduce(0) { $0 + $1.total }.yen)
                }
                Line()
                Button { store.open(.orders) } label: {
                    ListRow("契約・仕入発注", detail: project.sale?.phaseLabel ?? "未契約")
                }
            }
            if !project.drafts.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Drafts").font(.latin(19))
                    ForEach(project.drafts) { draft in
                        if locked(draft) {
                            HStack {
                                ListRow(draft.room, detail: draft.revLabel, icon: "lock", arrow: false)
                                Button("削除", role: .destructive) { deleting = draft }
                                    .frame(minWidth: 44, minHeight: 44)
                                    .accessibilityLabel(draft.room + " の下書きを削除")
                            }
                        } else {
                            Button { store.open(.editor(draft.id)) } label: {
                                ListRow(draft.room, detail: draft.revLabel, icon: "doc")
                            }
                        }
                        Line()
                    }
                }
            }
            StudioRooms(project: project, edit: true)
            ActionButton("部屋の提案を追加", secondary: true) { store.open(.editor("")) }
        }
        .alert("編集できない下書きを削除しますか？", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { draft in
            Button("キャンセル", role: .cancel) {}
            Button("下書きを削除", role: .destructive) {
                guard store.role == .staff, project.drafts.contains(draft), locked(draft) else {
                    store.fail(StudioProblem.stale.localizedDescription)
                    return
                }
                store.update { $0.drafts.removeAll { $0.id == draft.id } }
            }
        } message: { draft in
            Text(draft.room + "  /  " + draft.revLabel + " の下書きのみ削除します。公開済みの提案と契約は残ります。")
        }
    }
}

struct NewProjectView: View {
    @EnvironmentObject private var store: AppStore
    @State private var name = ""
    @State private var client = ""
    @State private var designer = "NAUS Studio"
    @State private var creating = false

    private var customerNames: [String] { store.catalog.people(in: store.projects) }

    var body: some View {
        StudioPage {
            SectionTitle("New project")
            StudioField("案件名", text: $name)
            VStack(alignment: .leading, spacing: 6) {
                StudioField("顧客", text: $client)
                if !customerNames.isEmpty {
                    Menu {
                        ForEach(customerNames, id: \.self) { person in
                            Button(person) { client = person }
                        }
                    } label: {
                        Label("登録済みの顧客", systemImage: "person.crop.circle")
                            .font(.jp(14)).frame(minHeight: 44)
                    }
                }
            }
            StudioField("担当者", text: $designer)
            ActionButton("案件を作成") {
                guard store.role == .staff, !creating else { return }
                let key = StudioCatalog.roomKey(name)
                guard !store.projects.contains(where: { StudioCatalog.roomKey($0.name) == key }) else {
                    store.fail("同じ名前の案件があります。")
                    return
                }
                creating = true
                let newProject = Project(name: name.studioTrim, client: client.studioTrim,
                                         designer: designer.studioTrim)
                store.addProject(newProject)
                if store.project.id != newProject.id { creating = false }
            }
            .disabled(creating || [name, client, designer].contains { $0.studioTrim.isEmpty })
        }
    }
}

struct StudioClients: View {
    @EnvironmentObject private var store: AppStore
    @State private var query = ""
    @State private var name = ""
    @State private var add = false
    @State private var expanded: String?

    private var people: [String] { store.catalog.people(in: store.projects) }
    var body: some View {
        StudioPage {
            StudioHeading("Clients") { name = ""; add = true }
            StudioSearch(text: $query, label: "顧客名")
            let matches = people.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }
            if matches.isEmpty { EmptyNote("該当する顧客はありません。") }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(matches, id: \.self) { person in
                    Button {
                        expanded = expanded == person ? nil : person
                    } label: {
                        ListRow(person, icon: "person", arrow: false)
                            .overlay(alignment: .trailing) {
                                Image(systemName: expanded == person ? "chevron.up" : "chevron.down")
                                    .font(.footnote)
                            }
                    }
                    if expanded == person {
                        let projects = store.projects.filter { $0.client == person }
                        if projects.isEmpty {
                            EmptyNote("担当案件はありません。")
                            Button { store.open(.newProject) } label: {
                                ListRow("新規案件", icon: "plus")
                            }
                        }
                        ForEach(projects) { p in
                            Button {
                                store.selectProject(p.id)
                                if store.project.id == p.id { store.open(.studioProject) }
                            } label: {
                                ListRow(p.name, detail: p.stage)
                            }
                            .padding(.leading, 24)
                        }
                    }
                    Line()
                }
            }
        }
        .alert("新規顧客", isPresented: $add) {
            TextField("顧客名", text: $name)
            Button("キャンセル", role: .cancel) {}
            Button("登録") {
                guard store.role == .staff, !name.studioTrim.isEmpty else { return }
                guard !people.contains(where: { StudioCatalog.roomKey($0) == StudioCatalog.roomKey(name) })
                else { store.fail("同じ顧客名が登録されています。"); return }
                let newContact = name.studioTrim
                store.editCatalog { $0.contacts.append(newContact) }
                expanded = newContact
                query = ""
            }.disabled(name.studioTrim.isEmpty)
        }
    }
}

extension String {
    var studioTrim: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct StudioField: View {
    let label: String
    @Binding var text: String

    init(_ label: String, text: Binding<String>) {
        self.label = label
        self._text = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.jp(13)).foregroundStyle(Color.softInk)
            TextField(label, text: $text)
                .autocorrectionDisabled()
                .frame(minHeight: 44)
            Line()
        }
    }
}
