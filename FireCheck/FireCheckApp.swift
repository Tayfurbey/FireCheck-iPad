import SwiftUI

@main
struct FireCheckApp: App {
    @StateObject private var store: Store

    init() {
        #if DEBUG
        // Arayüz testi: ayrı, boş bir klasörde ve parmakla çizim açık başlar
        if ProcessInfo.processInfo.arguments.contains("-uitest") {
            UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!)
            var t = ToolSettings()
            t.fingerDraws = true
            t.store()
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("uitest")
            if !ProcessInfo.processInfo.arguments.contains("-keep") { try? FileManager.default.removeItem(at: dir) }
            let s = Store(root: dir)
            // Klasör seçme testi için Dosyalar'da görünen bir klasör
            try? FileManager.default.createDirectory(at: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Deneme"), withIntermediateDirectories: true)
            if ProcessInfo.processInfo.arguments.contains("-samplepdf") {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("Ornek.pdf")
                let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { c in
                    for i in 1...3 {
                        c.beginPage()
                        ("Isı Transferi - Bölüm \(i)" as NSString).draw(at: CGPoint(x: 60, y: 60), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 24)])
                        for l in 0..<25 { ("Fourier yasası: q = -k dT/dx, satır \(l)" as NSString).draw(at: CGPoint(x: 60, y: 120 + l * 24), withAttributes: [.font: UIFont.systemFont(ofSize: 13)]) }
                    }
                }
                try? data.write(to: url)
                _ = s.importPDF(from: url, folder: nil)
            }
            _store = StateObject(wrappedValue: s)
            return
        }
        #endif
        _store = StateObject(wrappedValue: Store())
    }

    var body: some Scene {
        WindowGroup { LibraryView().environmentObject(store).environment(\.locale, Locale(identifier: "tr_TR")).statusBarHidden().persistentSystemOverlays(.hidden) }
    }
}
