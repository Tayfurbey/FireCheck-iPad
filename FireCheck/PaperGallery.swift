import PencilKit
import SwiftUI

/// Önizlemeli kâğıt seçici. Yeni not, sayfa ekleme, açık not ve ayarlar aynı pencereyi kullanır.
struct PaperGallery: View {
    enum Scope: Hashable { case page, note, new, create, standard }
    struct Pick {
        var kind: PaperKind
        var hex: String
        var scope: Scope
        var size: PageSize
    }

    /// Birden çoksa üstte seçtirilir
    let scopes: [Scope]
    let board: Bool
    /// Seçilebilecek renklerin koyuluğu: tek sayfada notla, PDF'li notta açık zeminle aynı olmalı
    let dark: Bool
    let hasPDF: Bool
    /// Boyut yalnızca boş nota, yeni nota ve yeni sayfaya uygulanır
    let sizing: Bool
    let done: (Pick) -> Void
    @State private var kind: PaperKind
    @State private var hex: String
    @State private var scope: Scope
    @State private var size: PageSize
    @State private var category: PaperKind.Category
    /// Kullanıcı rengi kendisi seçti; tasarımın önerdiği renk artık onu değiştirmez
    @State private var chose = false
    private let startHex: String

    init(scopes: [Scope], kind: PaperKind, hex: String, size: PageSize = .a4, board: Bool = false, dark: Bool = false, hasPDF: Bool = false, sizing: Bool = false, done: @escaping (Pick) -> Void) {
        self.scopes = scopes
        self.board = board
        self.dark = dark
        self.hasPDF = hasPDF
        self.sizing = sizing
        self.done = done
        startHex = hex
        _kind = State(initialValue: kind)
        _hex = State(initialValue: hex)
        _scope = State(initialValue: scopes[0])
        _size = State(initialValue: size)
        _category = State(initialValue: kind.category)
    }

    private var categories: [PaperKind.Category] { PaperKind.Category.allCases.filter { !kinds($0).isEmpty } }
    private func kinds(_ c: PaperKind.Category) -> [PaperKind] { c.kinds.filter { !board || $0.fitsBoard } }

    private func allowed(_ h: String, _ s: Scope? = nil) -> Bool {
        guard let p = Paper(hex: h) else { return false }
        switch s ?? scope {
        case .page, .new: return p.isDark == dark
        case .note: return !hasPDF || !p.isDark
        case .create, .standard: return true
        }
    }
    private func choose(_ k: PaperKind) {
        kind = k
        if !chose { hex = k.tint.flatMap { allowed($0) ? $0 : nil } ?? startHex }
    }

    private var ok: String {
        switch scope {
        case .page: return "Bu sayfaya uygula"
        case .note: return "Bütün nota uygula"
        case .new: return "Sayfayı ekle"
        case .create: return "Notu oluştur"
        case .standard: return "Seç"
        }
    }

    var body: some View {
        SheetShell(title: "Kâğıt", ok: ok, enabled: allowed(hex), act: { done(Pick(kind: kind, hex: hex, scope: scope, size: size)) }) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    if scopes.count > 1 {
                        Picker("Nereye", selection: $scope) {
                            ForEach(scopes, id: \.self) { s in Text(s == .page ? "Bu sayfa" : s == .note ? "Bütün not" : "Yeni sayfa").tag(s) }
                        }
                        .pickerStyle(.segmented)
                    }
                    colors
                    if !allowed(hex) || (scope == .page || scope == .new) && !chose && kind.tint.map({ !allowed($0) }) == true { Text(warning).font(.footnote).foregroundStyle(.secondary) }
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories) { c in
                            Button { category = c } label: {
                                Text(c.rawValue).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 40)
                                    .background(Capsule().fill(category == c ? accent : Color(.secondarySystemFill)))
                                    .foregroundStyle(category == c ? .white : .primary).contentShape(Capsule())
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(category == c ? .isSelected : []).accessibilityIdentifier("paperCategory-\(c.rawValue)")
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 10)
                Divider()
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 18)], spacing: 20) {
                        ForEach(kinds(category)) { k in tile(k) }
                    }
                    .padding(20)
                }
                .id(category)
            }
        }
        .onChange(of: scope) { _ in if !chose { choose(kind) } }
    }

    private var warning: String {
        if hasPDF, !dark { return "PDF'li notta koyu kâğıt kullanılamaz; mürekkep PDF'in üstünde okunmaz olur." }
        if scope == .note { return "Bu notta yalnızca açık renkler kullanılabilir." }
        return dark ? "Not koyu kâğıtlı. Tek sayfada açık renk için önce “Bütün not”u seç: mürekkep bütün notta aynı görünümdedir."
            : "Not açık kâğıtlı. Tek sayfada koyu renk için “Bütün not”u seç: mürekkep bütün notta aynı görünümdedir."
    }

    private var colors: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Self.swatches, id: \.hex) { w in
                        let on = hex == w.hex, can = allowed(w.hex)
                        Button { hex = w.hex; chose = true } label: {
                            Circle().fill(Color(UIColor(hex: w.hex))).frame(width: 30, height: 30)
                                .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1))
                                .overlay(Circle().stroke(accent, lineWidth: on ? 3 : 0).padding(-4))
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(!can).opacity(can ? 1 : 0.25)
                        .accessibilityLabel(w.name).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("paperColor-\(w.name)")
                    }
                }
            }
            ColorPicker(selection: Binding(get: { Color(UIColor(hex: hex)) }, set: { hex = UIColor($0).hex; chose = true }), supportsOpacity: false) { Text("Başka renk").font(.subheadline) }
                .fixedSize().padding(.leading, 6).accessibilityIdentifier("paperColorCustom")
            if sizing, scope != .page, scope != .standard {
                Picker("Boyut", selection: $size) { ForEach(PageSize.allCases.filter { $0 != .board }) { Text($0.title).tag($0) } }.pickerStyle(.menu).fixedSize()
            }
        }
    }

    static let swatches: [(name: String, hex: String)] = PaperColor.allCases.map { ($0.title, $0.background.hex) } + [
        ("Pembe", "#FDE7EC"), ("Şeftali", "#FFE9DA"), ("Nane", "#E2F4EA"), ("Gök mavisi", "#E3F0FC"), ("Lavanta", "#EEE8FA"),
        ("Kraft", "#D9BC92"), ("Orman", "#1E3A32"), ("Bordo", "#4A1F2B")]

    private func tile(_ k: PaperKind) -> some View {
        let on = k == kind, h = on || chose ? hex : (k.tint.flatMap { allowed($0) ? $0 : nil } ?? startHex)
        return Button { choose(k) } label: {
            VStack(spacing: 7) {
                PaperPreview(kind: k, hex: h, aspect: board ? 1.3 : size.aspect)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? accent : Color.primary.opacity(0.18), lineWidth: on ? 3 : 1))
                Text(k.title).font(.footnote.weight(on ? .semibold : .regular)).foregroundStyle(on ? accent : .primary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityLabel(k.title)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityIdentifier("paper-\(k.rawValue)")
    }
}

/// Kâğıdın küçük resmi: gerçek sayfayla aynı kodla, arka planda çizilir
struct PaperPreview: View {
    let kind: PaperKind
    let hex: String
    let aspect: Double
    @State private var image: UIImage?
    private static let cache = NSCache<NSString, UIImage>()

    var body: some View {
        Color(UIColor(hex: hex)).aspectRatio(1 / aspect, contentMode: .fit)
            .overlay { if let image { Image(uiImage: image).resizable() } }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .task(id: key) {
                if let c = Self.cache.object(forKey: key as NSString) { image = c; return }
                let k = kind, h = hex, a = aspect
                let i = await Task.detached { Self.draw(k, h, a) }.value
                Self.cache.setObject(i, forKey: key as NSString)
                if !Task.isCancelled { image = i }
            }
    }
    private var key: String { "\(kind.rawValue)\(hex)\(aspect)" }

    static func draw(_ k: PaperKind, _ hex: String, _ aspect: Double, width: CGFloat = 360) -> UIImage {
        let p = Page(kind: k, aspect: aspect)
        var n = Note(title: "", pages: [p])
        n.setPaper(hex: hex)
        return PaperRenderer(note: n, dir: FileManager.default.temporaryDirectory).image(page: 0, drawing: PKDrawing(), width: width)
    }
}
