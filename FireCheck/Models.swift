import UIKit

/// Belge koordinatları: her sayfa 800 birim genişliğindedir, sayfalar alt alta dizilir.
enum Layout {
    static let pageWidth: CGFloat = 800
    static let gap: CGFloat = 18
    /// Geniş tahta: sayfa sınırı olmadan çalışmak için yaklaşık 36 sayfalık tek yüzey
    static let boardWidth: Double = 4800
    static let a4Aspect: Double = 297.0 / 210.0
}

struct Folder: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var colorHex: String
    // Sonradan eklenen alanlar hep isteğe bağlıdır: eski sürümle kaydedilmiş dosyalar açılmaya devam etsin
    var parentID: UUID?
    var locked: Bool?
}

/// Kaydedilebilir nokta
struct Pt: Codable, Hashable {
    var x: Double, y: Double
    init(_ p: CGPoint) { x = p.x; y = p.y }
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    var cg: CGPoint { CGPoint(x: x, y: y) }
}

enum PaperStyle: String, Codable, CaseIterable, Identifiable {
    case lined, narrow, grid, millimeter, dotted, iso, cornell, checklist, daily, weekly, music, blank
    var id: String { rawValue }
    var title: String {
        switch self {
        case .lined: return "Çizgili"
        case .narrow: return "Dar çizgili"
        case .millimeter: return "Milimetrik"
        case .iso: return "İzometrik"
        case .checklist: return "Yapılacaklar"
        case .daily: return "Günlük plan"
        case .weekly: return "Haftalık plan"
        case .music: return "Nota (müzik)"
        case .grid: return "Kareli"
        case .dotted: return "Noktalı"
        case .cornell: return "Cornell"
        case .blank: return "Boş"
        }
    }
}

enum PaperColor: String, Codable, CaseIterable, Identifiable {
    case white, cream, yellow, dark, blue, black
    var id: String { rawValue }
    var title: String {
        switch self {
        case .white: return "Beyaz"
        case .cream: return "Krem"
        case .yellow: return "Sarı"
        case .blue: return "Lacivert"
        case .black: return "Siyah"
        case .dark: return "Koyu"
        }
    }
    var background: UIColor {
        switch self {
        case .white: return .white
        case .cream: return UIColor(hex: "#FBF5E6")
        case .yellow: return UIColor(hex: "#FFF6B8")
        case .blue: return UIColor(hex: "#16305C")
        case .black: return .black
        case .dark: return UIColor(hex: "#1E1F24")
        }
    }
    var line: UIColor {
        switch self {
        case .white: return UIColor(hex: "#CBD8E8")
        case .cream: return UIColor(hex: "#DCCFB2")
        case .yellow: return UIColor(hex: "#D9C76A")
        case .blue: return UIColor(hex: "#3C5B92")
        case .black: return UIColor(hex: "#33353B")
        case .dark: return UIColor(hex: "#3B3E48")
        }
    }
    /// PencilKit koyu görünümde siyah mürekkebi beyaza çevirir; mürekkep kâğıda göre çizilir.
    var inkStyle: UIUserInterfaceStyle { isDark ? .dark : .light }
    var isDark: Bool { self == .dark || self == .blue || self == .black }
}

/// PDF sayfaları için okuma görünümü
enum PDFTheme: String, Codable, CaseIterable, Identifiable {
    case original, dark, sepia
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: return "Özgün"
        case .dark: return "Karanlık"
        case .sepia: return "Sepya"
        }
    }
}

enum PageSize: String, CaseIterable, Identifiable {
    case a4, a4Wide, letter, letterWide, square, board
    var id: String { rawValue }
    var title: String {
        switch self {
        case .a4: return "A4 dikey"
        case .a4Wide: return "A4 yatay"
        case .letter: return "Letter dikey"
        case .letterWide: return "Letter yatay"
        case .square: return "Kare"
        case .board: return "Geniş tahta"
        }
    }
    var aspect: Double {
        switch self {
        case .a4: return Layout.a4Aspect
        case .a4Wide: return 210.0 / 297.0
        case .letter: return 11 / 8.5
        case .letterWide: return 8.5 / 11
        case .square, .board: return 1
        }
    }
    func page(_ kind: PaperKind, hex: String? = nil) -> Page {
        var p = Page(kind: kind, aspect: aspect, hex: hex)
        if self == .board { p.width = Layout.boardWidth }
        return p
    }
}

struct PDFRef: Codable, Hashable {
    var file: String
    var index: Int
}

struct Page: Codable, Identifiable, Hashable {
    var id = UUID()
    /// Eski sürümlerin de bildiği tür. Yeni kâğıtlar `template`'tedir; okurken ve yazarken `kind` kullanılır.
    var style: PaperStyle = .lined
    var pdf: PDFRef?
    /// yükseklik / genişlik
    var aspect: Double = Layout.a4Aspect
    var bookmarked: Bool?
    /// Yalnızca geniş tahtada dolu
    var width: Double?
    var w: CGFloat { CGFloat(width ?? Double(Layout.pageWidth)) }
    var height: CGFloat { w * CGFloat(aspect) }
    var isBoard: Bool { width != nil }
    /// PDF'in sağına açılan yazı alanı (PDF genişliğine oran). Sayfa genişliği değişmez, PDF daralır.
    var margin: Double?
    var pdfW: CGFloat { w / CGFloat(1 + (margin ?? 0)) }
    /// Sayfanın saat yönünde kaç çeyrek döndürüldüğü (nil = hiç). PDF dosyası değişmez, çizilirken döndürülür.
    var turn: Int?
    /// 12 eski tür dışındaki kâğıdın adı (`PaperKind`)
    var template: String?
    /// Yalnızca bu sayfanın rengi (nil = notun rengi)
    var paperHex: String?
    /// Sayfa genişliği hep aynı kaldığından kenar açmak ve döndürmek ölçeği değiştirir: bir birim, özgün sayfada kaç birimdi?
    var unitFactor: Double {
        let m = 1 + (margin ?? 0)
        return (turn ?? 0) % 2 == 0 ? m : m / max(0.01, aspect * m)
    }
}

enum ShapeKind: String, Codable, CaseIterable, Identifiable {
    case line, arrow, doubleArrow, rect, roundRect, ellipse, triangle, diamond, pentagon, hexagon, star, length, area, polygon
    var id: String { rawValue }
    static var pickable: [ShapeKind] { allCases.filter { $0 != .polygon } }
    var title: String {
        switch self {
        case .line: return "Çizgi"
        case .arrow: return "Ok"
        case .doubleArrow: return "Çift ok"
        case .rect: return "Dikdörtgen"
        case .roundRect: return "Yuvarlak köşeli"
        case .ellipse: return "Elips"
        case .triangle: return "Üçgen"
        case .diamond: return "Eşkenar"
        case .pentagon: return "Beşgen"
        case .hexagon: return "Altıgen"
        case .star: return "Yıldız"
        case .length: return "Uzunluk ölç"
        case .area: return "Alan ölç"
        case .polygon: return "Çokgen"
        }
    }
    var icon: String {
        switch self {
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .doubleArrow: return "arrow.left.and.right"
        case .rect: return "rectangle"
        case .roundRect: return "app"
        case .ellipse: return "circle"
        case .triangle: return "triangle"
        case .diamond: return "diamond"
        case .pentagon: return "pentagon"
        case .hexagon: return "hexagon"
        case .star: return "star"
        case .length: return "ruler"
        case .area: return "square.dashed"
        case .polygon: return "scribble"
        }
    }
    /// İki uçlu şekiller: yönü `points` belirler
    var isLine: Bool { [.line, .arrow, .doubleArrow, .length].contains(self) }
    var isMeasure: Bool { self == .length || self == .area }
}

struct ShapeSpec: Codable, Hashable {
    var kind: ShapeKind
    var strokeHex: String?
    var strokeWidth: Double = 2.5
    var fillHex: String?
    var fillAlpha: Double = 0.25
    /// 0 düz, 1 kesikli, 2 noktalı
    var dash: Int = 0
    /// Kutuya göre 0...1 noktalar (çizgilerin uçları ve serbest çokgen)
    var points: [Pt] = []
}

/// Sayfaya yerleştirilen metin, resim, şekil, grafik ya da yorum. Konumu sayfanın sol üstüne göredir.
struct Item: Codable, Identifiable, Hashable {
    var id = UUID()
    var pageID: UUID
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var text: String?
    var image: String?
    var fontSize: Double = 22
    var colorHex: String = "#1C1C1E"
    var rotation: Double?
    var opacity: Double?
    var font: String?
    var bold: Bool?
    var italic: Bool?
    var underline: Bool?
    /// 0 sol, 1 orta, 2 sağ
    var align: Int?
    var backHex: String?
    var shape: ShapeSpec?
    var graph: GraphSpec?
    var comment: String?
    var resolved: Bool?
    /// "page:<uuid>", "note:<uuid>" ya da web adresi
    var link: String?
    /// Açılıp kapanan not kâğıdı; `frame` düğmesinin yeridir
    var fold: Fold?
    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    var angle: CGFloat { CGFloat(rotation ?? 0) }
}

/// Yazının üstünü kapatan bant. Uçları sayfa koordinatlarındadır.
struct Tape: Codable, Identifiable, Hashable {
    var id = UUID()
    var pageID: UUID
    var a: Pt
    var b: Pt
    var width: Double
    var colorHex: String
    var pattern = 0
    var revealed = false
    var length: CGFloat { max(1, Shapes.dist(a.cg, b.cg)) }
    var angle: CGFloat { CGFloat(atan2(b.y - a.y, b.x - a.x)) }
    var center: CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
}

/// Ölçüm ölçeği: bir belge biriminin gerçek uzunluğu
struct MeasureScale: Codable, Hashable {
    var perUnit: Double
    var unit: String
    /// Kalibre edilmemiş A4: sayfa genişliği 210 mm
    static let paper = MeasureScale(perUnit: 210.0 / 800.0, unit: "mm")
    func text(_ v: Double, square: Bool = false) -> String {
        String(format: v >= 100 ? "%.0f" : v >= 10 ? "%.1f" : "%.2f", v).replacingOccurrences(of: ".", with: ",") + " " + unit + (square ? "²" : "")
    }
}

struct TranscriptLine: Codable, Hashable {
    var time: Double
    var text: String
}

struct Recording: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var start: Date
    var duration: Double
    /// İçe aktarılan sesin uzantısı; kendi kayıtlarımız m4a
    var ext: String?
    var transcript: [TranscriptLine]?
    var file: String { "\(id.uuidString).\(ext ?? "m4a")" }

    /// Süren ya da yarıda kalmış kendi kaydımız; içe aktarılan .aac'nin başlangıcı uzak geçmiştedir
    static let rawExt = "aac"
    var isRaw: Bool { ext == Self.rawExt && start != .distantPast }

    /// Yarıda kesilen döküm, var olan dökümün yerine geçmez
    mutating func adopt(_ lines: [TranscriptLine], complete: Bool) {
        guard !lines.isEmpty, complete || transcript == nil else { return }
        transcript = lines
    }
}

struct Note: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var folderID: UUID?
    var created = Date()
    var modified = Date()
    var favorite = false
    var trashedAt: Date?
    var paperColor: PaperColor = .white
    var pages: [Page]
    var items: [Item] = []
    var recordings: [Recording] = []
    var tapes: [Tape]?
    var cover: String?
    var scale: MeasureScale?
    var opened: Date?
    /// Kaydırma bırakılınca sayfa başına oturur
    var snapPages: Bool?
    /// PDF sayfalarının okuma görünümü (nil = özgün)
    var pdfTheme: PDFTheme?
    /// Hazır altı renk dışında seçilen kâğıt rengi
    var paperHex: String?

    var isBoard: Bool { pages.first?.isBoard ?? false }
    var hasPDF: Bool { pages.contains { $0.pdf != nil } }
    var effectivePDFTheme: PDFTheme { pdfTheme ?? .original }
    /// PencilKit koyu görünümde siyah mürekkebi beyaza çevirir; PDF karanlık modda da aynı davranış kullanılır.
    var inkStyle: UIUserInterfaceStyle { (hasPDF ? pdfTheme == .dark : paper.isDark) ? .dark : .light }

    func pageBackground(for page: Page) -> UIColor {
        if page.pdf != nil {
            switch effectivePDFTheme {
            case .dark: return UIColor(hex: "#1C1C1E")
            case .sepia: return UIColor(hex: "#F5EDD6")
            case .original: return .white
            }
        }
        return paper(for: page).background
    }

    /// Sayfaların belge koordinatlarındaki dikdörtgenleri
    var pageRects: [CGRect] {
        var y: CGFloat = 0
        return pages.map { p in
            defer { y += p.height + Layout.gap }
            return CGRect(x: 0, y: y, width: p.w, height: p.height)
        }
    }
    var docSize: CGSize { CGSize(width: pages.map(\.w).max() ?? Layout.pageWidth, height: pageRects.last?.maxY ?? 0) }
}

/// Sayfa başına aranabilir metin: PDF'in kendi metni + el yazısından tanınan metin
struct PageText: Codable {
    var pdf: String?
    var ink: String?
    var inkSignature: String?
}

extension UIColor {
    convenience init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex.replacingOccurrences(of: "#", with: "")).scanHexInt64(&v)
        self.init(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                  blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    var hex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r), c(g), c(b))
    }
}

extension Note {
    /// Sayfadaki ölçü çizgilerinin ölçeği: kenar açılınca ya da sayfa dönünce içerik küçülüp büyür
    func scale(on page: UUID) -> MeasureScale? {
        guard let m = pages.first(where: { $0.id == page })?.unitFactor, m != 1 else { return scale }
        var s = scale ?? .paper
        s.perUnit *= m
        return s
    }
}
