import SwiftUI

struct CollectionView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var filter = ""
    @State private var pickingAsset = false

    private var assets: [CareAsset] {
        store.project.care.assets.filter { asset in
            filter.isEmpty || [asset.name, asset.sku, asset.number, asset.category, asset.room,
                               asset.residenceName(in: store.project.name)].joined(separator: " ")
                .localizedCaseInsensitiveContains(filter)
        }
    }

    private var columns: [GridItem] {
        let count = typeSize.isAccessibilitySize ? 1 : (width == .regular ? 3 : 2)
        return Array(repeating: GridItem(.flexible(), spacing: 24, alignment: .top), count: count)
    }

    var body: some View {
        Page {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Collection")
                Text("納品済みの家具").font(.jp(13)).foregroundStyle(Color.softInk)
            }
            if store.project.care.assets.count > 4 {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.softInk)
                    TextField("家具名・管理番号・部屋", text: $filter)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    if !filter.isEmpty {
                        Button { filter = "" } label: {
                            Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                        }.accessibilityLabel("検索を解除")
                    }
                }
                .padding(.leading, 14).frame(minHeight: 48)
                .background(Color.panel, in: RoundedRectangle(cornerRadius: 4))
            }
            if assets.isEmpty {
                EmptyNote(filter.isEmpty ? "納品済みの家具はありません" : "該当する家具はありません")
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                    ForEach(assets) { asset in
                        Button { store.open(.careAsset(asset.id)) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Photo(asset.image, ratio: 0.94).padding(.bottom, 6)
                                HStack {
                                    Text(asset.name).font(.latin(17))
                                    Spacer(minLength: 2)
                                    Image(systemName: "chevron.right").font(.system(size: 12))
                                }
                                Text(asset.residenceName(in: store.project.name)
                                    .replacingOccurrences(of: " Residence", with: "") + "   /   " + asset.room)
                                    .font(.latin(12)).foregroundStyle(Color.softInk)
                                if store.project.care.assets.count > 2 {
                                    Text(asset.number).font(.latin(12)).foregroundStyle(Color.softInk)
                                }
                            }
                            .multilineTextAlignment(.leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            VStack(spacing: 0) {
                Line()
                Button { store.open(.documents) } label: {
                    ListRow("保証書・取扱説明書", icon: "doc.text").frame(minHeight: 62)
                }
                .accessibilityIdentifier("collection.documents")
                Line()
                Button { pickingAsset = true } label: {
                    ListRow("修理・点検", icon: "checkmark.shield").frame(minHeight: 62)
                }
                .disabled(store.project.care.assets.isEmpty)
                Line()
            }
            .buttonStyle(.plain).padding(.top, 16)
        }
        .sheet(isPresented: $pickingAsset) {
            CareAssetPicker { id in
                pickingAsset = false
                store.open(.newRequest(id))
            }
        }
    }
}

struct CareAssetPicker: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let select: (String) -> Void

    var body: some View {
        NavigationStack {
            Page {
                SectionTitle("対象の家具")
                VStack(spacing: 0) {
                    ForEach(store.project.care.assets) { asset in
                        Button {
                            select(asset.id)
                        } label: {
                            HStack(spacing: 16) {
                                Photo(asset.image, ratio: 1).frame(width: 68)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(asset.name).font(.latin(17))
                                    Text(asset.room + "   /   " + asset.number)
                                        .font(.latin(13)).foregroundStyle(Color.softInk)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.system(size: 12))
                            }
                            .multilineTextAlignment(.leading).padding(.vertical, 12).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Line()
                    }
                }
            }
            .background(Color.paper)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }
}

struct AssetView: View {
    @EnvironmentObject private var store: AppStore
    let id: String
    @State private var document: CareDocument?
    @State private var listing = false

    var body: some View {
        if let asset = store.project.care.assets.first(where: { $0.id == id }) {
            Page {
                VStack(alignment: .leading, spacing: 7) {
                    SectionTitle(asset.name)
                    Text(asset.residenceName(in: store.project.name) + "   /   " + asset.category)
                        .font(.latin(14)).foregroundStyle(Color.softInk)
                }
                Photo(asset.image, ratio: 2).frame(maxWidth: 620)
                VStack(alignment: .leading, spacing: 13) {
                    Fact("製品情報", asset.receivedText + (asset.id == "lamp" ? "  ·  先行納品済み" : "  ·  納品済み"))
                    Line()
                    Fact("管理番号", asset.number)
                    Fact("注文番号", asset.orderNumber)
                    Fact("設置場所", asset.room)
                    if asset.documents.contains(.warranty) {
                        Button { document = .warranty } label: {
                            ListRow("保証書", detail: "PDF")
                        }
                        .buttonStyle(.plain)
                    }
                }
                VStack(spacing: 0) {
                    Line()
                    Button { listing = true } label: {
                        ListRow("関連書類", detail: "\(asset.documents.count)件", icon: "doc.text")
                            .frame(minHeight: 60)
                    }
                    .disabled(asset.documents.isEmpty)
                    Line()
                    if store.role == .client {
                        Button { store.open(.newRequest(asset.id)) } label: {
                            ListRow("修理・点検", icon: "checkmark.shield").frame(minHeight: 60)
                        }
                        Line()
                    }
                    ForEach(store.project.care.threads.filter { $0.assetID == asset.id }) { thread in
                        Button { store.open(.chat(thread.id)) } label: {
                            ListRow(thread.title, detail: thread.status.rawValue)
                        }
                        Line()
                    }
                }.buttonStyle(.plain)
            }
            .sheet(isPresented: $listing) { CareFileList(asset: asset, residence: store.project.name) }
            .sheet(item: $document) { value in
                CareDocumentPreview(asset: asset, document: value, residence: store.project.name)
            }
        } else {
            EmptyNote("対象の家具が見つかりません")
        }
    }
}

private enum CareGrouping: String, CaseIterable, Identifiable {
    case place = "場所別"
    case category = "ジャンル別"
    var id: String { rawValue }
}

struct DocumentsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var grouping: CareGrouping = .place
    @State private var collapsed: Set<[String]> = []
    @State private var selected: CareAsset?

    var body: some View {
        Page {
            VStack(alignment: .leading, spacing: 7) {
                SectionTitle("Documents")
                Text("保証書・取扱説明書").font(.jp(13)).foregroundStyle(Color.softInk)
                HStack(spacing: 0) {
                    ForEach(CareGrouping.allCases) { mode in
                        Button {
                            withAnimation(reduced ? nil : .easeInOut(duration: 0.2)) { grouping = mode }
                        } label: {
                            Text(mode.rawValue)
                                .font(.jp(14))
                                .foregroundStyle(grouping == mode ? Color.ink : Color.softInk)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .overlay(alignment: .bottom) {
                                    if grouping == mode {
                                        Rectangle().frame(width: 28, height: 1.5)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(grouping == mode ? .isSelected : [])
                        .accessibilityIdentifier(mode == .place ? "documents.place" : "documents.category")
                    }
                }
            }
            if store.project.care.assets.isEmpty {
                EmptyNote("対象の書類はありません")
            } else {
                CareTree(assets: store.project.care.assets, residence: store.project.name,
                         grouping: grouping, path: [], collapsed: $collapsed, selected: $selected)
            }
        }
        .sheet(item: $selected) { asset in
            CareFileList(asset: asset, residence: store.project.name)
        }
    }
}

/// All branches resolve the same delivered assets and documents. Paths retain
/// their disclosure state even when an ancestor is collapsed or the grouping changes.
private struct CareTree: View {
    let assets: [CareAsset]
    let residence: String
    let grouping: CareGrouping
    let path: [String]
    @Binding var collapsed: Set<[String]>
    @Binding var selected: CareAsset?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var grouped: [String: [CareAsset]] {
        Dictionary(grouping: assets) { asset in
            if grouping == .category { return asset.category }
            switch path.count {
            case 0: return asset.residenceName(in: residence)
            case 1: return asset.room
            case 2: return asset.zone
            default: return asset.category
            }
        }
    }

    private func expanded(_ name: String) -> Binding<Bool> {
        let key = [grouping.rawValue] + path + [name]
        return Binding(
            get: { !collapsed.contains(key) },
            set: { value in
                if value { collapsed.remove(key) } else { collapsed.insert(key) }
            }
        )
    }

    var body: some View {
        let groups = grouped
        VStack(alignment: .leading, spacing: 0) {
            if path.count == (grouping == .place ? 4 : 1) {
                ForEach(assets.filter { !$0.documents.isEmpty }) { asset in
                    Button { selected = asset } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "doc.text").foregroundStyle(Color.warm)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(asset.name).font(.latin(16))
                                if grouping == .category || assets.count > 1 {
                                    Text(asset.room + "  /  " + asset.number)
                                        .font(.latin(12)).foregroundStyle(Color.softInk)
                                }
                            }
                            Spacer(minLength: 2)
                            Text("\(asset.documents.count)件").font(.jp(12)).foregroundStyle(Color.softInk)
                        }
                        .multilineTextAlignment(.leading)
                        .padding(.vertical, 5).frame(minHeight: 48).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            } else {
                ForEach(groups.keys.sorted { a, b in
                    let aCount = groups[a]?.reduce(0) { $0 + $1.documents.count } ?? 0
                    let bCount = groups[b]?.reduce(0) { $0 + $1.documents.count } ?? 0
                    return (aCount == 0) == (bCount == 0) ? a < b : aCount > bCount
                }, id: \.self) { key in
                    let children = groups[key] ?? []
                    let count = children.reduce(0) { $0 + $1.documents.count }
                    if count == 0 {
                        Fact(key, "0件").frame(minHeight: 48).foregroundStyle(Color.softInk)
                    } else {
                        DisclosureGroup(isExpanded: expanded(key)) {
                            CareTree(assets: children, residence: residence, grouping: grouping,
                                     path: path + [key], collapsed: $collapsed, selected: $selected)
                                .padding(.leading, typeSize.isAccessibilitySize ? 8 : 20)
                        } label: {
                            HStack {
                                Text(key).font(.jp(14))
                                Spacer(minLength: 0)
                                if path.isEmpty {
                                    Text("\(count)件").font(.jp(12)).foregroundStyle(Color.warm)
                                }
                            }
                        }
                        .disclosureGroupStyle(CareBranchStyle())
                    }
                    if path.isEmpty { Line() }
                }
            }
        }
    }
}

private struct CareBranchStyle: DisclosureGroupStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduced ? nil : .easeInOut(duration: 0.2)) {
                    configuration.isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.right").font(.system(size: 12))
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                    configuration.label
                }
                .multilineTextAlignment(.leading).frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? "展開中" : "折りたたみ中")
            if configuration.isExpanded { configuration.content }
        }
    }
}
