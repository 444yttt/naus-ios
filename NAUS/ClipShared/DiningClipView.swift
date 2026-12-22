import SwiftUI

/// Both binaries present this same self-contained, public sample.
struct DiningClipView: View {
    @State private var plan: DiningPlan
    @State private var details = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    let close: ((DiningPlan) -> Void)?
    let rehearse: ((DiningPlan) -> Void)?
    let checkOrder: ((DiningPlan) -> Void)?

    init(initial: DiningPlan, close: ((DiningPlan) -> Void)? = nil,
         rehearse: ((DiningPlan) -> Void)? = nil, checkOrder: ((DiningPlan) -> Void)? = nil) {
        _plan = State(initialValue: initial)
        self.close = close
        self.rehearse = rehearse
        self.checkOrder = checkOrder
    }

    var body: some View {
        VStack(spacing: 0) {
            navigation
            GeometryReader { proxy in
                let portraitTablet = proxy.size.width >= 700 && proxy.size.height > proxy.size.width
                let columns = proxy.size.width >= 700 && !portraitTablet && !type.isAccessibilitySize
                let short = proxy.size.height < 610
                ScrollView {
                    VStack(alignment: .leading, spacing: short ? 12 : 16) {
                        title
                        if columns {
                            HStack(alignment: .top, spacing: 24) {
                                visual(ratio: short ? 2.35 : 1.95)
                                options.frame(width: min(proxy.size.width * 0.42, 436))
                            }
                        } else if type.isAccessibilitySize || proxy.size.height < 500 {
                            // Keep the selection and its result adjacent even in a short window.
                            options
                            visual(ratio: 1.8)
                        } else {
                            visual(ratio: short ? 2.35 : 1.95)
                            options
                        }
                    }
                    .frame(maxWidth: columns ? 1052 : (portraitTablet ? 620 : 540), alignment: .leading)
                    .padding(.horizontal, 24).padding(.top, short ? 20 : 28).padding(.bottom, 24)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .font(.jp(15)).tint(Color.ink).foregroundStyle(Color.ink)
        .background(Color.paper.ignoresSafeArea())
        .preferredColorScheme(.light)
        .sheet(isPresented: $details) {
            DiningMemo(plan: plan)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var navigation: some View {
        ZStack {
            Wordmark()
            HStack {
                if let close {
                    Button { close(plan) } label: {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .light))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("閉じる").accessibilityIdentifier("clip.close")
                }
                Spacer()
                ShareLink(item: plan.memo) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 19, weight: .light))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("この案の相談メモを共有").accessibilityIdentifier("clip.share")
            }.padding(.horizontal, 12)
        }
        .frame(height: 56)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.line).frame(height: 1) }
    }

    private var title: some View {
        let heading = Text("Dining Room").font(.latin(28, light: true)).accessibilityAddTraits(.isHeader)
        let subtitle = Text("市ヶ谷　見本").font(.jp(13)).foregroundStyle(Color.softInk)
        return pair(heading, subtitle)
    }

    private func visual(ratio: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                Image("dining", bundle: Brand.bundle).resizable().scaledToFit()
                    .accessibilityLabel("ダイニングのイメージ")
                SeatingDiagram(plan: plan)
                    .aspectRatio(ratio, contentMode: .fit)
                    .accessibilityIdentifier("clip.diagram")
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            pair(Text("配置イメージ"), Text("天板　2,100 × 950 mm"))
                .font(.jp(12)).foregroundStyle(Color.softInk)
        }
    }

    private func pair<Left: View, Right: View>(_ left: Left, _ right: Right) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                left.fixedSize()
                Spacer(minLength: 12)
                right.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) { left; right }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chairs: some View {
        let label = VStack(alignment: .leading, spacing: 3) {
            Text("ダイニングチェア").font(.jp(15))
            Text("DC-52　\(DiningPlan.yen(DiningPlan.chair)) / 脚").font(.jp(12)).foregroundStyle(Color.softInk)
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                label.fixedSize()
                Spacer(minLength: 12)
                DiningSeatPicker(selection: $plan).frame(width: type.isAccessibilitySize ? 216 : 158)
            }
            VStack(alignment: .leading, spacing: 10) {
                label
                DiningSeatPicker(selection: $plan)
            }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 14) {
            chairs
            Rectangle().fill(Color.line).frame(height: 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                pair(Text("参考合計").font(.jp(14)),
                     Text("NAUS 6%込み　税・配送費別").font(.jp(12)).foregroundStyle(Color.softInk))
                Text(DiningPlan.yen(plan.total)).font(.latin(33, light: true))
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .contentTransition(.numericText(value: Double(plan.total)))
                    .animation(reduced ? nil : .easeOut(duration: 0.22), value: plan)
                    .accessibilityIdentifier("clip.price")
                Text(plan.comparison).font(.jp(14)).foregroundStyle(Color.warm)
                    .accessibilityIdentifier("clip.comparison")
            }
            Button { details = true } label: {
                HStack {
                    Text("内訳・相談メモ").font(.jp(15))
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.system(size: 16, weight: .light))
                }
                .padding(.horizontal, 18).padding(.vertical, 12).frame(minHeight: 52)
                .foregroundStyle(Color.paper).background(Color.ink, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("clip.details")
            if let rehearse {
                Text("デモを開始　／　\(plan.label)案").font(.jp(12)).foregroundStyle(Color.softInk)
                let layout = type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    demoLink("承認前", id: "clip.rehearse", action: rehearse)
                    if let checkOrder {
                        demoLink("請書照合", id: "clip.checkOrder", action: checkOrder)
                    }
                }
            }
        }
    }

    private func demoLink(_ stage: String, id: String, action: @escaping (DiningPlan) -> Void) -> some View {
        Button { action(plan) } label: {
            HStack(spacing: 4) {
                Text(stage).font(.jp(14))
                Image(systemName: "arrow.right").font(.system(size: 13))
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(plan.label)案で\(stage)のデモを開始")
        .accessibilityIdentifier(id)
    }
}

struct DiningSeatPicker: View {
    @Binding var selection: DiningPlan
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        HStack(spacing: 4) {
            ForEach(DiningPlan.allCases) { value in
                let active = selection == value
                Button {
                    withAnimation(reduced ? nil : .easeInOut(duration: 0.18)) { selection = value }
                } label: {
                    Text(value.label).font(.jp(16))
                        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(active ? Color.paper : Color.ink)
                        .background(active ? Color.ink : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("チェア \(value.label)")
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("clip.chairs.\(value.rawValue)")
            }
        }.padding(4).background(Color.panel, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct SeatingDiagram: View {
    let plan: DiningPlan
    var body: some View {
        GeometryReader { geo in
            // Keep one scale for both dimensions when a short display reduces the drawing area.
            let u = min(geo.size.width / 3800, geo.size.height / 2480)
            ZStack {
                Color.panel
                ForEach([-1, 1], id: \.self) { side in
                    let d = CGFloat(side)
                    ForEach([-1, 1], id: \.self) { position in
                        seat(u)
                            .rotationEffect(.degrees(side < 0 ? 180 : 0))
                            .offset(x: u * 525 * CGFloat(position), y: u * 790 * d)
                    }
                    if plan == .six {
                        seat(u)
                            .rotationEffect(.degrees(side < 0 ? 90 : -90))
                            .offset(x: u * 1365 * d)
                            .transition(.opacity)
                    }
                }
                let shape = RoundedRectangle(cornerRadius: 140 * u, style: .continuous)
                Image("stone", bundle: Brand.bundle).resizable().scaledToFill()
                    .frame(width: 2100 * u, height: 950 * u)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(Color.warm.opacity(0.36), lineWidth: 0.75) }
                    .shadow(color: Color.ink.opacity(0.17), radius: 52 * u, y: 45 * u)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(plan == .six ? "配置図　長辺に各2脚、短辺に各1脚" : "配置図　長辺に各2脚")
    }

    private func seat(_ u: CGFloat) -> some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 165 * u, style: .continuous)
                .fill(LinearGradient(colors: [Color.warm, Color.ink.opacity(0.86)], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: 130 * u, style: .continuous)
                .fill(LinearGradient(colors: [Color.paper.opacity(0.8), Color.panel.opacity(0.53)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 465 * u, height: 473 * u)
                .padding(.top, 6 * u)
        }
        .frame(width: 520 * u, height: 560 * u)
        .shadow(color: Color.ink.opacity(0.14), radius: 34 * u, y: 26 * u)
    }
}

private struct DiningMemo: View {
    @Environment(\.dismiss) private var dismiss
    let plan: DiningPlan

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("相談メモ").font(.jp(19)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("閉じる").accessibilityIdentifier("clip.memo.close")
            }.padding(.leading, 24).padding(.trailing, 12).padding(.vertical, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Dining Room").font(.latin(27, light: true))
                    Text("見本　／　\(plan.label)案").font(.jp(13)).foregroundStyle(Color.softInk)
                        .accessibilityIdentifier("clip.memo.plan")
                    Rectangle().fill(Color.line).frame(height: 1)
                    row("テーブル　1台", "DT-210", DiningPlan.table)
                    row("チェア　\(plan.label)", "DC-52　\(DiningPlan.yen(DiningPlan.chair)) / 脚", plan.chairsPrice)
                    row("ペンダント　1灯", "PL-40", DiningPlan.pendant)
                    Rectangle().fill(Color.line).frame(height: 1)
                    row("家具小計", "", plan.subtotal)
                    row("NAUS　6%", "", plan.service)
                    row("参考合計", "税・配送費別", plan.total)
                    ShareLink(item: plan.memo) {
                        Label("相談メモを共有", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .padding(.vertical, 6)
                            .background(Color.ink, in: RoundedRectangle(cornerRadius: 7))
                            .foregroundStyle(Color.paper)
                    }.buttonStyle(.plain).accessibilityIdentifier("clip.memo.share")
                    Text("ご注文やお申し込みは発生しません。").font(.jp(12)).foregroundStyle(Color.softInk)
                }
                .frame(maxWidth: 540, alignment: .leading).padding(24).frame(maxWidth: .infinity)
            }
        }.font(.jp(15)).foregroundStyle(Color.ink).background(Color.paper.ignoresSafeArea())
    }

    private func row(_ title: String, _ detail: String, _ amount: Int) -> some View {
        let key = VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.jp(15))
            if !detail.isEmpty { Text(detail).font(.jp(12)).foregroundStyle(Color.softInk) }
        }
        let price = Text(DiningPlan.yen(amount)).font(.latin(18))
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { key.fixedSize(); Spacer(minLength: 10); price.fixedSize() }
            VStack(alignment: .leading, spacing: 4) {
                key
                price.lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
