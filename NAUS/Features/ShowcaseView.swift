import SwiftUI

/// A presenter can change scenes without modifying a project or any persisted display settings.
struct ShowcaseView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var seats: DiningPlan
    @State private var clipOrigin: ClipOrigin?
    @State private var run: Run?
    @State private var failure: String?
    let launch: Showcase
    let recipe: DisplayRecipe

    private enum ClipOrigin { case account, scenes }

    private struct Run: Identifiable {
        let id = UUID()
        let stage: RehearsalStage
        let store: AppStore
    }

    init(launch: Showcase, recipe: DisplayRecipe) {
        self.launch = launch
        self.recipe = recipe
        _seats = State(initialValue: launch.dining ?? .four)
        _clipOrigin = State(initialValue: launch.dining == nil ? nil : .account)
    }

    var body: some View {
        Group {
            if launch.external {
                // An incoming link can only open the public comparison, never a Studio scene.
                DiningClipView(initial: seats, close: { _ in dismiss() })
            } else if let clipOrigin {
                DiningClipView(initial: seats, close: { selected in
                    switch clipOrigin {
                    case .account:
                        dismiss()
                    case .scenes:
                        seats = selected
                        self.clipOrigin = nil
                    }
                }, rehearse: { selected in
                    start(.approval, selection: selected)
                }, checkOrder: { selected in
                    start(.awaiting, selection: selected)
                })
            } else if let run {
                VStack(spacing: 0) {
                    controls(for: run)
                    AppRoot()
                        .environmentObject(run.store)
                        .id(run.id)
                }
            } else {
                scenes
            }
        }
        .background(Color.paper.ignoresSafeArea())
        .foregroundStyle(Color.ink)
        .tint(recipe.accent == "walnut" ? Color.ink : Color.displayAccent(recipe.accent))
        .preferredColorScheme(.light)
        .alert("デモを開けませんでした", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("閉じる", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }

    private var scenes: some View {
        VStack(spacing: 0) {
            ZStack {
                Wordmark()
                HStack { Spacer(); close }.padding(.horizontal, 12)
            }.frame(height: 56)
            Line()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SectionTitle("Demo", detail: "市ヶ谷  ／  見本")
                    DiningSeatPicker(selection: $seats)
                    Button { clipOrigin = .scenes } label: {
                        HStack(spacing: 14) {
                            Photo("dining", ratio: 1.4).frame(width: 86)
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Dining Room").font(.latin(20))
                                Text("App Clip 体験").font(.jp(13)).foregroundStyle(Color.softInk)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right")
                        }
                        .padding(14).background(Color.panel, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                    }.accessibilityIdentifier("demo.clip")
                    Text("開始地点").font(.jp(14)).foregroundStyle(Color.softInk).padding(.top, 6)
                    VStack(spacing: 0) {
                        Line()
                        ForEach(RehearsalStage.allCases) { stage in
                            Button { start(stage, selection: seats) } label: {
                                HStack(spacing: 16) {
                                    Text(number(stage)).font(.latin(15)).foregroundStyle(Color.warm)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(stage.title).font(.jp(16))
                                        Text(stage.detail).font(.jp(12)).foregroundStyle(Color.softInk)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "arrow.right").font(.system(size: 15, weight: .light))
                                }.padding(.vertical, 15).frame(minHeight: 54)
                                    .multilineTextAlignment(.leading).contentShape(Rectangle())
                            }.accessibilityIdentifier("demo.stage." + stage.id)
                            Line()
                        }
                    }
                    Text("場面を切り替えると、デモ内の変更は破棄されます。")
                        .font(.jp(12)).foregroundStyle(Color.softInk)
                }
                .padding(24).frame(maxWidth: 680).frame(maxWidth: .infinity)
            }
        }.buttonStyle(TouchStyle()).font(.jp(15))
    }

    private func controls(for current: Run) -> some View {
        let origin = number(current.stage)
        return HStack(spacing: 0) {
            Button { run = nil } label: {
                Image(systemName: "list.bullet").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("開始地点の一覧").accessibilityIdentifier("demo.list")
            Spacer(minLength: 2)
            Menu {
                ForEach(RehearsalStage.allCases) { item in
                    Button("\(number(item))　\(item.title)") { start(item, selection: seats) }
                }
            } label: {
                HStack(spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        Text("\(origin) \(current.stage.title) ・ \(seats.label)").fixedSize()
                        Text("開始 \(origin) ・ \(seats.label)").fixedSize()
                        Text("開始 \(origin)").fixedSize()
                        Text(origin).lineLimit(1).minimumScaleFactor(0.5)
                    }.font(.jp(13))
                    Image(systemName: "chevron.down").font(.system(size: 11))
                }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("デモ　開始 \(origin)、\(seats.label)、開始地点の変更")
            .accessibilityIdentifier("demo.menu")
            Spacer(minLength: 2)
            Button { start(current.stage, selection: seats) } label: {
                Image(systemName: "arrow.counterclockwise")
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("この場面をやり直す").accessibilityIdentifier("demo.repeat")
            close
        }
        .font(.system(size: 16, weight: .light)).buttonStyle(.plain)
        .padding(.horizontal, 8).background(Color.panel)
    }

    private var close: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark").font(.system(size: 17, weight: .light))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.accessibilityLabel("デモを閉じる").accessibilityIdentifier("demo.close")
    }

    private func start(_ stage: RehearsalStage, selection: DiningPlan) {
        let isolated = AppStore(previewing: recipe)
        do {
            try isolated.loadRehearsal(stage, plan: selection)
            seats = selection
            clipOrigin = nil
            run = Run(stage: stage, store: isolated)
        } catch { failure = error.localizedDescription }
    }

    private func number(_ stage: RehearsalStage) -> String {
        String(format: "%02d", (RehearsalStage.allCases.firstIndex(of: stage) ?? 0) + 1)
    }
}
