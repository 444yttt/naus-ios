import SwiftUI
import PhotosUI
import ImageIO
import UIKit

struct ConciergeView: View {
    @EnvironmentObject private var store: AppStore
    private var staff: Bool { store.role == .staff }
    private var counterpart: String { staff ? store.project.client : "NAUS Studio" }
    private var requests: [CareThread] {
        store.project.care.threads.filter { !$0.isGeneral }.sorted {
            ($0.messages.last?.sentAt ?? .distantPast) > ($1.messages.last?.sentAt ?? .distantPast)
        }
    }

    var body: some View {
        Page {
            SectionTitle(staff ? "Messages" : "Concierge")
            if staff {
                Menu {
                    ForEach(store.projects) { project in
                        Button {
                            store.selectProject(project.id)
                        } label: {
                            if project.id == store.project.id {
                                Label(project.name, systemImage: "checkmark")
                            } else {
                                Text(project.name + "  /  " + project.client)
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text(store.project.name).font(.latin(18))
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                    }
                    .padding(.horizontal, 14).frame(minHeight: 50)
                    .background(Color.panel, in: RoundedRectangle(cornerRadius: 4))
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("メッセージ").font(.jp(13)).foregroundStyle(Color.softInk)
                Line()
                if let thread = store.project.care.threads.first(where: { $0.isGeneral }) {
                    conversation(thread)
                }
                Line()
            }
            VStack(spacing: 0) {
                HStack {
                    Text("依頼履歴").font(.jp(13)).foregroundStyle(Color.softInk)
                    Spacer()
                    if !staff {
                        Button { store.open(.newRequest(nil)) } label: {
                            Label("新規依頼", systemImage: "plus").font(.jp(14)).frame(minHeight: 48)
                        }
                    }
                }
                .frame(minHeight: 48)
                Line()
                if requests.isEmpty {
                    EmptyNote("依頼履歴はありません")
                }
                ForEach(requests) { thread in
                    Button { store.open(.chat(thread.id)) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(thread.title).font(.jp(15)).lineLimit(2)
                                Text([thread.number, thread.status.rawValue].compactMap { $0 }.joined(separator: "  ·  "))
                                    .font(.jp(12)).foregroundStyle(Color.softInk)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(.system(size: 13))
                        }
                        .padding(.vertical, 20).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Line()
                }
                if !staff && store.project.sale != nil {
                    Button { store.open(.sale) } label: {
                        ListRow("契約の確認・変更の申出", icon: "doc.text").frame(minHeight: 60)
                    }
                    .buttonStyle(.plain)
                    Line()
                }
            }
        }
    }

    private func conversation(_ thread: CareThread) -> some View {
        Button { store.open(.chat(thread.id)) } label: {
            HStack(spacing: 12) {
                Image(systemName: "person")
                    .font(.system(size: 20, weight: .light)).foregroundStyle(Color.warm)
                    .frame(width: 48, height: 48).background(Color.panel, in: Circle())
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(counterpart).font(.latin(17))
                        Spacer(minLength: 4)
                        if let date = thread.messages.last?.sentAt {
                            Text(careDate(date)).font(.jp(12)).foregroundStyle(Color.softInk)
                        }
                    }
                    let message = thread.messages.last
                    Text(message.map { $0.text.isEmpty ? "写真" : $0.text } ?? "新しいメッセージ")
                        .font(.jp(14)).foregroundStyle(Color.softInk).lineLimit(1)
                }
                Image(systemName: "chevron.right").font(.system(size: 12))
            }
            .padding(.vertical, 12).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private func careDate(_ date: Date) -> String {
    if Calendar.current.isDateInToday(date) {
        return "本日  " + date.formatted(date: .omitted, time: .shortened)
    }
    return date.formatted(.dateTime.locale(Locale(identifier: "ja_JP")).month().day())
}

struct ChatView: View {
    @EnvironmentObject private var store: AppStore
    let id: String
    @State private var draft = ""
    @State private var photo: Data?
    @State private var loading = false
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var staff: Bool { store.role == .staff }
    private var canSend: Bool {
        !loading && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || photo != nil)
    }

    var body: some View {
        if let thread = store.project.care.threads.first(where: { $0.id == id }) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        header(thread)
                        if thread.messages.isEmpty {
                            EmptyNote("まだメッセージはありません")
                        }
                        ForEach(Array(thread.messages.enumerated()), id: \.element.id) { index, item in
                            if index == 0 || !Calendar.current.isDate(
                                item.sentAt, inSameDayAs: thread.messages[index - 1].sentAt
                            ) {
                                daySeparator(item.sentAt)
                            }
                            CareBubble(message: item, outgoing: item.author == store.role)
                        }
                        Color.clear.frame(height: 1).id("care-bottom")
                    }
                    .frame(maxWidth: 860, alignment: .leading)
                    .frame(maxWidth: .infinity).padding(24)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear {
                    if thread.messages.count > 4 { proxy.scrollTo("care-bottom", anchor: .bottom) }
                }
                .onChange(of: thread.messages.count) { _, _ in
                    withAnimation(reduced ? nil : .easeOut(duration: 0.2)) {
                        proxy.scrollTo("care-bottom", anchor: .bottom)
                    }
                }
                .onChange(of: typing) { _, focused in
                    if focused { proxy.scrollTo("care-bottom", anchor: .bottom) }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if thread.status != .closed {
                        composer
                    } else {
                        Text("この依頼は完了しました").font(.jp(13))
                            .foregroundStyle(Color.softInk).padding().frame(maxWidth: .infinity)
                            .background(Color.paper)
                    }
                }
            }
        } else {
            EmptyNote("相談が見つかりません")
        }
    }

    private func header(_ thread: CareThread) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(thread.title)
            Text(staff ? store.project.client + "   /   " + store.project.name : "NAUS Studio")
                .font(.latin(14)).foregroundStyle(Color.softInk)
            if !thread.isGeneral {
                Line().padding(.top, 12)
                if let number = thread.number { Fact("受付番号", number) }
                if let date = thread.messages.first?.sentAt {
                    Fact("受付日時", date.formatted(date: .numeric, time: .shortened))
                }
                Fact("種別", thread.category)
                if let asset = store.project.care.assets.first(where: { $0.id == thread.assetID }) {
                    Button { store.open(.careAsset(asset.id)) } label: {
                        ListRow(asset.name, detail: asset.number, icon: "shippingbox")
                    }
                    .buttonStyle(.plain)
                }
                if staff {
                    Menu {
                        ForEach(CareStatus.allCases, id: \.rawValue) { status in
                            Button(status.rawValue) {
                                guard store.role == .staff else { return }
                                var updated = false
                                store.update { p in
                                    updated = p.care.setStatus(status, for: thread.id, by: .staff)
                                }
                                if updated, store.project.care.threads.contains(where: { $0.id == thread.id && $0.status == status }) {
                                    store.notify("対応状況  ·  " + status.rawValue, for: .client)
                                }
                            }.disabled(status == thread.status)
                        }
                    } label: {
                        HStack {
                            Text("対応状況")
                            Spacer()
                            Text(thread.status.rawValue)
                            Image(systemName: "chevron.up.chevron.down")
                        }.font(.jp(14)).frame(minHeight: 44)
                    }
                } else {
                    Fact("対応状況", thread.status.rawValue)
                }
            }
        }
    }

    private func daySeparator(_ date: Date) -> some View {
        HStack(spacing: 14) {
            Line()
            Text(Calendar.current.isDateInToday(date) ? "本日" : careDate(date))
                .font(.jp(12)).foregroundStyle(Color.softInk).fixedSize()
            Line()
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Line()
            if let photo { CarePhotoThumbnail(data: photo) { self.photo = nil } }
            HStack(alignment: .bottom, spacing: 8) {
                CarePhotoPicker(data: $photo, loading: $loading)
                TextField("メッセージを入力", text: $draft, axis: .vertical)
                    .font(.jp(14)).lineLimit(1...5).focused($typing)
                    .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 46)
                    .background(Color.panel, in: RoundedRectangle(cornerRadius: 3))
                Button(action: send) {
                    Image(systemName: "paperplane").font(.system(size: 19))
                        .foregroundStyle(Color.paper).frame(width: 46, height: 46)
                        .background(Color.ink.opacity(canSend ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 3))
                }
                .accessibilityLabel("メッセージを送信").disabled(!canSend)
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 8)
        .frame(maxWidth: 900).frame(maxWidth: .infinity).background(Color.paper)
    }

    private func send() {
        guard canSend else { return }
        let sender = store.role
        var messageID: String?
        store.update { project in
            if project.care.reply(to: id, author: sender, text: draft, photo: photo) {
                messageID = project.care.threads.first(where: { $0.id == id })?.messages.last?.id
            }
        }
        guard let messageID, store.project.care.threads.first(where: { $0.id == id })?.messages.last?.id == messageID else {
            store.fail("メッセージを送信できませんでした。依頼の状態を確認してください。")
            return
        }
        draft = ""
        photo = nil
        store.notify("新しいメッセージ", for: sender == .staff ? .client : .staff)
    }
}

private struct CareBubble: View {
    let message: CareMessage
    let outgoing: Bool
    @State private var enlarged = false

    var body: some View {
        HStack(spacing: 0) {
            if outgoing { Spacer(minLength: 34) }
            VStack(alignment: outgoing ? .trailing : .leading, spacing: 7) {
                if let photo = message.photo, let image = UIImage(data: photo) {
                    Button { enlarged = true } label: {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 240, maxHeight: 220)
                    }
                    .buttonStyle(.plain).accessibilityLabel("写真を拡大")
                    .sheet(isPresented: $enlarged) {
                        NavigationStack {
                            Image(uiImage: image).resizable().scaledToFit()
                                .toolbar { ToolbarItem(placement: .cancellationAction) {
                                    Button("閉じる") { enlarged = false }
                                } }
                        }
                    }
                }
                if !message.text.isEmpty {
                    Text(message.text).font(.jp(15)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                Text(message.sentAt, style: .time).font(.latin(12)).foregroundStyle(Color.softInk)
            }
            .padding(outgoing ? 15 : 0)
            .background(outgoing ? Color.panel : Color.clear, in: RoundedRectangle(cornerRadius: 4))
            if !outgoing { Spacer(minLength: 34) }
        }
    }
}

struct CarePhotoThumbnail: View {
    let data: Data
    let remove: () -> Void

    var body: some View {
        if let image = UIImage(data: data) {
            HStack {
                Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 120, maxHeight: 80)
                Button(action: remove) {
                    Image(systemName: "xmark.circle").frame(width: 44, height: 44)
                }.accessibilityLabel("添付を削除")
            }
        }
    }
}

struct CarePhotoPicker: View {
    @Binding var data: Data?
    @Binding var loading: Bool
    @State private var item: PhotosPickerItem?
    @State private var failed = false

    var body: some View {
        PhotosPicker(selection: $item, matching: .images) {
            Group {
                if loading { ProgressView() }
                else { Image(systemName: "paperclip").font(.system(size: 21)).foregroundStyle(Color.warm) }
            }
            .frame(width: 44, height: 46)
        }
        .accessibilityLabel("写真を添付")
        .disabled(loading)
        .task(id: item) {
            guard let item else { return }
            loading = true
            defer { loading = false; self.item = nil }
            do {
                let result = try await Self.thumbnail(item)
                if !Task.isCancelled { data = result }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
        .alert("写真を読み込めませんでした", isPresented: $failed) { Button("閉じる") {} }
    }

    // Re-encode only pixels of a downsampled image, with orientation applied and metadata removed.
    private nonisolated static func thumbnail(_ item: PhotosPickerItem) async throws -> Data {
        guard let original = try await item.loadTransferable(type: Data.self),
              let source = CGImageSourceCreateWithData(original as CFData, nil) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for size in [1280, 960, 640, 480] {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: size
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
               let encoded = UIImage(cgImage: cg).jpegData(compressionQuality: 0.72),
               encoded.count <= 450_000 { return encoded }
        }
        throw CocoaError(.fileReadCorruptFile)
    }
}
