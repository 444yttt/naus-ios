import SwiftUI
import UIKit

struct NewRequestView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selectedID: String?
    @State private var choosing = false
    @State private var category: String
    @State private var title: String
    @State private var message = ""
    @State private var attachment: Data?
    @State private var loading = false
    @State private var reviewing = false
    @State private var requestID: String?
    @FocusState private var focused: Bool

    private let categories = ["家具の相談", "納品・設置", "修理・点検", "その他"]

    init(assetID: String?) {
        _selectedID = State(initialValue: assetID)
        _category = State(initialValue: assetID == nil ? "家具の相談" : "修理・点検")
        _title = State(initialValue: assetID == nil ? "" : "修理・点検")
    }

    private var asset: CareAsset? {
        store.project.care.assets.first { $0.id == selectedID }
    }

    private var valid: Bool {
        !loading && requestID == nil && store.role == .client &&
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (category != "修理・点検" || asset != nil)
    }

    var body: some View {
        Page {
            if store.role != .client {
                EmptyNote("お客様専用の受付です")
            } else if let requestID,
                      let thread = store.project.care.threads.first(where: { $0.id == requestID }) {
                receipt(thread)
            } else if reviewing {
                review
            } else {
                form
            }
        }
        .id(requestID ?? (reviewing ? "review" : "draft"))
        .sheet(isPresented: $choosing) {
            CareAssetPicker { id in
                selectedID = id
                choosing = false
            }
        }
    }

    @ViewBuilder private var form: some View {
        SectionTitle(category == "修理・点検" ? "修理・点検" : "新規依頼")
        VStack(alignment: .leading, spacing: 0) {
            Line()
            Menu {
                ForEach(categories, id: \.self) { option in
                    Button(option) {
                        if title == category || title.isEmpty { title = option }
                        category = option
                        if option != "修理・点検" { selectedID = nil }
                    }
                    .disabled(option == "修理・点検" && store.project.care.assets.isEmpty)
                }
            } label: {
                HStack {
                    Text("種別")
                    Spacer()
                    Text(category)
                    Image(systemName: "chevron.up.chevron.down")
                }
                .font(.jp(14)).frame(minHeight: 56).contentShape(Rectangle())
            }
            Line()
            if category == "修理・点検" {
                Button {
                    choosing = true
                } label: {
                    ListRow("対象の家具", detail: asset.map { $0.name + "  /  " + $0.number } ?? "選択")
                }.buttonStyle(.plain)
                Line()
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("件名").font(.jp(13)).foregroundStyle(Color.softInk)
            TextField("件名を入力", text: $title)
                .padding(14).frame(minHeight: 48, alignment: .leading)
                .background(Color.panel, in: RoundedRectangle(cornerRadius: 4))
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("依頼内容").font(.jp(13)).foregroundStyle(Color.softInk)
            TextField("ご相談の内容", text: $message, axis: .vertical)
                .lineLimit(5...12).focused($focused)
                .padding(14).frame(minHeight: 152, alignment: .topLeading)
                .background(Color.panel, in: RoundedRectangle(cornerRadius: 4))
            HStack {
                CarePhotoPicker(data: $attachment, loading: $loading)
                if let attachment {
                    CarePhotoThumbnail(data: attachment) { self.attachment = nil }
                } else {
                    Text("写真  ·  任意").font(.jp(13)).foregroundStyle(Color.softInk)
                }
            }
        }
        ActionButton("依頼内容の確認") {
            focused = false
            reviewing = true
        }.disabled(!valid)
        if store.project.sale != nil {
            Button { store.open(.sale) } label: {
                ListRow("契約の変更・取消の申出", icon: "doc.text")
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder private var review: some View {
        SectionTitle("依頼内容の確認")
        VStack(alignment: .leading, spacing: 14) {
            Fact("物件", store.project.name)
            Fact("種別", category)
            if let asset { Fact("対象の家具", asset.name + "  /  " + asset.number) }
            Line()
            Text(title).font(.jp(17))
            Text(message).font(.jp(15))
            if let attachment, let image = UIImage(data: attachment) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 280)
            }
        }
        VStack(spacing: 14) {
            ActionButton("依頼を送信", action: submit).disabled(!valid)
            ActionButton("編集に戻る", secondary: true) { reviewing = false }
        }
    }

    @ViewBuilder private func receipt(_ thread: CareThread) -> some View {
        SectionTitle("受付完了")
        VStack(alignment: .leading, spacing: 14) {
            Text(thread.title).font(.jp(17))
            Line()
            Fact("受付番号", thread.number ?? "")
            if let first = thread.messages.first {
                Fact("受付日時", first.sentAt.formatted(date: .numeric, time: .shortened))
            }
            Fact("対応状況", thread.status.rawValue)
        }
        ActionButton("依頼の詳細") { store.open(.chat(thread.id)) }
        ActionButton("Concierge", secondary: true) { store.go(.concierge) }
    }

    private func submit() {
        guard valid else { return }
        var id: String?
        store.update { project in
            id = project.care.submit(title: title, category: category, assetID: selectedID,
                                     text: message, photo: attachment)
        }
        guard let id, store.project.care.threads.contains(where: { $0.id == id }) else {
            store.fail("入力内容と対象の家具を確認してください。")
            return
        }
        requestID = id
        store.notify("新規相談  ·  " + category, for: .staff)
    }
}
