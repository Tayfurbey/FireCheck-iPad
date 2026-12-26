import AVFoundation
import PDFKit
import Combine
import PencilKit
import SwiftUI

enum ToolKind: String, Codable, CaseIterable, Identifiable {
    case pen, fountain, crayon, watercolor, pencil, marker, eraser, text, lasso, shape, tape, laser, space, hand
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pen: return "Tükenmez kalem"
        case .fountain: return "Dolma kalem"
        case .crayon: return "Pastel boya"
        case .watercolor: return "Sulu boya"
        case .shape: return "Şekil"
        case .tape: return "Bant"
        case .laser: return "Lazer"
        case .space: return "Araya boşluk aç"
        case .pencil: return "Kurşun kalem"
        case .marker: return "Fosforlu kalem"
        case .eraser: return "Silgi"
        case .lasso: return "Kement"
        case .text: return "Metin ve resim"
        case .hand: return "Yalnızca gezin"
        }
    }
    var icon: String {
        switch self {
        case .pen: return "pencil.tip"
        case .fountain: return "paintbrush.pointed"
        case .crayon: return "scribble.variable"
        case .watercolor: return "drop"
        case .shape: return "square.on.circle"
        case .tape: return "bandage"
        case .laser: return "wand.and.rays"
        case .space: return "arrow.up.and.down"
        case .pencil: return "pencil"
        case .marker: return "highlighter"
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        case .text: return "textformat"
        case .hand: return "hand.point.up.left"
        }
    }
    var isPen: Bool { [.pen, .fountain, .crayon, .watercolor].contains(self) }
    var isInk: Bool { isPen || self == .pencil || self == .marker }
    /// Dokunuşu PencilKit yerine üst katman (OverlayView) alır
    var isOverlay: Bool { [.lasso, .shape, .tape, .laser, .space].contains(self) }

    var inkType: PKInkingTool.InkType {
        switch self {
        case .fountain: if #available(iOS 17, *) { return .fountainPen } else { return .pen }
        case .crayon: if #available(iOS 17, *) { return .crayon } else { return .pencil }
        case .watercolor: if #available(iOS 17, *) { return .watercolor } else { return .marker }
        case .pencil: return .pencil
        case .marker: return .marker
        default: if #available(iOS 17, *) { return .monoline } else { return .pen }
        }
    }
    /// Araç çubuğundaki üç kalınlık
    var widths: [Double] {
        switch self {
        case .marker: return [12, 20, 32]
        case .fountain: return [3, 5, 9]
        case .crayon: return [8, 14, 26]
        case .watercolor: return [10, 20, 40]
        case .tape: return [20, 32, 52]
        case .laser: return [4, 7, 12]
        case .pencil: return [2, 4, 8]
        case .eraser: return [12, 28, 60]
        default: return [1.5, 2.5, 4.5]
        }
    }
    /// Tükenmez ve dolma kalem araç kutusunda tek "kalem"dir; renk ve kalınlığı paylaşırlar
    var key: String { isPen ? "pen" : rawValue }
}

/// Araç kutusunun birinci satırına konabilen düğmeler
enum BarKey: String, Codable, CaseIterable, Identifiable {
    case pen, pencil, marker, eraser, text, lasso, shape, tape, laser, space, insert, mic
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pen: return "Kalem"
        case .insert: return "Ekle"
        case .mic: return "Ses kaydı"
        default: return ToolKind(rawValue: rawValue)?.title ?? ""
        }
    }
    static let standard: [BarKey] = [.pen, .pencil, .marker, .eraser, .text, .lasso, .insert, .mic]
}

struct PenPreset: Codable, Equatable, Identifiable {
    var id = UUID()
    var kind: ToolKind
    var color: String
    var width: Double
    var dash: Int
}

/// Derse göre renk ve kayıtlı kalem takımı
struct PenSet: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var palette: [String]
    var marker: [String]
    var presets: [PenPreset]
}

struct ToolSettings: Codable, Equatable {
    var kind: ToolKind = .pen
    var colors: [String: String] = ["pen": "#1C1C1E", "pencil": "#1C1C1E", "marker": "#FFE100", "text": "#1C1C1E",
                                    "shape": "#1C1C1E", "tape": "#F59E0B", "laser": "#E5342B"]
    var widthIndex: [String: Int] = [:]
    /// Kullanıcının değiştirdiği kalınlıklar ("pen-0" gibi)
    var customWidths: [String: Double] = [:]
    var palette = ["#1C1C1E", "#1769FF", "#F59E0B", "#12805C", "#E5342B", "#E815B8", "#6B7280", "#8B12C9"]
    var markerPalette = ["#FFE100", "#A6F20D", "#7CE38B", "#7CC7FF", "#FF9ECF", "#FFB061", "#C9A7FF", "#D1D5DB"]
    var lastPen: ToolKind = .pen
    var pixelEraser = false
    var eraseMarkerOnly = false
    var fingerDraws = false
    var snapShapes = true
    var dash: [String: Int] = [:]
    /// 0 kapalı, 1 orta, 2 yüksek
    var smoothing = 0
    var markerStraight = false
    var markerText = true
    var shapeKind: ShapeKind = .rect
    var shapeFill = false
    var tapePattern = 1
    var laserTrail = true
    var lassoRect = false
    /// 0 her şey, 1 yalnızca yazı, 2 yalnızca fosforlu, 3 yalnızca kutular
    var lassoFilter = 0
    var zoomLock = false
    var bar = BarKey.standard
    var presets: [PenPreset] = []
    var penSets: [PenSet] = []
    /// Şeklin düzelmesi için kalemin bekleme süresi
    var holdTime = Shapes.holdTime
    /// Karalanan yazı silinir; yanlış silme olmasın diye kapalı başlar
    var scribbleErase = false
    var guides = true

    mutating func use(_ s: PenSet) {
        palette = s.palette
        markerPalette = s.marker
        presets = s.presets
        if !palette.contains(colors["pen"] ?? ""), let c = palette.first { colors["pen"] = c }
        if !markerPalette.contains(colors["marker"] ?? ""), let c = markerPalette.first { colors["marker"] = c }
    }
    /// Aynı addaki takım güncellenir
    mutating func saveSet(_ name: String) {
        let old = penSets.firstIndex { $0.name == name }
        let s = PenSet(id: old.map { penSets[$0].id } ?? UUID(), name: name, palette: palette, marker: markerPalette, presets: presets)
        if let old { penSets[old] = s } else { penSets.append(s) }
    }

    var color: String { colors[kind.key] ?? "#1C1C1E" }
    var slot: Int { min(2, max(0, widthIndex[kind.key] ?? 1)) }
    var width: Double { width(slot) }
    func width(_ i: Int) -> Double { customWidths["\(kind.rawValue)-\(i)"] ?? kind.widths[i] }
    var dashStyle: Int { kind.isPen || kind == .marker || kind == .shape ? dash[kind.key] ?? 0 : 0 }

    /// Eski sürümün kaydında olmayan alanlar varsayılanla doldurulur
    static func decode(_ d: Data) -> ToolSettings {
        guard let base = try? JSONEncoder().encode(ToolSettings()),
              var a = try? JSONSerialization.jsonObject(with: base) as? [String: Any],
              let b = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return ToolSettings() }
        for (k, v) in b {
            if let old = a[k] as? [String: Any], let new = v as? [String: Any] { a[k] = old.merging(new) { $1 } } else { a[k] = v }
        }
        guard let m = try? JSONSerialization.data(withJSONObject: a),
              let t = try? JSONDecoder().decode(ToolSettings.self, from: m) else { return ToolSettings() }
        return t
    }
    static func load() -> ToolSettings {
        UserDefaults.standard.data(forKey: "tools").map(decode) ?? ToolSettings()
    }
    func store() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "tools") }

    func pkTool() -> PKTool {
        switch kind {
        case .eraser:
            guard pixelEraser else { return PKEraserTool(.vector) }
            if #available(iOS 16.4, *) { return PKEraserTool(.bitmap, width: width) }
            return PKEraserTool(.bitmap)
        // PKLassoTool kendi dokunuşlarını ve menüsünü açar; bu araçlarda PencilKit zaten çizmez
        case .lasso, .text, .hand, .shape, .tape, .laser, .space: return PKInkingTool(.pen, color: .clear, width: 1)
        default:
            let r = kind.inkType.validWidthRange
            return PKInkingTool(kind.inkType, color: UIColor(hex: color), width: min(max(width, r.lowerBound), r.upperBound))
        }
    }
}

/// PDF'ten alıntı: kapalı, alan seçiliyor, yapıştırılmaya hazır
enum Excerpt { case off, picking, ready }

extension Notification.Name {
    /// Yan yana açık öteki notu bir sayfaya götürür (object: "not/sayfa")
    static let showPage = Notification.Name("firecheck.showPage")
}

/// Sözlük ve çeviri penceresi için seçim bilgisi
struct LookupRequest: Identifiable, Equatable {
    let id = UUID()
    var word: String
    var sentence: String
    var pageID: UUID?
    var point: CGPoint?
}

/// Açık notun durumu. Çizimin aslı `drawing`'dir; ses eşlemede tuval geçici olarak eksik gösterebilir.
@MainActor
final class EditorModel: ObservableObject {
    @Published var note: Note
    @Published var tools = ToolSettings.load() {
        didSet {
            guard tools != oldValue else { return }
            if oldValue.kind != tools.kind, oldValue.kind != .eraser, oldValue.kind != .laser { previousTool = oldValue.kind }
            if tools.kind.isPen, tools.lastPen != tools.kind { tools.lastPen = tools.kind }
            if !isMirror { tools.store() }
            if tools.kind != .text { selectedItem = nil }
            if tools.kind != .lasso { selection = nil }
            controller?.applyTool()
        }
    }
    @Published var ruler = false { didSet { controller?.canvas.isRulerActive = ruler } }
    @Published var selectedItem: UUID? { didSet { if oldValue != selectedItem { selectionChanged(from: oldValue) } } }
    @Published var selection: Selection? { didSet { if oldValue != selection { controller?.overlay.selectionChanged() } } }
    @Published var currentPage = 0
    @Published var focus = false
    @Published var zoomPanel = false { didSet { if zoomPanel != oldValue { controller?.zoomPanelChanged() } } }
    @Published var editingComment: UUID?
    @Published var openNote: UUID?
    /// openNote açılınca gidilecek sayfa
    var openPage: UUID?
    @Published var excerpt = Excerpt.off
    @Published var lookup: LookupRequest?
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var alert: String?
    @Published private(set) var replay = false
    @Published private(set) var readOnly = false
    /// Yalnızca değişen sayfanın küçük resmini yeniletmek için
    @Published private(set) var pageInkVersion: [UUID: Int] = [:]

    let store: Store
    let audio = AudioEngine()
    let startPage: UUID?
    /// Yandaki salt okunur kopyada asıl notun değişikliklerini izler
    private var mirrorLink: AnyCancellable?
    /// Kopyada seçilen araç kaydedilmez, yoksa sonraki notlar da o araçla açılır
    private(set) var isMirror = false
    var drawing = PKDrawing()
    private(set) var cachedRects: [CGRect] = []
    private var pageIndexMap: [UUID: Int] = [:]
    private(set) var cachedStrokes: [PKStroke] = []
    private(set) var cachedBounds: [CGRect] = []
    private(set) var pageStrokeIndices: [[Int]] = []
    private var dirtyPages: Set<UUID> = []
    private var removedPages: Set<UUID> = []
    private var forceMigrateAll = false
    private var packing: Set<UUID> = []
    private var usesPageStorage = true
    /// Mürekkep, metin, şekil, bant ve sayfaların tek geri alma geçmişi
    private struct Snapshot { var note: Note; var drawing: PKDrawing? }
    private var past: [Snapshot] = [], future: [Snapshot] = []
    private var lastKey: String?
    weak var controller: CanvasController?
    private var previousTool: ToolKind = .pen
    private var saveTask: Task<Void, Never>?
    private var inkDirty = false, noteDirty = false, everChanged = false
    var dir: URL { store.dir(note.id) }

    init(note: Note, startPage: UUID?, store: Store) {
        self.note = note
        self.store = store
        self.startPage = startPage
        refreshLayoutCache()
        do {
            let loaded = try store.loadPageInks(note)
            usesPageStorage = loaded.usesPageStorage
            var combined = PKDrawing()
            for (page, rect) in zip(note.pages, cachedRects) {
                if let part = loaded.pages[page.id], !part.strokes.isEmpty {
                    combined.append(part.transformed(using: CGAffineTransform(translationX: 0, y: rect.minY)))
                }
            }
            drawing = combined
            rebuildStrokeIndex()
        } catch {
            readOnly = true
            alert = error.localizedDescription
        }
        audio.onStart = { [weak self] rec in
            self?.note.recordings.append(rec)
            self?.changed()
            self?.saveNow()
        }
        audio.onFinish = { [weak self] rec in
            guard let self else { return }
            if let i = self.note.recordings.firstIndex(where: { $0.id == rec.id }) { self.note.recordings[i].duration = rec.duration } else { self.note.recordings.append(rec) }
            self.changed()
            self.saveNow()
            self.packRecordings()
        }
        audio.onTick = { [weak self] in self?.controller?.updateReplay() }
        packRecordings()
    }

    /// Aynı notun yanda duran salt okunur görünümü. Diske yazmaz; `main` değiştikçe yenilenir.
    init(mirroring main: EditorModel) {
        note = main.note
        store = main.store
        startPage = main.note.pages.indices.contains(main.currentPage) ? main.note.pages[main.currentPage].id : nil
        drawing = main.drawing
        readOnly = true
        isMirror = true
        tools.kind = .hand
        rebuildStrokeIndex()
        pageInkVersion = main.pageInkVersion
        mirrorLink = main.objectWillChange.debounce(for: .milliseconds(600), scheduler: DispatchQueue.main).sink { [weak self, weak main] _ in
            if let main { self?.mirror(main) }
        }
    }

    func mirror(_ main: EditorModel) {
        guard note != main.note || pageInkVersion != main.pageInkVersion else { return }
        note = main.note
        drawing = main.drawing
        rebuildStrokeIndex()
        pageInkVersion = main.pageInkVersion
        controller?.reloadAll()
    }

    func refreshLayoutCache() {
        cachedRects = note.pageRects
        pageIndexMap = Dictionary(uniqueKeysWithValues: note.pages.enumerated().map { ($0.element.id, $0.offset) })
    }

    func pageIndex(for id: UUID) -> Int? { pageIndexMap[id] }
    func pageRect(for id: UUID) -> CGRect? { pageIndexMap[id].flatMap { cachedRects.indices.contains($0) ? cachedRects[$0] : nil } }

    func rebuildStrokeIndex(markAllDirty: Bool = false, dirty: Set<UUID>? = nil) {
        refreshLayoutCache()
        let strokes = drawing.strokes
        let bounds = strokes.map(\.renderBounds)
        var buckets = [[Int]](repeating: [], count: note.pages.count)
        if !buckets.isEmpty {
            for i in bounds.indices {
                let p = InkPages.pageIndex(y: bounds[i].midY, rects: cachedRects)
                buckets[p].append(i)
            }
        }
        cachedStrokes = strokes
        cachedBounds = bounds
        pageStrokeIndices = buckets
        if markAllDirty {
            forceMigrateAll = true
            for p in note.pages {
                dirtyPages.insert(p.id)
                pageInkVersion[p.id, default: 0] += 1
            }
        } else if let dirty {
            for id in dirty {
                dirtyPages.insert(id)
                pageInkVersion[id, default: 0] += 1
            }
        }
    }

    func pageDrawing(at i: Int, local: Bool = false) -> PKDrawing {
        guard note.pages.indices.contains(i), cachedRects.indices.contains(i), pageStrokeIndices.indices.contains(i) else { return PKDrawing() }
        let idxs = pageStrokeIndices[i]
        guard !idxs.isEmpty else { return PKDrawing() }
        let d = PKDrawing(strokes: idxs.compactMap { cachedStrokes.indices.contains($0) ? cachedStrokes[$0] : nil })
        return local ? d.transformed(using: CGAffineTransform(translationX: 0, y: -cachedRects[i].minY)) : d
    }

    /// Yeni açılmış, hiçbir şey eklenmemiş not: altta kâğıt seçenekleri gösterilir
    var isFresh: Bool {
        !readOnly && note.pages.count == 1 && note.pages[0].pdf == nil && note.items.isEmpty && cachedStrokes.isEmpty
    }

    // MARK: Geri alma

    /// Değişiklikten hemen önce çağrılır. Aynı anahtarla art arda gelen değişiklikler tek adımda birleşir.
    func checkpoint(_ key: String? = nil, ink: Bool = false) {
        guard !readOnly else { return }
        if let key, key == lastKey { return }
        lastKey = key
        past.append(Snapshot(note: note, drawing: ink ? drawing : nil))
        if past.count > 100 { past.removeFirst() }
        future = []
        updateUndo()
    }
    func endStep() { lastKey = nil }

    private func updateUndo() {
        if canUndo == past.isEmpty { canUndo = !past.isEmpty }
        if canRedo == future.isEmpty { canRedo = !future.isEmpty }
    }
    func undo() { step(from: \.past, to: \.future) }
    func redo() { step(from: \.future, to: \.past) }

    private func step(from: ReferenceWritableKeyPath<EditorModel, [Snapshot]>, to: ReferenceWritableKeyPath<EditorModel, [Snapshot]>) {
        guard !replay, !readOnly else { return }
        controller?.pullInk()
        guard let s = self[keyPath: from].popLast() else { return }
        self[keyPath: to].append(Snapshot(note: note, drawing: s.drawing == nil ? nil : drawing))
        restore(s.note, s.drawing)
        updateUndo()
    }

    /// Başlık, kayıt ve klasör gibi alanlara dokunmadan içeriği geri koyar
    private func restore(_ n: Note, _ d: PKDrawing?) {
        lastKey = nil
        selection = nil
        let oldIDs = Set(note.pages.map(\.id))
        note.pages = n.pages
        note.items = Self.keepFolds(n.items, from: note.items)
        note.tapes = n.tapes
        note.paperColor = n.paperColor
        note.paperHex = n.paperHex
        note.pdfTheme = n.pdfTheme
        note.scale = n.scale
        let newIDs = Set(note.pages.map(\.id))
        removedPages.formUnion(oldIDs.subtracting(newIDs))
        if let d {
            drawing = d
            rebuildStrokeIndex(markAllDirty: true)
        } else {
            refreshLayoutCache()
        }
        if item(selectedItem) == nil { selectedItem = nil }
        controller?.reloadAll()
        changed(ink: d != nil)
    }

    // MARK: Sürüm geçmişi

    func restoreVersion(_ u: URL) {
        guard let v = store.loadVersion(u) else { alert = "Bu sürüm okunamadı."; return }
        checkpoint(ink: true)
        restore(v.0, v.1)
    }

    // MARK: Kaydetme

    func changed(ink: Bool = false) {
        guard !readOnly else { return }
        if ink { inkDirty = true }
        noteDirty = true
        everChanged = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if !Task.isCancelled { self?.saveNow() }
        }
    }

    func saveNow() {
        saveTask?.cancel()
        guard noteDirty, !readOnly else { return }
        if inkDirty {
            if pageStrokeIndices.count != note.pages.count { rebuildStrokeIndex() }
            // Silinip geri alınan sayfa yeniden notta; dosyası silinmemeli
            let gone = removedPages.subtracting(note.pages.map(\.id))
            if forceMigrateAll || !usesPageStorage {
                // Boş sayfalar da verilir ki eski dosyaları kalmasın; yoksa silinen yazı yeniden açılışta geri gelir
                var all: [UUID: PKDrawing] = [:]
                for i in note.pages.indices { all[note.pages[i].id] = pageDrawing(at: i, local: true) }
                store.savePages(note, dirty: [:], removed: gone, migrateAll: all)
                usesPageStorage = true
                forceMigrateAll = false
            } else if !dirtyPages.isEmpty || !gone.isEmpty {
                var dirty: [UUID: PKDrawing] = [:]
                for id in dirtyPages {
                    if let i = pageIndexMap[id] { dirty[id] = pageDrawing(at: i, local: true) }
                }
                store.savePages(note, dirty: dirty, removed: gone)
            } else {
                store.save(note, drawing: nil)
            }
            dirtyPages.removeAll()
            removedPages.removeAll()
            inkDirty = false
        } else {
            store.save(note, drawing: nil)
        }
        noteDirty = false
    }

    func close() {
        selectedItem = nil
        selection = nil
        zoomPanel = false
        audio.stopRecording()
        audio.closePlayer()
        controller?.view.endEditing(true)
        controller?.pullInk()
        saveNow()
        if everChanged, !readOnly {
            store.saveVersion(note, drawing: drawing)
            store.refreshThumb(note, drawing: drawing)
            store.indexInk(note, drawing: drawing)
        }
    }

    // MARK: Mürekkep

    func inkChanged(_ d: PKDrawing, key: String? = nil) {
        guard !replay, !readOnly else { return }
        let newStrokes = d.strokes
        let oldCount = cachedStrokes.count
        if newStrokes.count == oldCount {
            if newStrokes.isEmpty || d == drawing { return }
        }
        checkpoint(key, ink: true)
        let grew = newStrokes.count > oldCount
        var writtenPage: Int?
        // Kısmi silgi son çizgiyi ikiye bölünce de sayı bir artar; o zaman önceki çizgi kısalmış olur
        let isSimpleAppend = newStrokes.count == oldCount + 1 && (oldCount == 0 || (
            newStrokes[oldCount - 1].path.creationDate == cachedStrokes[oldCount - 1].path.creationDate
                && newStrokes[oldCount].path.creationDate != newStrokes[oldCount - 1].path.creationDate
                && newStrokes[oldCount - 1].renderBounds == cachedBounds[oldCount - 1]))
        drawing = d
        if isSimpleAppend {
            let s = newStrokes[oldCount]
            let b = s.renderBounds
            let p = InkPages.pageIndex(y: b.midY, rects: cachedRects)
            cachedStrokes.append(s)
            cachedBounds.append(b)
            if pageStrokeIndices.indices.contains(p) { pageStrokeIndices[p].append(oldCount) }
            if note.pages.indices.contains(p) {
                let id = note.pages[p].id
                dirtyPages.insert(id)
                pageInkVersion[id, default: 0] += 1
            }
            writtenPage = p
        } else {
            let old = pageStrokeIndices.map { $0.map { (cachedStrokes[$0].path.creationDate, cachedBounds[$0]) } }
            rebuildStrokeIndex()
            var changedIDs = Set<UUID>()
            for i in note.pages.indices where pageStrokeIndices.indices.contains(i) {
                // Kısmi silgi çizgi sayısını değiştirmeden de çizgiyi kısaltır ya da maskeler
                let now = pageStrokeIndices[i]
                let same = old.indices.contains(i) && old[i].count == now.count && zip(old[i], now).allSatisfy { o, n in
                    o.0 == cachedStrokes[n].path.creationDate && o.1 == cachedBounds[n] && cachedStrokes[n].mask == nil
                }
                if !same { changedIDs.insert(note.pages[i].id) }
            }
            if changedIDs.isEmpty {
                forceMigrateAll = true
                for p in note.pages {
                    dirtyPages.insert(p.id)
                    pageInkVersion[p.id, default: 0] += 1
                }
            } else {
                for id in changedIDs {
                    dirtyPages.insert(id)
                    pageInkVersion[id, default: 0] += 1
                }
            }
            if grew, let last = cachedBounds.last {
                writtenPage = InkPages.pageIndex(y: last.midY, rects: cachedRects)
            }
        }
        changed(ink: true)
        // Son sayfaya yazılınca altına yeni sayfa ekle
        if grew, let last = note.pages.last, last.pdf == nil, !last.isBoard, writtenPage == note.pages.count - 1 {
            note.pages.append(last.following)
            refreshLayoutCache()
            pageStrokeIndices.append([])
            controller?.layoutPages()
        }
    }

    /// Tuvali de güncelleyen program içi çizim değişikliği
    func setInk(_ d: PKDrawing, dirty: Set<UUID>? = nil) {
        drawing = d
        if let dirty {
            rebuildStrokeIndex(dirty: dirty)
        } else {
            rebuildStrokeIndex(markAllDirty: true)
        }
        controller?.showInk()
        changed(ink: true)
    }

    /// Tuvalin iç biçim farkını modele eşitler
    func syncDrawingFromCanvas(_ d: PKDrawing) {
        drawing = d
        rebuildStrokeIndex()
    }

    /// Son çizgi bir karalamaysa altındaki yazıyla birlikte siler. Çizginin kendi adımıyla birleşir: tek "geri al" yazıyı geri getirir.
    func eraseScribble(_ date: Date) -> Bool {
        guard let last = cachedStrokes.last, last.path.creationDate == date else { return false }
        let old = Array(cachedStrokes.dropLast()), hit = Set(Scribble.targets(InkStyle.points(last, every: 4), in: old))
        guard !hit.isEmpty else { return false }
        var dirty = Set<UUID>()
        for i in hit where cachedBounds.indices.contains(i) {
            let p = InkPages.pageIndex(y: cachedBounds[i].midY, rects: cachedRects)
            if note.pages.indices.contains(p) { dirty.insert(note.pages[p].id) }
        }
        if let b = cachedBounds.last {
            let p = InkPages.pageIndex(y: b.midY, rects: cachedRects)
            if note.pages.indices.contains(p) { dirty.insert(note.pages[p].id) }
        }
        selection = nil
        setInk(PKDrawing(strokes: old.enumerated().filter { !hit.contains($0.offset) }.map(\.element)), dirty: dirty)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        return true
    }

    /// Yeni biten çizgiye biçim uygular; ayrı bir geri alma adımı oluşturmaz
    func restyle(_ d: PKDrawing, dirty: Set<UUID>? = nil) { setInk(d, dirty: dirty) }

    var filteredErase: Bool { tools.kind == .eraser && tools.eraseMarkerOnly }

    /// "Yalnızca fosforlu" silgisi: silinen diğer çizgileri geri koyar
    static func keepNonMarkers(old: PKDrawing, new: PKDrawing) -> PKDrawing {
        PKDrawing(strokes: new.strokes.filter { $0.ink.inkType == .marker } + old.strokes.filter { $0.ink.inkType != .marker })
    }

    func toggleEraser() {
        tools.kind = tools.kind == .eraser ? previousTool : .eraser
    }

    // MARK: Sayfalar

    /// Sayfaları mürekkepleriyle birlikte düzenler. Öğeler ve bantlar sayfalarıyla gider.
    func editPages(_ change: (inout [(page: Page, ink: PKDrawing)]) -> Void) {
        guard !readOnly else { return }
        setReplay(false)
        selectedItem = nil
        selection = nil
        controller?.pullInk()
        checkpoint(ink: true)
        let oldIDs = Set(note.pages.map(\.id))
        var list = zip(note.pages, InkPages.split(drawing, rects: cachedRects)).map { (page: $0, ink: $1) }
        change(&list)
        guard !list.isEmpty else { return }
        note.pages = list.map(\.page)
        let ids = Set(note.pages.map(\.id))
        removedPages.formUnion(oldIDs.subtracting(ids))
        note.items.removeAll { !ids.contains($0.pageID) }
        note.tapes?.removeAll { !ids.contains($0.pageID) }
        drawing = InkPages.join(list.map(\.ink), rects: note.pageRects)
        rebuildStrokeIndex(markAllDirty: true)
        controller?.reloadAll()
        changed(ink: true)
    }

    func insertPages(_ pages: [Page], after index: Int) {
        editPages {
            // Geri alınınca koyu kâğıt da dönsün diye geçmişe kaydedildikten sonra
            if pages.contains(where: { $0.pdf != nil }) { note.dropDarkPaper() }
            $0.insert(contentsOf: pages.map { ($0, PKDrawing()) }, at: min(index + 1, $0.count))
        }
        controller?.scroll(toPage: min(index + 1, note.pages.count - 1))
    }

    func addPage(_ size: PageSize? = nil, style: PaperKind? = nil, hex: String? = nil) {
        let cur = note.pages[min(currentPage, note.pages.count - 1)]
        let st = style ?? (cur.pdf == nil ? cur.kind.next : .lined), tint = style == nil ? cur.paperHex : hex
        insertPages([size?.page(st, hex: tint) ?? Page(kind: st, aspect: cur.isBoard ? Layout.a4Aspect : cur.aspect, hex: tint)], after: currentPage)
    }

    func duplicatePages(_ ids: Set<UUID>) {
        var pairs: [(UUID, UUID)] = []
        editPages { list in
            var out: [(page: Page, ink: PKDrawing)] = []
            for e in list {
                out.append(e)
                guard ids.contains(e.page.id) else { continue }
                var copy = e.page
                copy.id = UUID()
                copy.bookmarked = nil
                pairs.append((e.page.id, copy.id))
                out.append((copy, e.ink))
            }
            list = out
        }
        for (old, new) in pairs {
            note.items += note.items.filter { $0.pageID == old }.map { var i = $0; i.id = UUID(); i.pageID = new; return i }
            note.tapes = (note.tapes ?? []) + (note.tapes ?? []).filter { $0.pageID == old }.map { var t = $0; t.id = UUID(); t.pageID = new; return t }
        }
        controller?.reloadAll()
        changed()
    }

    func deletePages(_ ids: Set<UUID>) {
        guard ids.count < note.pages.count else { alert = "Notta en az bir sayfa kalmalı."; return }
        editPages { $0.removeAll { ids.contains($0.page.id) } }
    }

    /// PDF sayfalarının sağına yazı alanı açar (0 kaldırır). Üzerindeki yazılar PDF'le birlikte küçülür/büyür.
    func setMargin(_ m: Double, pages ids: Set<UUID>) {
        guard !readOnly else { return }
        setReplay(false)
        selection = nil
        selectedItem = nil
        controller?.pullInk()
        var pages = note.pages, items = note.items, tapes = note.tapes ?? []
        var parts = InkPages.split(drawing, rects: note.pageRects)
        for i in pages.indices where ids.contains(pages[i].id) && pages[i].pdf != nil && (pages[i].margin ?? 0) != m {
            let old = pages[i], id = old.id
            pages[i].margin = m == 0 ? nil : m
            pages[i].aspect = old.aspect * (1 + (old.margin ?? 0)) / (1 + m)
            let k = pages[i].pdfW / old.pdfW, d = Double(k)
            if k > 1 {
                let right = max(parts[i].strokes.isEmpty ? 0 : parts[i].bounds.maxX, items.filter { $0.pageID == id }.map(\.frame.maxX).max() ?? 0,
                                tapes.filter { $0.pageID == id }.map { max($0.a.cg.x, $0.b.cg.x) }.max() ?? 0)
                guard right * k < old.w + 12 else { alert = "\(i + 1). sayfanın kenarında yazı var. Önce onu taşı ya da sil."; return }
            }
            parts[i] = parts[i].transformed(using: CGAffineTransform(scaleX: k, y: k))
            for n in items.indices where items[n].pageID == id {
                // Not kâğıdının düğmesi ve boyu aynı kalır, yalnızca yeri değişir
                if items[n].fold != nil {
                    items[n].x = min(items[n].x * d, Double(old.w) - items[n].width - 4)
                    items[n].y *= d
                    continue
                }
                items[n].x *= d; items[n].y *= d; items[n].width *= d; items[n].height *= d; items[n].fontSize *= d
            }
            for n in tapes.indices where tapes[n].pageID == id {
                tapes[n].a = Pt(tapes[n].a.x * d, tapes[n].a.y * d)
                tapes[n].b = Pt(tapes[n].b.x * d, tapes[n].b.y * d)
                tapes[n].width *= d
            }
        }
        guard pages != note.pages else { return }
        let stay = currentPage
        checkpoint(ink: true)
        note.pages = pages
        note.items = items
        if note.tapes != nil { note.tapes = tapes }
        drawing = InkPages.join(parts, rects: note.pageRects)
        rebuildStrokeIndex(dirty: ids)
        controller?.reloadAll()
        controller?.scroll(toPage: stay, animated: false)
        changed(ink: true)
    }

    /// Sayfaları saat yönünde çeyrek döndürür; üstlerindeki yazı, öğe ve bantlar birlikte döner
    func turnPages(_ ids: Set<UUID>) {
        guard !readOnly else { return }
        let list = note.pages.indices.filter { ids.contains(note.pages[$0].id) && !note.pages[$0].isBoard }
        guard !list.isEmpty else { return }
        if let i = list.first(where: { note.pages[$0].margin != nil }) { alert = "\(i + 1). sayfanın kenarında yazı alanı açık. Önce onu kaldır, sonra döndür."; return }
        setReplay(false)
        selection = nil
        selectedItem = nil
        controller?.pullInk()
        let stay = currentPage
        checkpoint(ink: true)
        var pages = note.pages, items = note.items, tapes = note.tapes ?? []
        var parts = InkPages.split(drawing, rects: cachedRects)
        for i in list {
            let old = pages[i], k = old.w / max(1, old.height), d = Double(k)
            // (x, y) → (w − k·y, k·x): sol üst köşe sağ üste gider, sayfa genişliği aynı kalır
            let t = CGAffineTransform(a: 0, b: k, c: -k, d: 0, tx: old.w, ty: 0)
            let next = ((old.turn ?? 0) + 1) % 4
            pages[i].turn = next == 0 ? nil : next
            pages[i].aspect = 1 / old.aspect
            parts[i] = parts[i].transformed(using: t)
            for n in items.indices where items[n].pageID == old.id {
                let c = CGPoint(x: items[n].frame.midX, y: items[n].frame.midY).applying(t)
                // Yorum simgesi ve not kâğıdı dik ve aynı boyda kalır
                if items[n].comment == nil, items[n].fold == nil {
                    items[n].width *= d; items[n].height *= d; items[n].fontSize *= d
                    let a = (Double(items[n].angle) + .pi / 2).truncatingRemainder(dividingBy: 2 * .pi)
                    items[n].rotation = abs(a) < 0.001 || abs(abs(a) - 2 * .pi) < 0.001 ? nil : a
                }
                items[n].x = Double(c.x) - items[n].width / 2
                items[n].y = Double(c.y) - items[n].height / 2
            }
            for n in tapes.indices where tapes[n].pageID == old.id {
                tapes[n].a = Pt(tapes[n].a.cg.applying(t))
                tapes[n].b = Pt(tapes[n].b.cg.applying(t))
                tapes[n].width *= d
            }
        }
        note.pages = pages
        note.items = items
        if note.tapes != nil { note.tapes = tapes }
        drawing = InkPages.join(parts, rects: note.pageRects)
        rebuildStrokeIndex(dirty: Set(list.map { note.pages[$0].id }))
        controller?.reloadAll()
        controller?.scroll(toPage: stay, animated: false)
        changed(ink: true)
    }

    /// Sayfada y çizgisinin altındaki her şeyi kaydırır. Sığmayanlar hemen arkaya eklenen yeni sayfaya geçer; yukarı çekmek boşluğu kapatır.
    func insertSpace(page i: Int, at y: CGFloat, by dy: CGFloat) {
        guard !readOnly, abs(dy) > 4, note.pages.indices.contains(i) else { return }
        setReplay(false)
        selection = nil
        selectedItem = nil
        controller?.pullInk()
        let page = note.pages[i], h = page.height
        var parts = InkPages.split(drawing, rects: cachedRects)
        var strokes = parts[i].strokes, items = note.items, tapes = note.tapes ?? []
        let low = strokes.indices.filter { strokes[$0].renderBounds.midY >= y }
        let lowItems = items.indices.filter { items[$0].pageID == page.id && items[$0].frame.midY >= y }
        let lowTapes = tapes.indices.filter { tapes[$0].pageID == page.id && tapes[$0].center.y >= y }
        func span(_ t: Tape) -> CGRect { [t.a.cg, t.b.cg].box.insetBy(dx: -CGFloat(t.width) / 2, dy: -CGFloat(t.width) / 2) }
        let boxes = low.map { strokes[$0].renderBounds } + lowItems.map { items[$0].frame } + lowTapes.map { span(tapes[$0]) }
        guard let top = boxes.map(\.minY).min(), let bottom = boxes.map(\.maxY).max() else { return }
        var d = dy
        if dy < 0 {
            // Üstteki yazıya binmesin
            let set = Set(low)
            let above = strokes.indices.filter { !set.contains($0) }.map { strokes[$0].renderBounds.maxY }
                + items.filter { $0.pageID == page.id && $0.frame.midY < y }.map(\.frame.maxY)
                + tapes.filter { $0.pageID == page.id && $0.center.y < y }.map { span($0).maxY }
            d = max(dy, min(0, (above.max() ?? 0) + 4 - top))
        } else if page.isBoard { d = min(dy, max(0, h - bottom - 4)) }
        guard abs(d) > 0.5 else { return }
        checkpoint(ink: true)
        // Taşanlar yeni sayfada, çizgi aralığı bozulmadan en üstten başlar
        let limit = h - 6, over = dy > 0 && !page.isBoard ? boxes.filter { $0.maxY + d > limit && $0.maxY <= limit + 1 }.map { $0.minY + d }.min() : nil
        let next = page.following
        let back = over.map { (($0 - 96) / 32).rounded(.down) * 32 } ?? 0
        func goes(_ b: CGRect) -> Bool { over != nil && b.maxY + d > limit && b.maxY <= limit + 1 }
        var moved: [PKStroke] = [], drop = Set<Int>()
        for k in low {
            let out = goes(strokes[k].renderBounds)
            strokes[k].transform = strokes[k].transform.concatenating(CGAffineTransform(translationX: 0, y: out ? d - back : d))
            if out { moved.append(strokes[k]); drop.insert(k) }
        }
        for k in lowItems {
            let out = goes(items[k].frame)
            items[k].y += Double(out ? d - back : d)
            if out { items[k].pageID = next.id }
        }
        for k in lowTapes {
            let out = goes(span(tapes[k])), m = Double(out ? d - back : d)
            tapes[k].a.y += m
            tapes[k].b.y += m
            if out { tapes[k].pageID = next.id }
        }
        parts[i] = PKDrawing(strokes: strokes.enumerated().filter { !drop.contains($0.offset) }.map(\.element))
        var touched: Set<UUID> = [page.id]
        if over != nil {
            note.pages.insert(next, at: i + 1)
            parts.insert(PKDrawing(strokes: moved), at: i + 1)
            touched.insert(next.id)
        }
        note.items = items
        if note.tapes != nil { note.tapes = tapes }
        drawing = InkPages.join(parts, rects: note.pageRects)
        rebuildStrokeIndex(dirty: touched)
        controller?.reloadAll()
        changed(ink: true)
    }

    func toggleBookmark(_ i: Int) {
        guard note.pages.indices.contains(i), !readOnly else { return }
        note.pages[i].bookmarked = note.pages[i].bookmarked == true ? nil : true
        changed()
    }

    func insertPDF(_ data: Data) {
        let fresh = isFresh
        do {
            insertPages(try store.attachPDF(data, to: note.id), after: currentPage)
            // Boş notun ilk sayfası PDF'in önünde kalmasın
            if fresh, note.pages.count > 1 { editPages { $0.removeFirst() }; controller?.scroll(toPage: 0, animated: false) }
        } catch { alert = error.localizedDescription }
    }

    /// `only` verilirse yalnızca o sayfa değişir; rengi de sayfaya yazılır
    func setPaper(style: PaperKind? = nil, hex: String? = nil, size: PageSize? = nil, only: Int? = nil) {
        guard !readOnly else { return }
        checkpoint()
        for i in note.pages.indices where note.pages[i].pdf == nil && (only == nil || only == i) {
            if let style {
                note.pages[i].kind = style
                // Döndürülmüş boş sayfada tasarım yan gelmesin; ölçü varsa ölçeği sayfanın dönüşüne bağlıdır
                let id = note.pages[i].id
                if !note.items.contains(where: { $0.pageID == id && $0.shape?.kind.isMeasure == true }) { note.pages[i].turn = nil }
            }
            if let size, !note.pages[i].isBoard { note.pages[i].aspect = size.aspect }
            if let hex { note.pages[i].paperHex = only == nil || Paper(hex: hex) == note.paper ? nil : hex }
        }
        if only == nil, let hex { note.setPaper(hex: hex) }
        controller?.reloadAll()
        changed()
    }

    func setPDFTheme(_ theme: PDFTheme) {
        guard !readOnly, note.effectivePDFTheme != theme else { return }
        checkpoint()
        note.pdfTheme = theme == .original ? nil : theme
        controller?.reloadAll()
        changed()
    }

    func addStickyNote(_ text: String, on pageID: UUID?, at point: CGPoint?) {
        let targetID = pageID.flatMap { pageIndexMap[$0] != nil ? $0 : nil } ?? note.pages[min(currentPage, note.pages.count - 1)].id
        let idx = pageIndexMap[targetID] ?? 0
        let page = note.pages[idx]
        let w = min(320.0, Double(page.w) - 32.0)
        let h = 110.0
        let x: Double
        let y: Double
        if let point {
            x = min(max(12.0, Double(point.x) - w / 2), Double(page.w) - w - 12.0)
            y = min(max(12.0, Double(point.y) + 18.0), Double(page.height) - h - 12.0)
        } else {
            let mid = controller?.visibleCenter(inPage: idx) ?? CGPoint(x: page.w / 2, y: page.height / 2)
            x = min(max(12.0, Double(mid.x) - w / 2), Double(page.w) - w - 12.0)
            y = min(max(12.0, Double(mid.y) - h / 2), Double(page.height) - h - 12.0)
        }
        var i = Item(pageID: targetID, x: x, y: y, width: w, height: h, text: text, fontSize: 16, colorHex: "#1C1C1E")
        i.backHex = "#FEF08A"
        add(i, select: false)
    }

    // MARK: Metin ve resim

    func item(_ id: UUID?) -> Item? { note.items.first { $0.id == id } }

    func updateItem(_ item: Item, key: String? = nil) {
        guard !readOnly, let i = note.items.firstIndex(where: { $0.id == item.id }), note.items[i] != item else { return }
        checkpoint(key)
        note.items[i] = item
        controller?.items.sync()
        changed()
    }

    func edit(_ id: UUID?, key: String? = nil, _ change: (inout Item) -> Void) {
        guard var i = item(id) else { return }
        change(&i)
        updateItem(i, key: key)
    }

    /// Metin kutusunun yazıya göre bulunan gerçek yüksekliği; kullanıcı adımı sayılmaz
    func fitHeight(_ id: UUID, _ h: CGFloat) {
        if let i = note.items.firstIndex(where: { $0.id == id }) { note.items[i].height = h }
    }

    func deleteItem(_ id: UUID) {
        guard !readOnly else { return }
        checkpoint()
        note.items.removeAll { $0.id == id }
        if selectedItem == id { selectedItem = nil }
        controller?.items.sync()
        changed()
    }

    private func selectionChanged(from old: UUID?) {
        // Boş bırakılan metin kutusu iz bırakmasın
        endStep()
        if let o = item(old), let t = o.text, o.graph == nil, t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { note.items.removeAll { $0.id == o.id } }
        controller?.items.sync()
    }

    /// Öğeyi ekler, metin aracına geçip seçer
    func add(_ item: Item, select: Bool = true) {
        guard !readOnly else { return }
        checkpoint()
        note.items.append(item)
        if select { tools.kind = .text; selectedItem = item.id }
        controller?.items.sync()
        changed()
    }

    /// Görünen alanın ortasında verilen boyutta kutu
    func place(_ w: Double, _ h: Double) -> Item {
        let page = min(currentPage, note.pages.count - 1)
        let mid = controller?.visibleCenter(inPage: page) ?? CGPoint(x: 400, y: 400)
        return Item(pageID: note.pages[page].id, x: mid.x - w / 2, y: max(0, mid.y - h / 2), width: w, height: h)
    }

    func addText(page: Int, at p: CGPoint) {
        guard !readOnly else { return }
        let w = note.pages[page].w, x = min(max(8, p.x), w - 160)
        var item = Item(pageID: note.pages[page].id, x: x, y: p.y - 18, width: min(360, w - x - 12),
                        height: 40, text: "", colorHex: tools.colors["text"] ?? "#1C1C1E")
        // Son kullanılan yazı biçimi sürsün
        if let last = note.items.last(where: { $0.text != nil && $0.backHex == nil && $0.link == nil && $0.fold == nil }) {
            item.font = last.font; item.fontSize = last.fontSize; item.bold = last.bold; item.italic = last.italic
        }
        add(item)
        controller?.items.edit(item.id)
    }

    func saveImage(_ img: UIImage) throws -> (String, CGSize) {
        let k = min(1, 2000 / max(img.size.width, img.size.height))
        let size = CGSize(width: max(1, img.size.width * k), height: max(1, img.size.height * k))
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        let png = UIGraphicsImageRenderer(size: size, format: f).pngData { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        let file = "\(UUID().uuidString).png"
        try png.write(to: dir.appendingPathComponent(file), options: .atomic)
        return (file, size)
    }

    func addImage(_ data: Data, width: Double = 420, link: String? = nil) {
        guard !readOnly else { return }
        guard let img = UIImage(data: data), img.size.width > 0 else { alert = "Resim okunamadı."; return }
        do {
            let (file, size) = try saveImage(img)
            let w = min(width, size.width)
            var item = place(w, w * size.height / size.width)
            item.image = file
            item.link = link
            add(item)
        } catch { alert = "Resim kaydedilemedi: \(error.localizedDescription)" }
    }

    /// Resmin dosyasını yenisiyle değiştirir (kırpma, arka plan silme); eski dosya geri alma için kalır
    func replaceImage(_ id: UUID, with img: UIImage, crop: CGRect? = nil) {
        guard var i = item(id) else { return }
        do {
            i.image = try saveImage(img).0
            if let c = crop {
                i.x += i.width * c.minX; i.y += i.height * c.minY
                i.width *= c.width; i.height *= c.height
            }
            updateItem(i)
        } catch { alert = "Resim kaydedilemedi: \(error.localizedDescription)" }
    }

    func picture(_ i: Item) -> UIImage? { i.image.flatMap { UIImage(contentsOfFile: dir.appendingPathComponent($0).path) } }

    // MARK: Bant

    func addTape(from a: CGPoint, to b: CGPoint) {
        guard !readOnly, Shapes.dist(a, b) > 8 else { return }
        let rects = cachedRects, i = InkPages.pageIndex(y: (a.y + b.y) / 2, rects: rects)
        var a = a, b = b
        // Yataya yakınsa düz yapış
        if abs(b.y - a.y) < abs(b.x - a.x) * 0.12 { b.y = a.y }
        a.y -= rects[i].minY; b.y -= rects[i].minY
        checkpoint()
        note.tapes = (note.tapes ?? []) + [Tape(pageID: note.pages[i].id, a: Pt(a), b: Pt(b), width: tools.width,
                                               colorHex: tools.color, pattern: tools.tapePattern)]
        tapesChanged()
    }

    /// Belge noktasındaki en üst bant
    func tape(at p: CGPoint) -> Tape? {
        let rects = cachedRects, i = InkPages.pageIndex(y: p.y, rects: rects)
        guard rects.indices.contains(i), note.pages.indices.contains(i) else { return nil }
        let q = CGPoint(x: p.x, y: p.y - rects[i].minY)
        return (note.tapes ?? []).last { t in
            guard t.pageID == note.pages[i].id else { return false }
            let d = CGPoint(x: q.x - t.center.x, y: q.y - t.center.y), c = cos(-t.angle), s = sin(-t.angle)
            return abs(d.x * c - d.y * s) <= t.length / 2 && abs(d.x * s + d.y * c) <= CGFloat(t.width) / 2
        }
    }

    func toggleTape(_ id: UUID) {
        guard let i = note.tapes?.firstIndex(where: { $0.id == id }) else { return }
        note.tapes?[i].revealed.toggle()
        tapesChanged()
    }
    func setTapes(revealed: Bool) {
        for i in (note.tapes ?? []).indices { note.tapes?[i].revealed = revealed }
        tapesChanged()
    }
    func deleteTapes(_ ids: Set<UUID>?) {
        guard note.tapes?.isEmpty == false, !readOnly else { return }
        checkpoint()
        note.tapes?.removeAll { ids?.contains($0.id) ?? true }
        tapesChanged()
    }
    private func tapesChanged() { controller?.overlay.syncTapes(); changed() }

    // MARK: Bağlantı

    func follow(_ link: String) {
        if link.hasPrefix("page:") {
            if let i = note.pages.firstIndex(where: { $0.id.uuidString == link.dropFirst(5) }) { controller?.scroll(toPage: i) } else { alert = "Bu sayfa silinmiş." }
        } else if link.hasPrefix("source:") {
            // Alıntının kaynağı: "source:<not>/<sayfa>"
            let ids = link.dropFirst(7).split(separator: "/").compactMap { UUID(uuidString: String($0)) }
            guard ids.count == 2 else { return }
            if ids[0] == note.id { follow("page:\(ids[1].uuidString)"); return }
            guard let n = store.note(ids[0]), n.trashedAt == nil else { alert = "Alıntının kaynağı bulunamadı."; return }
            openPage = n.pages.contains { $0.id == ids[1] } ? ids[1] : nil
            openNote = n.id
        } else if link.hasPrefix("note:") {
            if let id = UUID(uuidString: String(link.dropFirst(5))), store.note(id)?.trashedAt == nil, store.note(id) != nil { openNote = id } else { alert = "Bu not bulunamadı." }
        } else if let u = URL(string: link.contains("://") ? link : "https://" + link), ["http", "https", "mailto"].contains(u.scheme ?? "") {
            UIApplication.shared.open(u)
        }
    }

    // MARK: Metin çıkarma

    /// Sayfadaki metin kutuları + PDF metni + tanınan el yazısı
    func pageText(_ i: Int) -> String {
        guard note.pages.indices.contains(i) else { return "" }
        let p = note.pages[i], s = store.pageText(note.id, p.id)
        let part = pageDrawing(at: i, local: true)
        let ink = part.strokes.isEmpty ? "" : s?.inkSignature == InkPages.signature(part) ? s?.ink ?? "" : Handwriting.recognize(part, width: p.w, height: p.height)
        return ([s?.pdf ?? ""] + note.items.filter { $0.pageID == p.id }.sorted { $0.y < $1.y }.compactMap { $0.text ?? $0.comment } + [ink])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    // MARK: Ses

    func toggleRecording() {
        if audio.recording != nil { audio.stopRecording(); return }
        guard !readOnly else { return }
        setReplay(false)
        saveNow()
        Task {
            do { try await audio.startRecording(in: dir, name: "Kayıt \(note.recordings.count + 1)") } catch { alert = error.localizedDescription }
        }
    }

    /// Bitmiş kayıtlar (süren kayıt listede görünmez)
    var recordings: [Recording] { note.recordings.filter { $0.id != audio.recording?.id } }

    /// Ham kayıtları m4a'ya çevirir. Not açılırken de çalışır: uygulama kapandığı için yarıda kalan kayıt böyle kurtulur.
    func packRecordings() {
        guard !readOnly else { return }
        let fm = FileManager.default
        for r in note.recordings where r.id != audio.recording?.id && !packing.contains(r.id) {
            let raw = dir.appendingPathComponent("\(r.id.uuidString).\(Recording.rawExt)"), m4a = dir.appendingPathComponent("\(r.id.uuidString).m4a")
            guard r.isRaw else {
                // Önceki çevirmeden kalan ham dosya
                if r.ext == nil, fm.fileExists(atPath: raw.path), fm.fileExists(atPath: m4a.path) { try? fm.removeItem(at: raw) }
                continue
            }
            packing.insert(r.id)
            Task { [weak self] in
                let res = await AudioEngine.pack(raw, to: m4a)
                guard let self else { return }
                self.packing.remove(r.id)
                guard self.note.recordings.contains(where: { $0.id == r.id }) else { try? fm.removeItem(at: m4a); return }
                if res.duration == 0 {
                    // Ses yazılmadan kapanmış; içinde bir şey olan dosya ise silinmez
                    let size = (try? fm.attributesOfItem(atPath: raw.path)[.size] as? Int) ?? 0
                    if r.duration == 0, size == 0 { self.note.recordings.removeAll { $0.id == r.id }; self.changed() }
                    return
                }
                self.editRecording(r.id) {
                    if $0.duration == 0 { $0.duration = res.duration }
                    if res.packed { $0.ext = nil }
                }
                self.saveNow()
                // Ham dosya ancak not yeni adıyla diske yazıldıysa silinir
                if res.packed, let saved = self.store.savedNote(self.note.id)?.recordings.first(where: { $0.id == r.id }), saved.ext == nil { try? fm.removeItem(at: raw) }
            }
        }
    }

    func play(_ old: Recording) {
        guard audio.recording == nil else { return }
        // Dosya adı arada değişmiş olabilir
        let r = note.recordings.first { $0.id == old.id } ?? old
        do { try audio.play(r, in: dir) } catch { alert = "Ses açılamadı: \(error.localizedDescription)" }
        setReplay(true)
        controller?.updateReplay()
    }

    /// Araç seçmek oynatıcıyı kapatır ve yazmaya döner
    func select(_ kind: ToolKind) {
        if audio.playing != nil { closePlayer() }
        tools.kind = kind
    }

    func importAudio(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        // start uzak geçmişte: içe aktarılan ses çizimlerle eşleşmez
        var r = Recording(name: url.deletingPathExtension().lastPathComponent, start: .distantPast, duration: 0)
        r.ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension.lowercased()
        let to = dir.appendingPathComponent(r.file)
        do {
            try FileManager.default.copyItem(at: url, to: to)
            r.duration = try AVAudioPlayer(contentsOf: to).duration
            note.recordings.append(r)
            changed()
        } catch {
            try? FileManager.default.removeItem(at: to)
            alert = "Ses dosyası açılamadı: \(error.localizedDescription)"
        }
    }

    func editRecording(_ id: UUID, _ change: (inout Recording) -> Void) {
        guard let i = note.recordings.firstIndex(where: { $0.id == id }) else { return }
        change(&note.recordings[i])
        changed()
    }

    func closePlayer() { setReplay(false); audio.closePlayer() }

    func deleteRecording(_ r: Recording) {
        if audio.playing?.id == r.id { closePlayer() }
        for e in [r.ext ?? "m4a", Recording.rawExt] { try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(r.id.uuidString).\(e)")) }
        endStep()
        note.recordings.removeAll { $0.id == r.id }
        changed()
    }

    /// Açıkken çizgiler sesle birlikte, yazıldıkları anda görünür; bir çizgiye dokununca ses o ana gider.
    func setReplay(_ on: Bool) {
        guard on != replay else { return }
        if on { controller?.pullInk() }
        replay = on
        controller?.replayChanged()
    }

    /// Çizgi, sesin şu anki konumunda henüz yazılmamış mı?
    private func isAhead(_ s: PKStroke) -> Bool {
        guard replay, let r = audio.playing else { return false }
        let t = s.path.creationDate.timeIntervalSince(r.start)
        return t > audio.time && t <= r.duration
    }
    var aheadCount: Int { cachedStrokes.filter(isAhead).count }

    /// Henüz sırası gelmemiş çizgiler soluk gösterilir
    func replayDrawing() -> PKDrawing {
        PKDrawing(strokes: cachedStrokes.map { s in
            guard isAhead(s) else { return s }
            var f = s
            f.ink = PKInk(s.ink.inkType, color: s.ink.color.withAlphaComponent(s.ink.color.cgColor.alpha * 0.2))
            return f
        })
    }

    func seekToInk(at p: CGPoint) {
        guard let r = audio.playing else { return }
        let hit = cachedStrokes.indices.reversed().first { i in
            let s = cachedStrokes[i]
            let t = s.path.creationDate.timeIntervalSince(r.start)
            return t >= 0 && t <= r.duration && cachedBounds[i].insetBy(dx: -8, dy: -8).contains(p)
        }.map { cachedStrokes[$0] }
        if let hit { audio.seek(max(0, hit.path.creationDate.timeIntervalSince(r.start) - 0.5)) }
    }
}

/// iOS 16'da yalnızca tek kalem ucu var
extension ToolKind {
    static var pens: [ToolKind] { if #available(iOS 17, *) { return [.pen, .fountain, .crayon, .watercolor] } else { return [.pen] } }
}
