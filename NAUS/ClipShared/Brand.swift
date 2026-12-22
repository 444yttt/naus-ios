import SwiftUI
import UIKit
import CoreText

enum Brand {
    // The app target puts the files in the main bundle. Playgrounds may use a resource bundle.
    static let bundle: Bundle = {
        var options = [Bundle.main]
        if let base = Bundle.main.resourceURL,
           let files = try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) {
            options += files.filter { $0.pathExtension == "bundle" }.compactMap { Bundle(url: $0) }
        }
        return options.first { $0.url(forResource: "ElmsSans", withExtension: "ttf") != nil } ?? .main
    }()

    static func loadFonts() {
        for (family, postScript) in [("ElmsSans", "ElmsSans-Thin"), ("NotoSansJP", "NotoSansJP-Thin")] {
            if UIFont(name: postScript, size: 14) == nil,
               let url = bundle.url(forResource: family, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
}

extension Color {
    static let paper = Color("NausPaper", bundle: Brand.bundle)
    static let ink = Color("NausInk", bundle: Brand.bundle)
    static let softInk = Color("NausSoftInk", bundle: Brand.bundle)
    static let warm = Color("NausWarm", bundle: Brand.bundle)
    static let line = Color("NausLine", bundle: Brand.bundle)
    static let panel = Color("NausPanel", bundle: Brand.bundle)

    static func displayAccent(_ value: String) -> Color {
        switch value {
        case "olive": return Color(red: 0.25, green: 0.30, blue: 0.20)
        case "graphite": return Color(red: 0.19, green: 0.22, blue: 0.25)
        case "clay": return Color(red: 0.52, green: 0.27, blue: 0.20)
        default: return .warm
        }
    }
}

extension Font {
    private static func brand(_ name: String, _ size: CGFloat, weight: Int) -> Font {
        let style: UIFont.TextStyle = size >= 22 ? .title2 : (size <= 13 ? .footnote : .body)
        let scaled = UIFontMetrics(forTextStyle: style).scaledValue(for: size)
        guard let base = UIFont(name: name, size: size) else {
            return .system(size: scaled, weight: weight < 400 ? .light : .regular)
        }
        let variation = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
        let descriptor = base.fontDescriptor.addingAttributes([variation: [0x77676874: weight]])
        return Font(UIFont(descriptor: descriptor, size: scaled))
    }
    static func latin(_ size: CGFloat, light: Bool = false) -> Font {
        brand("ElmsSans-Thin", size, weight: light ? 300 : 400)
    }
    static func jp(_ size: CGFloat) -> Font {
        brand("NotoSansJP-Thin", size, weight: 400)
    }
}

struct Wordmark: View {
    var body: some View {
        Image("logo", bundle: Brand.bundle).resizable().scaledToFit()
            .frame(width: 106).accessibilityLabel("NAUS")
    }
}

