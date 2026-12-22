import SwiftUI

struct ResidenceView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selected = 0
    private var project: Project { store.project }
    private var gap: CGFloat { CGFloat(store.display.spacing) }
    // Sort only the view's copy. The project and any confirmed specifications stay in their original order.
    private var rooms: [Proposal] {
        let current = project.current
        switch store.display.roomOrder {
        case "pendingFirst": return current.filter { $0.status == .pending } + current.filter { $0.status != .pending }
        case "reverse": return Array(current.reversed())
        default: return current
        }
    }

    var body: some View {
        GeometryReader { geo in
            let wide = size == .regular && geo.size.width >= 655 && !typeSize.isAccessibilitySize
            let width = max(1, geo.size.width - gap * 2)
            let entries = rooms
            ScrollView {
                if wide {
                    let mainWidth = (width - gap) * 0.67
                    let height = max(CGFloat(480), min(geo.size.height - 155, width * 0.79))
                    let proposalsFirst = store.display.blocks.first == "proposals"
                    HStack(alignment: .top, spacing: gap) {
                        if proposalsFirst { sideColumn(entries) }
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(store.display.blocks.filter { $0 != "proposals" }, id: \.self) { block in
                                if block == "project" {
                                    hero(height: heroHeight(standard: height, width: mainWidth), entries: entries)
                                } else {
                                    progress
                                    contract
                                }
                            }
                        }
                        .frame(width: mainWidth)
                        if !proposalsFirst { sideColumn(entries) }
                    }
                    .padding(gap)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(store.display.blocks, id: \.self) { block in
                            VStack(alignment: .leading, spacing: 0) {
                                switch block {
                                case "project":
                                    hero(height: heroHeight(standard: min(width + 4, 510), width: width), entries: entries)
                                case "progress":
                                    progress
                                    contract
                                default:
                                    proposalsHeading
                                    proposalGrid(entries, width: width)
                                }
                            }
                            .padding(.top, topSpace(for: block))
                        }
                    }
                    .padding(.horizontal, gap).padding(.top, gap + 3).padding(.bottom, gap)
                }
            }
        }
        .background(Color.paper)
    }

    private func topSpace(for block: String) -> CGFloat {
        if block == store.display.blocks.first { return 0 }
        return block == "progress" ? 10 : (block == "proposals" ? gap + 2 : gap)
    }

    private func heroHeight(standard: CGFloat, width: CGFloat) -> CGFloat {
        switch store.display.hero {
        case "wide": return max(190, min(width * 0.62, 460))
        case "tall": return min(max(standard * 1.2, width * 1.12), 970)
        default: return standard
        }
    }

    private func sideColumn(_ entries: [Proposal]) -> some View {
        VStack(alignment: .leading, spacing: gap - 4) {
            proposalsHeading
            ForEach(entries) { room in
                proposalTile(room, ratio: 2)
            }
            Button { store.go(.concierge) } label: {
                ListRow("メッセージ", icon: "message")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func proposalGrid(_ entries: [Proposal], width: CGFloat) -> some View {
        if entries.isEmpty {
            EmptyNote("公開された提案はありません。")
        } else {
            let limit = typeSize.isAccessibilitySize ? 1 : (width < 322 || typeSize > .extraLarge ? 2 : 3)
            let count = min(limit, store.display.columns, entries.count)
            let item = GridItem(.flexible(), spacing: gap, alignment: .top)
            LazyVGrid(columns: Array(repeating: item, count: count), alignment: .leading, spacing: gap) {
                ForEach(entries) { room in
                    proposalTile(room, ratio: count == 3 ? 1.14 : 1.6)
                }
            }
            .padding(.top, 10)
        }
    }

    @ViewBuilder private func hero(height: CGFloat, entries: [Proposal]) -> some View {
        if typeSize.isAccessibilitySize {
            Text(project.name).font(.latin(24)).padding(.bottom, 12)
        }
        ZStack(alignment: .topTrailing) {
            if entries.isEmpty {
                Photo(project.image, ratio: 1.55)
            } else {
                TabView(selection: $selected) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { i, item in
                        Button { store.open(.rooms) } label: {
                            Color.panel
                                .overlay {
                                    Image(item.image, bundle: Brand.bundle).resizable().scaledToFill()
                                }
                                .clipped()
                                .overlay {
                                    LinearGradient(colors: [.clear, .black.opacity(0.02), .black.opacity(0.72)],
                                                   startPoint: .top, endPoint: .bottom)
                                }
                                .overlay(alignment: .bottomLeading) {
                                    HStack(spacing: 8) {
                                        if !typeSize.isAccessibilitySize {
                                            Text(project.name).font(.latin(26)).multilineTextAlignment(.leading)
                                                .lineLimit(2).minimumScaleFactor(0.82)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "arrow.up.right").font(.system(size: 20, weight: .light))
                                    }
                                    .foregroundStyle(.white).padding(20)
                                }
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("\(project.name)、\(item.room)、部屋一覧")
                        .accessibilityIdentifier("residence.hero.\(item.id)")
                        .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: height)
                if entries.count > 1 {
                    HStack(spacing: 8) {
                        Text(String(format: "%02d", selected + 1))
                        Rectangle().frame(width: 24, height: 1)
                        Text(String(format: "%02d", entries.count))
                    }
                    .font(.latin(13)).foregroundStyle(.white).shadow(radius: 2)
                    .padding(18).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .onChange(of: entries.map(\.id)) { _, _ in selected = 0 }
    }

    private var progress: some View {
        Button { store.open(.timeline) } label: {
            ViewThatFits(in: .horizontal) {
                if !typeSize.isAccessibilitySize {
                    HStack(spacing: 8) {
                        Text(project.stage).font(.jp(14)).fixedSize()
                        Spacer(minLength: 0)
                        nextStage.fixedSize()
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(project.stage).font(.jp(14))
                    nextStage
                }
            }
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading).multilineTextAlignment(.leading)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("residence.timeline")
    }

    private var nextStage: some View {
        let label = store.display.nextLabel
        let latin = label.unicodeScalars.allSatisfy { $0.isASCII }
        return HStack(spacing: 10) {
            Text(label).font(latin ? .latin(11) : .jp(12)).tracking(latin ? 1.4 : 0).foregroundStyle(Color.displayAccent(store.display.accent))
            Text(project.nextStage).font(.jp(13)).foregroundStyle(Color.softInk)
        }
    }

    @ViewBuilder private var contract: some View {
        if let sale = project.sale {
            VStack(spacing: 0) {
                Line()
                Button { store.open(.sale) } label: {
                    ListRow(sale.signature == nil ? "最終仕様・正式見積" : "契約・手配状況", detail: sale.total.yen, icon: "doc.text")
                }
                .accessibilityIdentifier("residence.sale")
                Line()
            }
        }
    }

    private var proposalsHeading: some View {
        Button { store.go(.selection) } label: {
            let title = store.display.proposalsTitle
            let text = Text(title).font(title.unicodeScalars.allSatisfy { $0.isASCII } ? .latin(23) : .jp(20))
            let count = Text("確認待ち \(project.pending.count)").font(.jp(12)).foregroundStyle(Color.softInk)
            HStack(spacing: 9) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 9) {
                        text.fixedSize()
                        Spacer(minLength: 0)
                        count.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        text
                        count
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.right").font(.system(size: 18, weight: .light))
            }
            .frame(minHeight: 44).contentShape(Rectangle()).multilineTextAlignment(.leading)
        }
        .accessibilityIdentifier("residence.proposals")
    }
    private func proposalTile(_ proposal: Proposal, ratio: CGFloat) -> some View {
        Button { store.open(.proposal(proposal.id)) } label: {
            VStack(alignment: .leading, spacing: 10) {
                Photo(proposal.image, ratio: ratio)
                HStack(spacing: 2) {
                    Text(proposal.room).font(.latin(size == .regular ? 16 : 14, light: true))
                        .multilineTextAlignment(.leading).minimumScaleFactor(0.84)
                    if size == .regular {
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.system(size: 16, weight: .light))
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("residence.proposal." + proposal.id)
    }
}

struct RoomsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.horizontalSizeClass) private var size
    var body: some View {
        Page {
            VStack(alignment: .leading, spacing: 7) {
                SectionTitle("Rooms")
                Text(store.project.name).font(.latin(15, light: true)).foregroundStyle(Color.softInk)
            }
            ForEach(store.project.current) { proposal in
                Button { store.open(.room(proposal.id)) } label: {
                    Photo(proposal.image, ratio: size == .regular ? 3.2 : 2.18)
                        .overlay { LinearGradient(colors: [.clear, .black.opacity(0.68)], startPoint: .center, endPoint: .bottom) }
                        .overlay(alignment: .bottomLeading) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(proposal.room).font(.latin(22))
                                Text(proposal.revLabel).font(.latin(12, light: true))
                                Spacer(minLength: 2)
                                Image(systemName: "arrow.up.right")
                            }
                            .foregroundStyle(.white).padding(18)
                        }
                        .contentShape(Rectangle())
                }
            }
        }
    }
}

struct RoomView: View {
    @EnvironmentObject private var store: AppStore
    let id: String
    var body: some View {
        Page {
            if let proposal = store.project.current.first(where: { $0.id == id }) {
                SectionTitle(proposal.room)
                VStack(spacing: 12) {
                    Button { store.open(.gallery(proposal.image)) } label: {
                        Photo(proposal.image, ratio: 1.66)
                    }.accessibilityLabel("完成イメージを拡大")
                    Fact("Design proposal", proposal.revLabel)
                }
                VStack(spacing: 0) {
                    Button { store.open(.gallery(proposal.image)) } label: { ListRow("完成イメージ", icon: "photo") }
                    Line()
                    Button { store.open(.proposal(id)) } label: {
                        ListRow("家具の提案", detail: proposal.total.yen, icon: "square.3.layers.3d")
                    }
                    Line()
                    Button { store.open(.timeline) } label: {
                        ListRow("進行状況", detail: store.project.stage, icon: "clock")
                    }
                }
            } else { EmptyNote("部屋一覧から現在の提案を確認してください。") }
        }
    }
}

struct TimelineView: View {
    @EnvironmentObject private var store: AppStore
    private let stages = [("設計", "ヒアリング・空間構成"), ("家具の選定", "家具・仕上げ・見積もり"),
                          ("契約・発注", "契約条件・手配内容"), ("納品・設置", "配送・設置日程"),
                          ("アフターケア", "家具の管理・サポート")]
    private var step: Int {
        guard let sale = store.project.sale else { return store.project.current.isEmpty ? 0 : 1 }
        if sale.isDelivered { return 4 }
        return sale.orders.contains(where: { $0.status == .released || $0.status == .delivered }) ? 3 : 2
    }
    var body: some View {
        Page {
            SectionTitle("Timeline", detail: store.project.name)
            VStack(spacing: 0) {
                ForEach(stages.indices, id: \.self) { i in
                    let state = i == step ? "進行中" : (i < step ? "完了" : "未着手")
                    HStack(spacing: 14) {
                        Text(String(format: "%02d", i + 1)).font(.latin(16))
                            .overlay(alignment: .bottom) {
                                if step == i { Rectangle().frame(height: 1.5).offset(y: 6) }
                            }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(stages[i].0).font(.jp(15))
                            Text(stages[i].1).font(.jp(12)).foregroundStyle(Color.softInk)
                        }
                        Spacer()
                        Text(state).font(.jp(12))
                    }
                    .foregroundStyle(i == step ? Color.ink : Color.softInk)
                    .padding(.vertical, 18).accessibilityElement(children: .combine)
                    if i < stages.count - 1 { Line() }
                }
            }
            VStack(spacing: 0) {
                Button { store.go(.selection) } label: { ListRow("部屋別の提案") }
                if let sale = store.project.sale {
                    Button { store.open(.sale) } label: { ListRow("契約・手配状況", detail: sale.phaseLabel) }
                }
                if !store.project.care.assets.isEmpty {
                    Button { store.go(.collection) } label: {
                        ListRow("納品済みの家具", detail: "\(store.project.care.assets.count)件", icon: "shippingbox")
                    }
                }
            }
        }
    }
}

struct GalleryView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var index = 0
    let asset: String
    private var images: [String] {
        ([asset] + store.project.current.map(\.image)).reduce(into: [String]()) { r, v in
            if !r.contains(v) { r.append(v) }
        }
    }
    var body: some View {
        VStack(spacing: 12) {
            TabView(selection: $index) {
                ForEach(images.indices, id: \.self) { i in
                    ZoomPhoto(name: images[i]).tag(i)
                }
            }.tabViewStyle(.page(indexDisplayMode: .never))
            HStack {
                Button { move(-1) } label: { Image(systemName: "arrow.left").frame(width: 48, height: 48) }
                    .disabled(index <= 0).accessibilityLabel("前の画像")
                Spacer()
                Text("\(index + 1)  /  \(images.count)").font(.latin(15))
                Spacer()
                Button { move(1) } label: { Image(systemName: "arrow.right").frame(width: 48, height: 48) }
                    .disabled(index >= images.count - 1).accessibilityLabel("次の画像")
            }
            .padding(.horizontal, 24)
        }
    }
    private func move(_ by: Int) {
        withAnimation(reduce ? nil : .easeOut(duration: 0.25)) {
            index = min(images.count - 1, max(0, index + by))
        }
    }
}

private struct ZoomPhoto: UIViewRepresentable {
    let name: String
    final class Coordinator: NSObject, UIScrollViewDelegate {
        let image = UIImageView()
        var name = ""
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { image }
        @objc func doubleTap(_ tap: UITapGestureRecognizer) {
            guard let scroll = tap.view as? UIScrollView else { return }
            if scroll.zoomScale > 1 { scroll.setZoomScale(1, animated: !UIAccessibility.isReduceMotionEnabled) }
            else {
                let center = tap.location(in: image)
                let size = CGSize(width: scroll.bounds.width / 2.5, height: scroll.bounds.height / 2.5)
                scroll.zoom(to: CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height),
                            animated: !UIAccessibility.isReduceMotionEnabled)
            }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.delegate = context.coordinator
        scroll.maximumZoomScale = 4
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        let image = context.coordinator.image
        image.contentMode = .scaleAspectFit
        image.frame = scroll.bounds
        image.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        image.isAccessibilityElement = true
        image.accessibilityLabel = "完成イメージ"
        scroll.addSubview(image)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        tap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(tap)
        return scroll
    }
    func updateUIView(_ view: UIScrollView, context: Context) {
        if context.coordinator.name != name {
            view.setZoomScale(1, animated: false)
            context.coordinator.name = name
            context.coordinator.image.image = UIImage(named: name, in: Brand.bundle, compatibleWith: nil)
        }
    }
}
