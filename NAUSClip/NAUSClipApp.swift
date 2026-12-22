import SwiftUI

@main
@MainActor
struct NAUSClipApp: App {
    @State private var plan = DiningPlan.four
    @State private var invocation = UUID()

    init() { Brand.loadFonts() }

    var body: some Scene {
        WindowGroup {
            DiningClipView(initial: plan)
                .id(invocation)
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { receive(url) }
                }
                .onOpenURL(perform: receive)
                .preferredColorScheme(.light)
                .environment(\.locale, Locale(identifier: "ja_JP"))
        }
    }

    private func receive(_ url: URL) {
        guard let resolved = DiningPlan.resolve(url, clipID: Bundle.main.bundleIdentifier ?? "studio.naus.app.Clip") else { return }
        plan = resolved
        invocation = UUID()
    }
}
