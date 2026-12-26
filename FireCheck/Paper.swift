import SwiftUI

/// Kâğıdın çizilirken kullanılan renkleri. Serbest renkte çizgi ve koyuluk parlaklıktan türetilir.
struct Paper: Equatable {
    let background: UIColor
    let line: UIColor
    let isDark: Bool
    let hex: String

    static let white = Paper(.white), dark = Paper(.dark)

    init(_ c: PaperColor) {
        background = c.background
        line = c.line
        isDark = c.isDark
        hex = c.background.hex
    }

    /// Bozuk renk metninde nil: kâğıt siyaha düşmesin
    init?(hex h: String?) {
        guard let h, h.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else { return nil }
        let same = PaperColor.allCases.first { $0.background.hex == h.uppercased() }, c = UIColor(hex: h)
        // Siyah ve beyaz mürekkebin karşıtlığı bu parlaklıkta eşitlenir
        let dim = same?.isDark ?? (c.luminance < 0.2)
        background = c
        hex = h.uppercased()
        isDark = dim
        line = same?.line ?? c.mixed(dim ? .white : .black, 0.18)
    }

    static func == (a: Paper, b: Paper) -> Bool { a.hex == b.hex }

    var inkStyle: UIUserInterfaceStyle { isDark ? .dark : .light }
    /// Hazır yazılar
    var label: UIColor { background.mixed(isDark ? .white : .black, 0.66) }

    /// Süs rengi: zeminden ayrılana dek koyulaşır ya da açılır
    func tone(_ h: String) -> UIColor {
        var c = UIColor(hex: h)
        for _ in 0..<5 where c.contrast(background) < 1.7 { c = c.mixed(isDark ? .white : .black, 0.25) }
        return c
    }
    /// Yazı rengi: süsten daha belirgin olmalı
    func ink(_ c: UIColor) -> UIColor {
        var c = c
        for _ in 0..<6 where c.contrast(background) < 3 { c = c.mixed(isDark ? .white : .black, 0.2) }
        return c
    }
    /// Zemine karışmış soluk ton; saydamlık kullanılmaz ki üst üste binince koyulaşmasın
    func wash(_ h: String, _ k: CGFloat) -> UIColor { background.mixed(UIColor(hex: h), k) }
}

extension UIColor {
    func mixed(_ o: UIColor, _ k: CGFloat) -> UIColor {
        var a = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0)), b = a
        getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3)
        o.getRed(&b.0, green: &b.1, blue: &b.2, alpha: &b.3)
        return UIColor(red: a.0 + (b.0 - a.0) * k, green: a.1 + (b.1 - a.1) * k, blue: a.2 + (b.2 - a.2) * k, alpha: 1)
    }
    /// WCAG bağıl parlaklığı
    var luminance: CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func l(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * l(r) + 0.7152 * l(g) + 0.0722 * l(b)
    }
    func contrast(_ o: UIColor) -> CGFloat {
        let a = luminance, b = o.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// Seçilebilen bütün kâğıtlar. İlk 12'si `Page.style`'da, sonrakiler `Page.template`'te saklanır:
/// eski sürüm tanımadığı kâğıdı en yakın eski türle açar, not bozulmaz.
enum PaperKind: String, CaseIterable, Identifiable {
    case lined, narrow, wide, margin, seyes, handwriting, twoColumn, half, legal, blank
    case grid, smallGrid, bigGrid, plusGrid, dotted, engineering, millimeter, iso, hex, polar, semilog, music
    case cornell, lecture, problem, formula, lab, exam, mistakes, qa, reading, storyboard
    case checklist, daily, weekly, monthly, habit, meeting, project, budget, goals, journal, recipe
    case birthday, balloons, party, elegant, wedding, graduation, newYear, spring, program, guests, ticket, thanks
    case letter, airmail, postcard, botanical, sealed, love, parchment, sea
    case night, clouds, leaves, memphis, paws, stars, hills

    var id: String { rawValue }

    enum Category: String, CaseIterable, Identifiable {
        case notebook = "Defter", technical = "Kareli ve teknik", study = "Ders", plan = "Plan", event = "Etkinlik", letter = "Mektup", fancy = "Süslü"
        var id: String { rawValue }
        var kinds: [PaperKind] { PaperKind.allCases.filter { $0.category == self } }
    }

    var category: Category {
        switch self {
        case .lined, .narrow, .wide, .margin, .seyes, .handwriting, .twoColumn, .half, .legal, .blank: return .notebook
        case .grid, .smallGrid, .bigGrid, .plusGrid, .dotted, .engineering, .millimeter, .iso, .hex, .polar, .semilog, .music: return .technical
        case .cornell, .lecture, .problem, .formula, .lab, .exam, .mistakes, .qa, .reading, .storyboard: return .study
        case .checklist, .daily, .weekly, .monthly, .habit, .meeting, .project, .budget, .goals, .journal, .recipe: return .plan
        case .birthday, .balloons, .party, .elegant, .wedding, .graduation, .newYear, .spring, .program, .guests, .ticket, .thanks: return .event
        case .letter, .airmail, .postcard, .botanical, .sealed, .love, .parchment, .sea: return .letter
        case .night, .clouds, .leaves, .memphis, .paws, .stars, .hills: return .fancy
        }
    }

    var title: String {
        if let s = PaperStyle(rawValue: rawValue) { return s.title }
        switch self {
        case .wide: return "Geniş çizgili"
        case .margin: return "Kenar çizgili"
        case .seyes: return "Fransız çizgili"
        case .handwriting: return "Güzel yazı"
        case .twoColumn: return "İki sütun"
        case .half: return "Yarı çizgili"
        case .legal: return "Bloknot"
        case .smallGrid: return "Küçük kareli"
        case .bigGrid: return "Büyük kareli"
        case .plusGrid: return "Artı ızgara"
        case .engineering: return "Mühendis kâğıdı"
        case .hex: return "Altıgen"
        case .polar: return "Kutupsal"
        case .semilog: return "Yarı logaritmik"
        case .lecture: return "Ders notu"
        case .problem: return "Problem çözümü"
        case .formula: return "Formül kâğıdı"
        case .lab: return "Laboratuvar föyü"
        case .exam: return "Sınav planı"
        case .mistakes: return "Yanlış defteri"
        case .qa: return "Soru - cevap"
        case .reading: return "Okuma özeti"
        case .storyboard: return "Resimli taslak"
        case .monthly: return "Aylık plan"
        case .habit: return "Alışkanlık takibi"
        case .meeting: return "Toplantı notu"
        case .project: return "Proje panosu"
        case .budget: return "Bütçe"
        case .goals: return "Hedefler"
        case .journal: return "Günlük"
        case .recipe: return "Tarif kartı"
        case .birthday: return "Doğum günü"
        case .balloons: return "Balonlar"
        case .party: return "Konfeti partisi"
        case .elegant: return "Zarif davet"
        case .wedding: return "Düğün"
        case .graduation: return "Mezuniyet"
        case .newYear: return "Yılbaşı"
        case .spring: return "Bahar daveti"
        case .program: return "Etkinlik programı"
        case .guests: return "Davetli listesi"
        case .ticket: return "Bilet"
        case .thanks: return "Teşekkür kartı"
        case .letter: return "Klasik mektup"
        case .airmail: return "Uçak postası"
        case .postcard: return "Kartpostal"
        case .botanical: return "Botanik mektup"
        case .sealed: return "Mühürlü mektup"
        case .love: return "Sevgi mektubu"
        case .parchment: return "Parşömen"
        case .sea: return "Deniz"
        case .night: return "Gece göğü"
        case .clouds: return "Bulutlar"
        case .leaves: return "Yapraklar"
        case .memphis: return "Renkli şekiller"
        case .paws: return "Patiler"
        case .stars: return "Yıldızlar"
        case .hills: return "Tepeler"
        default: return rawValue
        }
    }

    /// Eski sürümün çizeceği en yakın tür
    var base: PaperStyle {
        if let s = PaperStyle(rawValue: rawValue) { return s }
        switch category {
        case .technical: return .grid
        case .event, .fancy: return .blank
        default: return .lined
        }
    }

    /// Tasarımın kendi rengi; başka renk de seçilebilir
    var tint: String? {
        switch self {
        case .legal: return "#FFF6B8"
        case .engineering: return "#EDF5E4"
        case .birthday: return "#FFF8EC"
        case .balloons: return "#EFF7FF"
        case .party: return "#FFF5F8"
        case .elegant: return "#FBF7EC"
        case .wedding: return "#FDF8F5"
        case .newYear: return "#EEF6F8"
        case .spring: return "#FFF9F2"
        case .botanical: return "#FAFAF0"
        case .love: return "#FFF1F3"
        case .parchment: return "#F1E1BF"
        case .sea: return "#F2FAFB"
        case .night: return "#141B3C"
        case .clouds: return "#EAF4FD"
        case .recipe: return "#FFFAF0"
        case .hills: return "#FDF6EC"
        default: return nil
        }
    }

    /// Süsü tasarımın kendisi olanlar: "Kâğıt çizgileri" kapalı dışa aktarılsa da kalır
    var isDesign: Bool { [.event, .letter, .fancy].contains(category) }
    /// Geniş tahtada yalnızca tekrar eden desenler anlamlı
    var fitsBoard: Bool {
        category == .technical && self != .polar && self != .semilog && self != .engineering || [.blank, .lined, .narrow, .wide].contains(self) || [.stars, .clouds, .leaves, .memphis, .paws].contains(self)
    }
    /// Sayfa dolunca altına eklenen sayfa: davetin arkası boş gelir
    var next: PaperKind { category == .event ? .blank : self }

    /// Kutuların hizalandığı ızgara
    var grid: CGFloat? {
        switch self {
        case .grid, .dotted, .millimeter, .plusGrid: return 25
        case .smallGrid: return 16
        case .bigGrid: return 50
        case .engineering: return 20
        default: return nil
        }
    }
    /// Yakın yazmada satır başı bu kadar iner
    var row: CGFloat {
        switch self {
        case .narrow: return 24
        case .wide: return 44
        case .grid, .dotted, .millimeter, .plusGrid, .smallGrid: return 32
        case .checklist: return 38
        case .handwriting: return 72
        case .music: return 96
        default: return 32
        }
    }
}

extension Page {
    var kind: PaperKind {
        get { template.flatMap(PaperKind.init) ?? PaperKind(rawValue: style.rawValue) ?? .blank }
        set {
            style = newValue.base
            template = PaperStyle(rawValue: newValue.rawValue) == nil ? newValue.rawValue : nil
        }
    }

    init(kind: PaperKind, aspect: Double, hex: String? = nil) {
        self.init(aspect: aspect)
        self.kind = kind
        paperHex = hex
    }

    /// Bu sayfanın devamı olacak boş sayfa
    var following: Page { pdf == nil ? Page(kind: kind.next, aspect: aspect, hex: paperHex) : Page() }
}

extension Note {
    var paper: Paper { Paper(hex: paperHex) ?? Paper(paperColor) }

    /// `paperColor` hep doldurulur: eski sürüm serbest rengi bilmez, en azından koyuluğu tutar
    mutating func setPaper(hex: String) {
        guard let p = Paper(hex: hex) else { return }
        let same = PaperColor.allCases.first { $0.background.hex == p.hex }
        paperColor = same ?? (p.isDark ? .dark : .white)
        paperHex = same == nil ? p.hex : nil
    }

    /// PDF özgün görünümde hep açık zeminli olduğundan koyu kâğıt mürekkebi okunmaz yapar
    mutating func dropDarkPaper() {
        guard paper.isDark else { return }
        paperColor = .white
        paperHex = nil
    }

    /// Sayfanın zemini. Bütün sayfalar tek tuvalde olduğundan mürekkep ya hep açık ya hep koyu görünümdedir;
    /// öteki gruptaki sayfa rengi yok sayılır.
    func paper(for page: Page, themed: Bool = true) -> Paper {
        let base = themed && page.pdf == nil && hasPDF && pdfTheme == .dark && !paper.isDark ? Paper.dark : paper
        if page.pdf == nil, let p = Paper(hex: page.paperHex), p.isDark == base.isDark { return p }
        return base
    }

    /// Sayfadaki metin ve şekillerin altındaki zemin
    func itemPaper(for page: Page) -> Paper {
        page.pdf == nil ? paper(for: page) : (effectivePDFTheme == .dark ? .dark : .white)
    }
    func itemPaper(on id: UUID) -> Paper { pages.first { $0.id == id }.map { itemPaper(for: $0) } ?? paper }
}
