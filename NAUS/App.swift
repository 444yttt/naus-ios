import SwiftUI
import UIKit

@main
@MainActor
struct NAUSApp: App {
    @StateObject private var store = AppStore()
    init() { Brand.loadFonts() }

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environmentObject(store)
                .tint(store.display.accent == "walnut" ? Color.ink : Color.displayAccent(store.display.accent))
                .preferredColorScheme(.light)
                .environment(\.locale, Locale(identifier: "ja_JP"))
                .fullScreenCover(item: $store.showcase) { launch in
                    ShowcaseView(launch: launch, recipe: store.display)
                        .id(launch.id)
                        .environment(\.locale, Locale(identifier: "ja_JP"))
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { store.handleInvocation(url) }
                }
                .onOpenURL { url in store.handleInvocation(url) }
        }
    }
}

struct AppRoot: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var type
    @State private var reset = false

    var body: some View {
        GeometryReader { proxy in
            let regular = size == .regular && proxy.size.width >= 760 && !type.isAccessibilitySize
            Group {
                if store.couldNotRead {
                    VStack(spacing: 20) {
                        Wordmark()
                        Text("保存データを読み込めません")
                        ActionButton("もう一度読み込む") { store.retryRead() }
                        Button("デモを初期化", role: .destructive) { reset = true }
                    }
                    .padding(28).frame(maxWidth: 480)
                    .confirmationDialog("この端末のデモデータを置き換えます。", isPresented: $reset, titleVisibility: .visible) {
                        Button("初期化", role: .destructive) { store.reset() }
                    }
                } else if store.data.signedIn {
                    HStack(alignment: .top, spacing: 0) {
                        if regular {
                            Sidebar().frame(width: min(240, max(196, proxy.size.width * 0.184)))
                        }
                        // Reserve the header before a restored navigation path lays out its scroll view.
                        VStack(spacing: 0) {
                            if !regular || !store.path.isEmpty { HeaderBar(wide: regular) }
                            NavigationStack(path: $store.path) {
                                landing
                                    .background(BackGesture())
                                    .id(store.role.rawValue + store.tab.rawValue + store.studioTab.rawValue)
                                    .toolbar(.hidden, for: .navigationBar)
                                    .navigationDestination(for: Route.self) { route in
                                        destination(route)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                            .background(Color.paper)
                                            .background(BackGesture())
                                            .toolbar(.hidden, for: .navigationBar)
                                    }
                            }
                            .id(store.role)
                            if !regular && store.role == .client && store.path.isEmpty { ClientBar() }
                        }
                        .environment(\.horizontalSizeClass, regular ? .regular : .compact)
                    }
                } else {
                    DemoEntrance()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.paper.ignoresSafeArea())
        }
        .font(.jp(15))
        .foregroundStyle(Color.ink)
        .buttonStyle(TouchStyle())
        .overlay {
            if scenePhase != .active {
                ZStack { Color.paper.ignoresSafeArea(); Wordmark() }
                    .accessibilityHidden(true).allowsHitTesting(false)
            }
        }
        .alert("NAUS", isPresented: Binding(get: { store.errorText != nil }, set: { if !$0 { store.errorText = nil } })) {
            Button("閉じる", role: .cancel) { store.errorText = nil }
        } message: { Text(store.errorText ?? "") }
    }

    @ViewBuilder private var landing: some View {
        if store.role == .client {
            switch store.tab {
            case .residence: ResidenceView()
            case .selection: SelectionView()
            case .collection: CollectionView()
            case .concierge: ConciergeView()
            }
        } else {
            switch store.studioTab {
            case .overview: StudioOverview()
            case .projects: StudioProjects()
            case .clients: StudioClients()
            case .library: StudioLibrary()
            case .orders: OrdersView()
            case .messages: ConciergeView()
            case .settings: AccountView()
            }
        }
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        if route.staffOnly && store.role != .staff {
            EmptyNote("担当者専用の画面です。")
        } else {
            switch route {
            case .rooms: RoomsView()
            case let .room(id): RoomView(id: id)
            case .timeline: TimelineView()
            case let .gallery(asset): GalleryView(asset: asset)
            case let .proposal(id): ProposalView(id: id)
            case let .piece(pid, item): PieceView(proposalID: pid, pieceID: item)
            case .account: AccountView()
            case .notices: NoticesView()
            case .profile: ProfileView()
            case .preferences: PreferencesView()
            case .privacy: PrivacyView()
            case .about: AboutView()
            case .appearance: DisplaySettingsView(state: store.appearance)
            case .sale: SaleView()
            case .newSale: NewSaleView()
            case .orders: OrdersView()
            case let .order(id): OrderDetailView(id: id)
            case let .careAsset(id): AssetView(id: id)
            case .documents: DocumentsView()
            case let .chat(id): ChatView(id: id)
            case let .newRequest(assetID): NewRequestView(assetID: assetID)
            case .studioProject: StudioProjectView()
            case let .editor(id): ProposalEditor(id: id)
            case .budget: BudgetView()
            case .newProject: NewProjectView()
            }
        }
    }
}

private struct HeaderBar: View {
    @EnvironmentObject private var store: AppStore
    let wide: Bool
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if !wide { Wordmark() }
                HStack(spacing: 0) {
                    if !store.path.isEmpty {
                        control("arrow.left", label: "戻る", id: "nav.back") { store.back() }
                    } else if store.role == .staff && store.studioTab != .overview {
                        control("arrow.left", label: "Studio", id: "nav.overview") { store.goStudio(.overview) }
                    } else {
                        control("bell", label: "お知らせ", id: "nav.notices") { store.open(.notices) }
                    }
                    Spacer()
                    if store.path.isEmpty && !wide {
                        control("person", label: "アカウント", id: "nav.account") { store.showAccount() }
                    }
                }
            }
            .frame(height: (wide ? 48 : 56) + (store.display.header == "relaxed" ? 8 : 0))
            .padding(.horizontal, CGFloat(store.display.spacing - 11))
            Line().padding(.horizontal, CGFloat(store.display.spacing))
        }
        .background(Color.paper)
    }
    private func control(_ icon: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 21, weight: .light))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(label).accessibilityIdentifier(id)
    }
}

private struct ClientBar: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var type
    @Namespace private var marker
    var body: some View {
        VStack(spacing: 0) {
            Line().padding(.horizontal, CGFloat(store.display.spacing))
            HStack(spacing: 0) {
                ForEach(store.orderedTabs, id: \.self) { tab in
                    let current = store.tab == tab
                    Button {
                        store.go(tab)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: tab.icon).font(.system(size: 20, weight: current ? .regular : .light))
                                .frame(height: 23)
                            if !type.isAccessibilitySize {
                                Text(tab.rawValue).font(.latin(12, light: !current)).lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 58).contentShape(Rectangle())
                        .foregroundStyle(current ? Color.ink : Color.softInk)
                        .overlay(alignment: .top) {
                            if current {
                                Capsule().fill(store.display.accent == "walnut" ? Color.ink : Color.displayAccent(store.display.accent))
                                    .frame(width: store.display.indicator == "dot" ? 5 : 28,
                                           height: store.display.indicator == "dot" ? 5 : 1.5)
                                    .matchedGeometryEffect(id: "selected", in: marker)
                            }
                        }
                    }
                    .accessibilityLabel(tab.rawValue)
                    .accessibilityIdentifier("tab." + tab.rawValue)
                    .accessibilityAddTraits(current ? .isSelected : [])
                }
            }
            .padding(.horizontal, 14)
            .animation(reduce ? nil : .easeInOut(duration: 0.2), value: store.tab)
        }
        .background(Color.paper)
    }
}

private struct Sidebar: View {
    @EnvironmentObject private var store: AppStore
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Wordmark()
                if store.role == .staff { Text("Studio").font(.latin(15, light: true)).foregroundStyle(Color.softInk) }
            }
            .padding(.leading, 24).padding(.top, 22).padding(.bottom, 20)
            ScrollView {
                VStack(spacing: 4) {
                    if store.role == .client {
                        ForEach(store.orderedTabs, id: \.self) { tab in
                            row(tab.rawValue, icon: tab.icon, active: store.tab == tab, id: "tab." + tab.rawValue) {
                                store.go(tab)
                            }
                        }
                    } else {
                        ForEach(StudioTab.allCases, id: \.self) { tab in
                            row(tab.rawValue, active: store.studioTab == tab, id: "studio." + tab.rawValue) {
                                store.goStudio(tab)
                            }
                        }
                    }
                }
            }
            row("Notifications", icon: "bell", active: false, id: "nav.notices") { store.open(.notices) }
            row("Account", icon: "person", active: false, id: "nav.account") { store.showAccount() }
        }
        .overlay(alignment: .trailing) { Rectangle().fill(Color.line).frame(width: 1).padding(.top, 20) }
        .background(Color.paper)
    }
    private func row(_ title: String, icon: String? = nil, active: Bool, id: String,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let icon { Image(systemName: icon).font(.system(size: 17, weight: .light)).frame(width: 22) }
                Text(title).font(.latin(15, light: !active)).multilineTextAlignment(.leading)
                Spacer(minLength: 4)
            }
            .padding(.leading, 24).padding(.vertical, 6)
            .frame(minHeight: 50).foregroundStyle(active ? Color.ink : Color.softInk)
            .overlay(alignment: .trailing) {
                if active {
                    Capsule().fill(store.display.accent == "walnut" ? Color.ink : Color.displayAccent(store.display.accent))
                        .frame(width: store.display.indicator == "dot" ? 6 : 2,
                               height: store.display.indicator == "dot" ? 6 : 30)
                        .padding(.trailing, store.display.indicator == "dot" ? 12 : 0)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier(id).accessibilityAddTraits(active ? .isSelected : [])
    }
}

// A system interactive pop with a custom, stationary brand header.
private struct BackGesture: UIViewControllerRepresentable {
    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let swipe = navigationController?.interactivePopGestureRecognizer else { return }
            swipe.delegate = self
            swipe.isEnabled = true
        }
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let nav = navigationController else { return false }
            return nav.viewControllers.count > 1 && nav.transitionCoordinator == nil
        }
    }
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ uiViewController: Controller, context: Context) {}
}
