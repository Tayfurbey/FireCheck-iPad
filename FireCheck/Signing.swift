import Foundation

/// Uygulamanın imza süresi. Ücretsiz Apple hesabıyla (Sideloadly) imzalanan uygulamalar 7 gün sonra açılmaz;
/// bitiş tarihi uygulamanın içindeki imza profilinden (embedded.mobileprovision) okunur.
enum Signing {
    static let expiry: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { return nil }
        let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        else { return nil }
        return plist["ExpirationDate"] as? Date
    }()

    /// Kalan gün (kesirli); imza profili yoksa nil
    static var daysLeft: Double? { expiry.map { $0.timeIntervalSinceNow / 86400 } }

    /// Menüde gösterilecek satır
    static var summary: String? {
        guard let e = expiry, let d = daysLeft else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM HH:mm"
        if d < 0 { return "İmza süresi doldu — Sideloadly ile yeniden yükle" }
        return "İmza bitişi: \(f.string(from: e)) (\(Int(d.rounded(.down))) gün kaldı)"
    }

    /// Uyarı gerekiyorsa metni (son 2 gün)
    static var warning: String? {
        guard let d = daysLeft, d < 2 else { return nil }
        if d < 0 { return "Uygulamanın imza süresi doldu — Sideloadly ile yeniden yükle" }
        let h = Int((d * 24).rounded(.down))
        return h < 24 ? "İmza \(h) saat sonra bitiyor — Sideloadly ile yeniden yükle"
                      : "İmza yarın bitiyor — Sideloadly ile yeniden yükle"
    }
}
