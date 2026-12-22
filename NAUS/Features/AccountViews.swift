import SwiftUI

struct NoticesView: View {
    @EnvironmentObject private var store: AppStore
    var body: some View {
        Page {
            SectionTitle("Notifications")
            if store.notices.isEmpty { EmptyNote("お知らせはありません。") }
            VStack(spacing: 0) {
                ForEach(store.notices) { notice in
                    Button { store.readNotice(notice) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "bell").font(.system(size: 19, weight: .light))
                                .foregroundStyle(Color.warm).frame(width: 22)
                                .overlay(alignment: .topTrailing) {
                                    if !notice.seen {
                                        Circle().fill(Color.warm).frame(width: 5, height: 5)
                                    }
                                }
                            VStack(alignment: .leading, spacing: 5) {
                                Text(notice.title).font(.jp(15)).multilineTextAlignment(.leading)
                                Text(notice.date, format: .dateTime.month().day().hour().minute())
                                    .font(.jp(12)).foregroundStyle(Color.softInk)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.system(size: 13))
                        }
                        .padding(.vertical, 14).contentShape(Rectangle())
                    }
                    .accessibilityValue(notice.seen ? "既読" : "未読")
                    Line()
                }
            }
        }
    }
}

struct AccountView: View {
    @EnvironmentObject private var store: AppStore
    @State private var signOut = false
    var body: some View {
        Page {
            SectionTitle(store.role == .client ? "Account" : "Settings")
            HStack(spacing: 16) {
                Image(systemName: "person").font(.system(size: 26, weight: .light)).foregroundStyle(Color.warm)
                VStack(alignment: .leading, spacing: 8) {
                    Text(store.data.preferences.displayName.isEmpty
                         ? (store.role == .client ? "Client Account" : "NAUS Studio")
                         : store.data.preferences.displayName)
                        .font(.latin(18))
                    Text(store.project.name).font(.latin(15, light: true)).foregroundStyle(Color.softInk)
                }
            }
            .padding(22).frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 8))
            VStack(spacing: 0) {
                row("プロフィール", icon: "person", .profile)
                row("通知設定", icon: "bell", .preferences)
                row("プライバシー・セキュリティ", icon: "checkmark.shield", .privacy)
                Button { signOut = true } label: { ListRow("サインアウト", icon: "rectangle.portrait.and.arrow.right") }
                    .accessibilityIdentifier("account.signOut")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("デモ環境").font(.jp(12)).foregroundStyle(Color.softInk)
                Line()
                if !store.isPreview {
                    Button { store.showcase = Showcase(dining: .four) } label: {
                        ListRow("App Clip 体験", detail: "Dining Room", icon: "rectangle.on.rectangle")
                    }
                    .accessibilityIdentifier("account.clip")
                    Line()
                    Button { store.showcase = Showcase() } label: {
                        ListRow("デモモード", detail: "開始地点", icon: "play.circle")
                    }
                    .accessibilityIdentifier("account.demo")
                    Line()
                }
                Button { store.switchRole() } label: {
                    ListRow(store.role == .client ? "Studio に切り替え" : "顧客画面に切り替え",
                            detail: store.role == .staff ? store.project.client : nil,
                            icon: "arrow.left.arrow.right")
                }
                .accessibilityIdentifier("account.switch")
                Line()
                if store.canConfigure {
                    Button { store.open(.appearance) } label: {
                        ListRow("表示設定", detail: store.appearance.pinned ? "固定中" : store.display.name,
                                icon: store.appearance.pinned ? "lock" : "slider.horizontal.3")
                    }
                    .accessibilityIdentifier("account.appearance")
                    Line()
                }
                row("このアプリについて", icon: "info.circle", .about)
            }
        }
        .confirmationDialog("サインアウトしますか？", isPresented: $signOut, titleVisibility: .visible) {
            Button("サインアウト", role: .destructive) { store.signOut() }
            Button("戻る", role: .cancel) {}
        }
    }
    @ViewBuilder private func row(_ title: String, icon: String, _ route: Route) -> some View {
        Button { store.open(route) } label: { ListRow(title, icon: icon) }
        Line()
    }
}

struct ProfileView: View {
    @EnvironmentObject private var store: AppStore
    @State private var name = ""
    var body: some View {
        Page {
            SectionTitle("Profile")
            VStack(alignment: .leading, spacing: 10) {
                Text("表示名").font(.jp(13)).foregroundStyle(Color.softInk)
                TextField(store.role == .client ? store.project.client : store.project.designer, text: $name)
                    .padding(14).background(.white, in: RoundedRectangle(cornerRadius: 6))
            }
            Fact("案件", store.project.name)
            Fact("契約者", store.project.client)
            Fact("担当", store.project.designer)
            ActionButton("保存") {
                var profile = store.data.preferences
                profile.displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                store.setPreferences(profile)
                if store.data.preferences.displayName == profile.displayName { store.back() }
            }
            .disabled(name.count > 60)
        }
        .onAppear { name = store.data.preferences.displayName }
    }
}

struct PreferencesView: View {
    @EnvironmentObject private var store: AppStore
    var body: some View {
        Page {
            SectionTitle("通知設定")
            Text("アプリ内のお知らせ").font(.jp(13)).foregroundStyle(Color.softInk)
            VStack(spacing: 0) {
                option("提案・契約の更新", \.updates)
                Line()
                option("依頼・メッセージ", \.messages)
                Line()
                option("書類の追加", \.documents)
            }
        }
    }
    private func option(_ title: String, _ path: WritableKeyPath<DemoPreferences, Bool>) -> some View {
        Toggle(title, isOn: Binding(get: { store.data.preferences[keyPath: path] }, set: { value in
            var prefs = store.data.preferences
            prefs[keyPath: path] = value
            store.setPreferences(prefs)
        })).tint(Color.warm).frame(minHeight: 54)
    }
}

struct PrivacyView: View {
    @EnvironmentObject private var store: AppStore
    @State private var reset = false
    var body: some View {
        Page {
            SectionTitle("プライバシー・セキュリティ")
            Fact("利用環境", store.isPreview ? "一時デモ" : "端末内デモ")
            Fact("アカウント", store.role == .client ? "顧客" : "社内")
            Line()
            if store.isPreview {
                Text("この画面での変更は、デモを閉じると破棄されます。")
            } else {
                Text("写真・相談内容・仕様・操作記録はこの端末のアプリ内に保存されます。顧客と社内の画面は同じ保存データを使用します。")
            }
            Text("実在する顧客情報や口座情報は入力しないでください。書き出した資料は共有先に残ります。")
                .font(.jp(14)).foregroundStyle(Color.softInk)
            if !store.isPreview {
                ActionButton("デモデータを初期化", secondary: true) { reset = true }
            }
        }
        .confirmationDialog("案件、写真、注文履歴を初期化します。表示設定と発表用の固定は残ります。", isPresented: $reset, titleVisibility: .visible) {
            Button("初期化", role: .destructive) { store.reset() }
            Button("戻る", role: .cancel) {}
        }
    }
}

struct AboutView: View {
    var body: some View {
        Page {
            SectionTitle("NAUS", detail: "0.3.1 · デモ")
            Text("この版での署名・入金照合・発注は操作確認用です。実際の契約・支払・外部送信は行いません。")
            Line()
            DisclosureGroup("Elms Sans") { license("ElmsSans") }
            DisclosureGroup("Noto Sans JP") { license("NotoSansJP") }
        }
    }
    private func license(_ family: String) -> some View {
        let url = Brand.bundle.url(forResource: family + "-OFL", withExtension: "txt")
        let text = url.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        return Text(text ?? "SIL Open Font License 1.1").font(.footnote)
            .textSelection(.enabled).padding(.vertical)
    }
}

struct DemoEntrance: View {
    @EnvironmentObject private var store: AppStore
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image("logo", bundle: Brand.bundle).resizable().scaledToFit().frame(width: 168)
                    .padding(.top, 82).accessibilityLabel("NAUS")
                Text("デモアカウント").font(.jp(19))
                Text(store.project.name).font(.latin(17, light: true)).foregroundStyle(Color.softInk)
                ActionButton("顧客　\(store.project.client)") { store.enter(.client) }
                    .accessibilityIdentifier("entrance.client")
                ActionButton("Studio", secondary: true) { store.enter(.staff) }
                    .accessibilityIdentifier("entrance.staff")
                Text("この端末の見本データで操作できます。").font(.jp(12)).foregroundStyle(Color.softInk)
            }
            .padding(24).frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
    }
}
