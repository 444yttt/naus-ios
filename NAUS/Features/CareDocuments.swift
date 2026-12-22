import SwiftUI
import PDFKit
import UniformTypeIdentifiers
import UIKit

struct CareFileList: View {
    let asset: CareAsset
    let residence: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Page {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(asset.name)
                    Text(asset.room + "   /   " + asset.number).font(.latin(14)).foregroundStyle(Color.softInk)
                }
                VStack(spacing: 0) {
                    ForEach(asset.documents) { document in
                        Line()
                        NavigationLink {
                            CareDocumentBody(asset: asset, document: document, residence: residence)
                        } label: {
                            ListRow(document.rawValue, detail: "PDF", icon: "doc.text").frame(minHeight: 60)
                        }
                        .buttonStyle(.plain)
                    }
                    Line()
                }
            }
            .background(Color.paper)
            .navigationTitle("関連書類")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } } }
        }
    }
}

struct CareDocumentPreview: View {
    let asset: CareAsset
    let document: CareDocument
    let residence: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CareDocumentBody(asset: asset, document: document, residence: residence)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } } }
        }
    }
}

private struct CareDocumentBody: View {
    let asset: CareAsset
    let document: CareDocument
    let residence: String
    @State private var export = false
    @State private var failed = false
    @State private var pdf: Data?

    private var entries: [(String, String)] {
        let common = [
            ("物件", asset.residenceName(in: residence)), ("家具", asset.name),
            ("品番", asset.sku), ("管理番号", asset.number)
        ]
        switch document {
        case .manual:
            return common + [
                ("設置", "転倒を防ぐため、水平で安定した場所に設置してください。"),
                ("お手入れ", "電源を切り、プラグを抜いて本体が冷えてから、柔らかい乾いた布で拭き取ってください。"),
                ("点検", "異常がある場合は使用を中止し、メーカーの正式な説明書と照らしてご相談ください。")
            ]
        case .warranty:
            return common + [
                ("納品日", asset.receivedText), ("対象", "照明本体"),
                ("受付", "Collection の該当製品から「修理・点検」を選び、不具合の内容と写真をお送りください。"),
                ("保証範囲", "保証期間と適用条件は、メーカー発行の保証書をご確認ください。")
            ]
        case .receipt:
            return common + [
                ("注文番号", asset.orderNumber), ("受領日", asset.receivedText),
                ("設置場所", asset.room), ("受領数量", "1" + asset.unit + "（本管理番号分）")
            ]
        case .spec:
            return common + [
                ("注文番号", asset.orderNumber), ("寸法", asset.dimensions),
                ("仕上げ", asset.finish), ("向き", asset.orientation.isEmpty ? "指定なし" : asset.orientation)
            ]
        }
    }

    var body: some View {
        Group {
            if let pdf {
                CarePDFCanvas(data: pdf)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.paper)
        .navigationTitle(document.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if pdf == nil { pdf = renderPDF() }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { export = true } label: {
                    Image(systemName: "square.and.arrow.down").frame(width: 44, height: 44)
                }
                .accessibilityLabel("PDFを保存")
                .disabled(pdf == nil)
            }
        }
        .fileExporter(isPresented: $export, document: CarePDFFile(data: pdf ?? Data()),
                      contentType: .pdf, defaultFilename: asset.number + "_" + document.rawValue + "_見本") {
            result in
            if case .failure = result { failed = true }
        }
        .alert("PDFを保存できませんでした", isPresented: $failed) { Button("閉じる") {} }
    }

    private func renderPDF() -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        return renderer.pdfData { context in
            let ink = UIColor(red: 0.14, green: 0.095, blue: 0.08, alpha: 1)
            let warm = UIColor(red: 0.46, green: 0.38, blue: 0.32, alpha: 1)
            func draw(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat,
                      size: CGFloat, color: UIColor) {
                (text as NSString).draw(in: CGRect(x: x, y: y, width: width, height: 92),
                                        withAttributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: color])
            }
            func startPage() {
                context.beginPage()
                draw("N  A  U  S", x: 42, y: 42, width: 230, size: 17, color: ink)
                draw("SAMPLE   /   見本", x: 439, y: 45, width: 120, size: 12, color: warm)
                draw(document.rawValue, x: 42, y: 114, width: 511, size: 25, color: ink)
                draw("デモ用の見本です。メーカーや販売者が発行した正式な書類ではありません。",
                     x: 42, y: 779, width: 511, size: 11, color: warm)
            }
            startPage()
            var y: CGFloat = 189
            for (key, value) in entries {
                let measured = (value as NSString).boundingRect(
                    with: CGSize(width: 376, height: CGFloat.greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: [.font: UIFont.systemFont(ofSize: 15)], context: nil
                )
                let height = max(54, min(92, ceil(measured.height) + 2) + 26)
                if y + height > 740 {
                    startPage()
                    y = 189
                }
                context.cgContext.setFillColor(warm.withAlphaComponent(0.35).cgColor)
                context.cgContext.fill(CGRect(x: 42, y: y, width: 511, height: 0.5))
                draw(key, x: 42, y: y + 15, width: 121, size: 14, color: warm)
                draw(value, x: 177, y: y + 14, width: 376, size: 15, color: ink)
                y += height
            }
        }
    }
}

private struct CarePDFCanvas: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(data: data)
        view.autoScales = true
        view.backgroundColor = UIColor(Color.panel)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}
}

private struct CarePDFFile: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
